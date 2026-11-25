import SwiftUI

// MARK: - TransactionList
// The one way a list of transactions reads on the Mac — the Dashboard's
// Recent Activity, the Transactions screen, an account's ledger, the
// Accounts screen's transfers, a category's drill-in. Rows sit together on
// one tonal panel (`transactionListSurface()`), grouped by day under a quiet
// date label, so a row never repeats its date and no list reads as a stack
// of separate cards while another reads as a table.
//
// The list owns grouping and rhythm; each screen still builds its own row
// (review controls, context menus and transfer popovers differ by screen),
// passing `showsDate: false` to `TransactionRow` since the group says it.

struct TransactionList<Row: View>: View {
    let transactions: [Transaction]
    @ViewBuilder let row: (Transaction) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.dayGroups(transactions), id: \.day) { group in
                Text(Self.label(for: group.day))
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(.horizontal, AppSpacing.md)
                    .padding(.top, AppSpacing.md)
                    .padding(.bottom, AppSpacing.xs)
                ForEach(group.items) { txn in
                    row(txn)
                        .padding(.horizontal, AppSpacing.md)
                }
            }
        }
        .padding(.bottom, AppSpacing.sm)
    }

    // MARK: Grouping

    struct DayGroup {
        let day: Date
        let items: [Transaction]
    }

    /// Consecutive runs of the same local day, in the order given — callers
    /// pass newest-first lists, and grouping must never reorder them.
    static func dayGroups(_ transactions: [Transaction], calendar: Calendar = .current) -> [DayGroup] {
        var groups: [DayGroup] = []
        for txn in transactions {
            let day = calendar.startOfDay(for: txn.date)
            if let last = groups.last, last.day == day {
                groups[groups.count - 1] = DayGroup(day: day, items: last.items + [txn])
            } else {
                groups.append(DayGroup(day: day, items: [txn]))
            }
        }
        return groups
    }

    /// "Today", "Yesterday", "Saturday, Nov 22" this year, "Nov 22, 2025"
    /// before it.
    static func label(for day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        if calendar.isDate(day, equalTo: now, toGranularity: .year) {
            return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        }
        return day.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

extension View {
    /// The tonal panel a `TransactionList` sits on — one surface for the
    /// whole list, never a card per row.
    func transactionListSurface() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appSurfaceContainerLowest)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }
}
