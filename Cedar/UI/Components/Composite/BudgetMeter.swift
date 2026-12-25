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
    /// Names the tick ("Today" / "Limit") above the bar. On for a screen's
    /// one summary meter, which teaches the rows beneath it how to read.
    var labelsTick = false

    private var spent: Double { NSDecimalNumber(decimal: pace.spent).doubleValue }
    private var limit: Double { NSDecimalNumber(decimal: pace.limit).doubleValue }

    /// Where the tick sits, 0…1, and what it stands for.
    private var tickMark: (position: Double, label: String)? {
        if pace.state == .over { return (limit / max(spent, .leastNonzeroMagnitude), "Limit") }
        return pace.elapsed.map { ($0, "Today") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            if labelsTick, let tickMark {
                TickLabelLayout(position: tickMark.position) {
                    Text(tickMark.label)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .fixedSize()
                }
            }
            bar
        }
        .accessibilityHidden(true)
    }

    private var bar: some View {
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
                case .over:
                    Capsule()
                        .fill(Color.appError)
                    Rectangle()
                        .fill(Color.appSurfaceContainerHigh.opacity(0.55))
                        .frame(width: width * limit / whole)
                        .clipShape(UnevenRoundedRectangle(
                            topLeadingRadius: height / 2, bottomLeadingRadius: height / 2
                        ))
                }
                if let tickMark {
                    tick(at: width * tickMark.position, in: width)
                }
            }
        }
        .frame(height: height)
    }

    private func tick(at x: CGFloat, in width: CGFloat) -> some View {
        Capsule()
            .fill(Color.appOnSurface)
            .frame(width: 2, height: height + AppSpacing.sm)
            .offset(x: min(max(x - 1, 0), width - 2))
    }
}

/// Centres its one subview over a point along the width, kept inside the edges.
private struct TickLabelLayout: Layout {
    let position: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let label = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: label.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let label = subviews.first else { return }
        let width = label.sizeThatFits(.unspecified).width
        let x = min(max(bounds.width * position - width / 2, 0), max(bounds.width - width, 0))
        label.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), proposal: .unspecified)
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
    /// "US$51 left" / "US$90 over", and "US$51 under" once the window has
    /// closed: nothing is left to spend in a finished month.
    var headline: String {
        if state == .over { return "\(Self.money(-remaining)) over" }
        return "\(Self.money(remaining)) \(daysLeft > 0 ? "left" : "under")"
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

extension BudgetOverview.Entry {
    /// "US$249 of US$300", plus the window when it isn't the month, and the
    /// warning in words: amber alone is a shade away from the normal bar.
    var detail: String {
        var text = pace.spentOfLimit
        switch budget.period {
        case .monthly: break
        case .weekly:  text += " this week"
        case .custom:
            if let end = budget.endDate {
                text += " until \(end.formatted(.dateTime.month(.abbreviated).day()))"
            }
        }
        return pace.state == .near ? text + " · nearly spent" : text
    }
}

// MARK: - Preview

#Preview("BudgetMeter") {
    let now = Date()
    let month = Calendar.current.dateInterval(of: .month, for: now)!
    VStack(alignment: .leading, spacing: AppSpacing.lg) {
        ForEach([Decimal(40), 90, 104, 190], id: \.self) { spent in
            let pace = BudgetPace(spent: spent, limit: 100, nearAt: 0.8, window: month, now: now)
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text(pace.headline).font(.appBody).foregroundStyle(pace.state.textTint)
                BudgetMeter(pace: pace, labelsTick: true)
            }
        }
    }
    .padding(AppSpacing.xl)
    .frame(width: 400)
    .background(Color.appSurface)
}
