#if os(iOS)
import SwiftUI

// MARK: - AccountRow
// One account as a list row — the phone's replacement for the desktop
// `AccountCard`. The card's sparkline and in/out chips move to the account's
// detail screen; the row keeps only what a glance needs: what it is, what
// it holds, and how it moved over the selected window.

struct AccountRow: View {
    let account: Account
    let balance: Decimal
    /// Period change as `(label, isPositive)`; nil hides the trailing delta.
    var periodChange: (label: String, isPositive: Bool)? = nil
    /// Institution name when the account is bank-synced; nil for manual.
    var syncedInstitution: String? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            ZStack {
                RoundedRectangle(cornerRadius: AppRadius.lg)
                    .fill(Color.appSurfaceContainerHigh)
                    .frame(width: 36, height: 36)
                Image(systemName: account.type.sfSymbol)
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            // Names need the width at accessibility sizes, so the balance
            // drops below instead of squeezing them to an initial.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    identity
                    figures(alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                identity
                Spacer(minLength: AppSpacing.sm)
                figures(alignment: .trailing)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm + 4)
        .contentShape(Rectangle())
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(account.name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(2)
            Text(subtitle)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .lineLimit(1)
        }
    }

    private func figures(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            MoneyAmountText(
                parts: [MoneyFormat.singleParts(balance, currency: account.currency)],
                numeralFont: .appHeadlineSm,
                prefixFont: .appLabel,
                numeralColor: .appOnSurface,
                prefixColor: .appOnSurfaceVariant
            )
            .lineLimit(1)
            .fixedSize()
            if let periodChange {
                HStack(spacing: 3) {
                    Image(systemName: periodChange.isPositive ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 8, weight: .semibold))
                    Text(periodChange.label)
                        .appLabelStyle()
                        .monospacedDigit()
                }
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(periodChange.isPositive ? Color.appPrimary : Color.appOnSecondaryContainer)
            }
        }
    }

    private var subtitle: String {
        if let syncedInstitution {
            return "\(account.type.formDisplayName) · \(syncedInstitution)"
        }
        return account.type.formDisplayName
    }
}
#endif
