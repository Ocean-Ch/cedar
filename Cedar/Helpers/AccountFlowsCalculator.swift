import Foundation

// MARK: - AccountFlows
// The windowed cash-flow decomposition behind an account card's IN / OUT
// figures. Every field is posted-only (pending excluded, matching the live
// balance — see `Sequence.posted`) and scoped to `[windowStart, referenceDate]`.
//
// The identity that explains why "IN − OUT" rarely equals the balance:
//
//     liveBalance == startBalance + inflow − outflow + transfersNet
//
// A card shows only `inflow` and `outflow`; it hides `startBalance` (the stack
// the account already held before the window) and `transfersNet` (money moved
// between the user's own accounts, deliberately kept out of inflow/outflow).

struct AccountFlows: Equatable {
    /// Balance at the start of the window = `liveBalance − (posted net in window)`.
    let startBalance: Decimal
    /// Windowed deposits (positive amounts). Internal transfers excluded unless
    /// the user opts in via Settings.
    let inflow: Decimal
    /// Windowed spending as a positive magnitude. Internal transfers excluded
    /// unless the user opts in via Settings.
    let outflow: Decimal
    /// Inbound internal transfer legs in the window, as a positive magnitude.
    /// Kept gross (not netted against outbound) so a window with both
    /// directions never collapses into a single misleading figure.
    let transfersIn: Decimal
    /// Outbound internal transfer legs in the window, as a positive magnitude.
    let transfersOut: Decimal

    /// Signed sum of internal transfer legs in the window. Reported separately
    /// because it moves the balance but is kept out of inflow/outflow.
    var transfersNet: Decimal { transfersIn - transfersOut }

    /// Net posted movement across the window. Equals `liveBalance − startBalance`
    /// when transfers are excluded from inflow/outflow (the default).
    var netChange: Decimal { inflow - outflow + transfersNet }
}

// MARK: - AccountFlowsCalculator
// Pure windowed-flow math for a single account, shared by the Accounts screen
// cards and the read-only debug API so the two never disagree. Stateless, no
// repository dependencies; lives in Helpers/ so neither caller reaches through
// the other (and no use case calls another).

enum AccountFlowsCalculator {

    /// - Parameters:
    ///   - liveBalance: the account's current posted balance (its own currency).
    ///   - transactions: every transaction for this one account (any order).
    ///   - includeTransfersInFlows: when false (default), internal transfers are
    ///     kept out of `inflow`/`outflow` and surface only in `transfersNet`.
    static func flows(
        liveBalance: Decimal,
        transactions: [Transaction],
        windowStart: Date,
        referenceDate: Date = Date(),
        includeTransfersInFlows: Bool = AppPreferences.transfersIncludedInFlows
    ) -> AccountFlows {
        let inWindow = transactions.posted.filter { $0.date >= windowStart && $0.date <= referenceDate }

        var inflow = Decimal.zero
        var outflow = Decimal.zero
        var transfersIn = Decimal.zero
        var transfersOut = Decimal.zero
        for tx in inWindow {
            let isTransfer = tx.transferPairId != nil
            if isTransfer {
                if tx.amount > 0 { transfersIn += tx.amount }
                else if tx.amount < 0 { transfersOut += -tx.amount }
            }
            if isTransfer, !includeTransfersInFlows { continue }
            if tx.amount > 0 { inflow += tx.amount }
            else if tx.amount < 0 { outflow += -tx.amount }
        }

        let netInWindow = inWindow.reduce(Decimal.zero) { $0 + $1.amount }
        return AccountFlows(
            startBalance: liveBalance - netInWindow,
            inflow: inflow,
            outflow: outflow,
            transfersIn: transfersIn,
            transfersOut: transfersOut
        )
    }
}
