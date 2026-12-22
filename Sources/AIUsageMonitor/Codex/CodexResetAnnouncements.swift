import Foundation

/// Public posts only. Forecasts and unattributed tracker observations are not announcements.
struct CodexResetAnnouncement: Codable, Equatable, Identifiable, Sendable {
  enum Kind: String, Codable, Sendable {
    case upcoming, reset, banked, disputed
  }

  let id: String
  let date: Date
  var kind: Kind
  let text: String
  var scheduledFor: Date?

  var url: URL? { Self.postURL(id) }

  static func postURL(_ id: String) -> URL? {
    guard (15...21).contains(id.utf8.count), id.utf8.allSatisfy({ (48...57).contains($0) })
    else { return nil }
    return URL(string: "https://x.com/thsottiaux/status/" + id)
  }
}

struct CodexResetArchive: Codable, Equatable, Sendable {
  var posts: [CodexResetAnnouncement] = []
  var lastSync: Date?
  var partial = false
  // If only one source responds at first launch, the other may later backfill years of posts.
  var initialBackfillCutoff: Date?

  static let pollInterval: TimeInterval = 5 * 60

  func freshPosts(since previous: Self) -> [CodexResetAnnouncement] {
    guard previous.lastSync != nil || !previous.posts.isEmpty else { return [] }
    let known = Set(previous.posts.map(\.id))
    return posts.filter { !known.contains($0.id) && $0.date > (previous.initialBackfillCutoff ?? .distantPast) }
  }

  private static var file: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("AI Usage Monitor/codex-reset-announcements.json")
  }

  static func load() -> Self {
    guard let data = try? Data(contentsOf: file),
      let archive = try? JSONDecoder().decode(Self.self, from: data)
    else { return Self() }
    return archive
  }

  func save() throws {
    try FileManager.default.createDirectory(
      at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
  }

  /// Keep posts even after they roll out of the feeds. Never use conflicting labels for attribution.
  mutating func merge(_ incoming: [CodexResetAnnouncement]) {
    var byID: [String: CodexResetAnnouncement] = [:]
    for var post in posts + incoming {
      if let other = byID[post.id] {
        if other.kind != post.kind { post.kind = .disputed }
        if post.scheduledFor == nil { post.scheduledFor = other.scheduledFor }
      }
      byID[post.id] = post
    }
    posts = byID.values.sorted {
      $0.date == $1.date ? $0.id > $1.id : $0.date > $1.date
    }
  }

  func refreshed() async throws -> Self {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.timeoutIntervalForResource = 20
    let session = URLSession(configuration: config)
    defer { session.finishTasksAndInvalidate() }
    async let primary = try? CodexResetFeed.codexResets.fetch(session)
    async let secondary = try? CodexResetFeed.limitReset.fetch(session)
    let (first, second) = await (primary, secondary)
    try Task.checkCancellation()
    guard first != nil || second != nil else { throw URLError(.cannotLoadFromNetwork) }
    var updated = self
    updated.merge((first ?? []) + (second ?? []))
    updated.partial = first == nil || second == nil
    updated.lastSync = Date()
    if lastSync == nil, posts.isEmpty, updated.partial {
      updated.initialBackfillCutoff = updated.lastSync
    }
    try updated.save()
    return updated
  }
}

enum CodexResetFeed {
  case codexResets, limitReset

  private var endpoint: URL {
    switch self {
    case .codexResets: return URL(string: "https://codex-resets.com/api/v1/resets?limit=100")!
    case .limitReset: return URL(string: "https://limitreset.net/api/v1/codex/events")!
    }
  }

  func fetch(_ session: URLSession) async throws -> [CodexResetAnnouncement] {
    let (data, response) = try await session.data(from: endpoint)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
      http.url?.scheme == "https", http.url?.host == endpoint.host, data.count <= 4_000_000
    else { throw URLError(.badServerResponse) }
    return try parse(data)
  }

  func parse(_ data: Data, now: Date = .now) throws -> [CodexResetAnnouncement] {
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      self == .codexResets || root["productId"] as? String == "codex",
      let rows = root[self == .codexResets ? "data" : "events"] as? [[String: Any]]
    else { throw URLError(.cannotParseResponse) }

    let iso = ISO8601DateFormatter()
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions.insert(.withFractionalSeconds)
    func date(_ input: Any?) -> Date? {
      guard let input = input as? String else { return nil }
      return fractional.date(from: input) ?? iso.date(from: input)
    }

    let posts = rows.compactMap { row -> CodexResetAnnouncement? in
      let source = row["source"] as? [String: Any]
      let metadata = row["metadata"] as? [String: Any]
      let direct = self == .codexResets
      guard let id = row[direct ? "id" : "sourceId"] as? String,
        let url = CodexResetAnnouncement.postURL(id),
        let link = (direct ? source?["url"] : row["sourceUrl"]) as? String,
        link == url.absoluteString,
        let timestamp = date(row[direct ? "announced_at" : "announcedAt"]),
        timestamp <= now, let text = row["text"] as? String, !text.isEmpty
      else { return nil }
      let kind: CodexResetAnnouncement.Kind
      if direct {
        guard source?["type"] as? String == "x_post",
          source?["author"] as? String == "thsottiaux"
        else { return nil }
        switch row["reset_type"] as? String {
        case "regular": kind = .reset
        case "banked": kind = .banked
        default: return nil
        }
      } else {
        guard row["productId"] as? String == "codex" else { return nil }
        switch row["kind"] as? String {
        case "reset": kind = metadata?["resetType"] as? String == "banked" ? .disputed : .reset
        case "banked": kind = .banked
        case "upcoming": kind = .upcoming
        default: return nil
        }
      }
      return CodexResetAnnouncement(
        id: id, date: timestamp, kind: kind,
        text: String(text.prefix(4096)), scheduledFor: date(metadata?["scheduledFor"]))
    }
    guard !posts.isEmpty else { throw URLError(.cannotParseResponse) }
    return posts
  }
}
