#if os(iOS)
import SwiftUI

// MARK: - iPhoneLedgerRows
// How a list of transactions reads on the phone, everywhere it's a `List`:
// Activity, an account, a category, transfers. One tonal panel per day under
// a quiet date label — the phone's `TransactionList` — so a row never repeats
// its date and four ledgers never look like four different things. Each
// screen builds its own row (actions differ), passing `showsDate: false`.
//
// The hosting List sets `.listRowSpacing(0)`; the panels do the separating.

struct iPhoneLedgerRows<Row: View>: View {
    let transactions: [Transaction]
    @ViewBuilder let row: (Transaction) -> Row

    var body: some View {
        ForEach(TransactionList<EmptyView>.dayGroups(transactions), id: \.day) { group in
            Text(TransactionList<EmptyView>.label(for: group.day))
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, AppSpacing.md)
                .iPhoneListSection()
            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, txn in
                row(txn)
                    .iPhoneListRow(.init(index: index, count: group.items.count))
            }
        }
    }
}
#endif
