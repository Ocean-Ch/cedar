#if os(iOS)
import SwiftUI

// MARK: - BudgetMeter
// One budget as one straight bar, read left to right like a sentence: filled
// is spent, empty is left. A tick marks today's place in the month, so "am I
// ahead of the calendar?" is a glance (fill past the tick) instead of a
// percentage to work out. Over budget, the limit becomes a tick inside the
// bar and the part past it turns red, so 104% and 190% don't look the same.

struct BudgetMeter: View {
    let pace: BudgetPace
    var height: CGFloat = 8

    private var spent: Double { NSDecimalNumber(decimal: pace.spent).doubleValue }
    private var limit: Double { NSDecimalNumber(decimal: pace.limit).doubleValue }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let whole = max(spent, limit, .leastNonzeroMagnitude)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.appSurfaceContainerHigh)

                switch pace.state {
                case .under, .near:
                    Capsule()
                        .fill(pace.state.tint)
                        .frame(width: spent > 0 ? max(height, width * spent / whole) : 0)
                    if let elapsed = pace.elapsed {
                        tick(at: width * elapsed, in: width)
                    }
                case .over:
                    Capsule()
                        .fill(Color.appError)
                    Rectangle()
                        .fill(Color.appSurfaceContainerHigh.opacity(0.55))
                        .frame(width: width * limit / whole)
                        .clipShape(UnevenRoundedRectangle(
                            topLeadingRadius: height / 2, bottomLeadingRadius: height / 2
                        ))
                    tick(at: width * limit / whole, in: width)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func tick(at x: CGFloat, in width: CGFloat) -> some View {
        Capsule()
            .fill(Color.appOnSurface)
            .frame(width: 2, height: height + AppSpacing.sm)
            .offset(x: min(max(x - 1, 0), width - 2))
    }
}

extension BudgetPace.State {
    var tint: Color {
        switch self {
        case .under: .appPrimary
        case .near:  .appWarning
        case .over:  .appError
        }
    }

    /// The figure's own tone: quiet until there's something to notice.
    var textTint: Color { self == .under ? .appOnSurface : tint }
}

// MARK: - Wording
// One vocabulary for a budget everywhere it's mentioned.

extension BudgetPace {
    /// "US$51 left" / "US$90 over"
    var headline: String {
        state == .over ? "\(Self.money(-remaining)) over" : "\(Self.money(remaining)) left"
    }

    /// "US$249 of US$300"
    var spentOfLimit: String { "\(Self.money(spent)) of \(Self.money(limit))" }

    /// "7 days to go", nil once the window has closed.
    var daysLeftLabel: String? {
        switch daysLeft {
        case 0:  nil
        case 1:  "Last day"
        default: "\(daysLeft) days to go"
        }
    }

    static func money(_ amount: Decimal) -> String {
        MoneyFormat.single(amount, currency: AppPreferences.displayCurrencyCode, fractionDigits: 0)
    }
}
#endif
