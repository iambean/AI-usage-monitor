import Foundation
import SwiftUI

struct CodexCreditBalanceView: View {
  let credits: CodexCreditBalance
  let grant: CodexCreditGrant?
  let now: Date
  var isStale = false
  var onOpenBalance: (() -> Void)?

  var body: some View {
    let grantExpiry = grant.flatMap { $0.isExpired(on: now) ? nil : $0.displayExpiry(locale: L10n.locale) }
    let showsOfficialLink = credits.expiresAt == nil && grantExpiry == nil
    let officialUsageTitle = L10n.text("codexCredits.openOfficialUsage", "查看官方用量")
    UsageAreaButton(action: onOpenBalance, detail: amountHelpText) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
          Image(systemName: "creditcard")
            .foregroundStyle(Color.accentColor)
            .accessibilityHidden(true)
          Text(L10n.text("codexCredits.title", "Credit 余额"))
            .fontWeight(.medium)
          Spacer(minLength: 4)
          Text(amountText)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .monospacedDigit()
        }
        .font(.system(size: 11))

        VStack(alignment: .leading, spacing: 4) {
          if let date = credits.expiresAt {
            LabeledContent(L10n.text("codexCredits.expiry", "到期时间")) {
              Text(UsagePresentation.fullDate(date))
            }
          }
          if let grant, let grantExpiry {
            LabeledContent(
              L10n.format("codexCredits.grantAmount", "获赠 %@ 积分", grant.amount.formatted(.number.locale(L10n.locale)))
            ) {
              Text(L10n.format("codexCredits.grantExpiresOn", "%@到期", grantExpiry))
            }
            .help(L10n.text("codexCredits.grantExpirySource", "来自额度发放邮件"))
          } else if showsOfficialLink {
            LabeledContent(L10n.text("codexCredits.expiryUnknown", "到期时间未提供")) {
              Text(officialUsageTitle).hidden()
            }
          }
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
      }
      .padding(8)
    }
    .accessibilityIdentifier("usage-credit-balance")
    // Keep the external link separate from the card's local chart button.
    .overlay(alignment: .bottomTrailing) {
      if showsOfficialLink {
        Link(officialUsageTitle, destination: ProviderUsageDestination.url(for: .codex))
          .font(.system(size: 10))
          .foregroundStyle(.secondary)
          .padding(8)
      }
    }
    .background(
      RoundedRectangle(cornerRadius: 7)
        .fill(Color.accentColor.opacity(0.055))
        .overlay {
          RoundedRectangle(cornerRadius: 7)
            .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
    )
    .opacity(isStale ? 0.78 : 1)
  }

  private var amountText: String {
    Self.amountText(credits)
  }

  static func amountText(_ credits: CodexCreditBalance) -> String {
    switch credits.amount {
    case .balance(let amount):
      return amount.formatted(
        .number.locale(L10n.locale).precision(.fractionLength(0))
          .rounded(rule: .toNearestOrAwayFromZero))
    case .unlimited:
      return L10n.text("codexCredits.unlimited", "无限")
    case .available:
      return L10n.text("codexCredits.available", "可用")
    case .noneAvailable:
      return L10n.text("codexCredits.noneAvailable", "无可用额度")
    }
  }

  private var amountHelpText: String {
    guard case .balance(let amount) = credits.amount else { return amountText }
    return amount.description
  }

}
