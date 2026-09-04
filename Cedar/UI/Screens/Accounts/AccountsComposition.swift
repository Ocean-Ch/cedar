import SwiftUI

// MARK: - Composition slices
// Assets / liabilities broken into their account groups, tinted for the
// composition strip. Shared by the macOS Holdings page and the iPhone
// Accounts screen so both draw the same balance sheet.

extension AccountsViewModel {

    /// Assets-side slices. When the user has no accounts at all, we inject
    /// $0 placeholders for the standard asset groups (Cash, Investments) so
    /// the legend still reads as a balance-sheet preview rather than going
    /// blank. Once any account exists, only groups that actually carry mass
    /// surface — adding a noisy "$0 Investments" row alongside real data
    /// would dilute the read.
    var assetSlicesForDisplay: [BalanceCompositionSlice] {
        if assetsByGroup.isEmpty && liabilitiesByGroup.isEmpty {
            return [AccountGroup.cash, .investments].map { group in
                BalanceCompositionSlice(
                    id: group.id, label: group.displayName,
                    amount: 0, color: Self.assetTint(for: group)
                )
            }
        }
        return assetsByGroup.map { entry in
            BalanceCompositionSlice(
                id: entry.group.id, label: entry.group.displayName,
                amount: entry.amount, color: Self.assetTint(for: entry.group)
            )
        }
    }

    /// Liabilities-side slices. Same placeholder rule as the assets side —
    /// Credit appears as a $0 row only when the user has no accounts yet.
    var liabilitySlicesForDisplay: [BalanceCompositionSlice] {
        if assetsByGroup.isEmpty && liabilitiesByGroup.isEmpty {
            return [AccountGroup.credit].map { group in
                BalanceCompositionSlice(
                    id: group.id, label: group.displayName,
                    amount: 0, color: Self.liabilityTint(for: group)
                )
            }
        }
        return liabilitiesByGroup.map { entry in
            BalanceCompositionSlice(
                id: entry.group.id, label: entry.group.displayName,
                amount: entry.amount, color: Self.liabilityTint(for: entry.group)
            )
        }
    }

    /// Asset-side tints: full gold for Cash (the everyday rhythm), a softer
    /// gold for Investments so the eye can tell the two sub-segments apart
    /// without leaving the primary family.
    private static func assetTint(for group: AccountGroup) -> Color {
        switch group {
        case .cash:        Color.appPrimary
        case .investments: Color.appPrimary.opacity(0.55)
        case .credit:      Color.appPrimary // unreachable: credit is a liability
        }
    }

    /// Liabilities currently collapse to a single group (Credit). Kept as a
    /// switch so adding loans/mortgages later just needs another case.
    private static func liabilityTint(for group: AccountGroup) -> Color {
        switch group {
        case .credit: Color.appSecondaryContainer
        default:      Color.appSecondaryContainer.opacity(0.55)
        }
    }
}
