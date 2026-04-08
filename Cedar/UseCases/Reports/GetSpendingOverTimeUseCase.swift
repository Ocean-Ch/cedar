import Foundation

/// Returns spending totals bucketed by time granularity for a given date interval.
struct GetSpendingOverTimeUseCase {

    struct SpendingDataPoint {
        var date: Date
        var amount: Decimal
    }

    struct Input {
        var interval: DateInterval
        var granularity: Granularity
    }

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    func execute(_ input: Input) throws -> [SpendingDataPoint] {
        let allTransactions = try transactions.fetchAll(filter: TransactionFilter(interval: input.interval))
        let expenses = allTransactions.filter { $0.amount < 0 && $0.transferPairId == nil }

        let calendar = Calendar.current
        var buckets: [Date: Decimal] = [:]

        for t in expenses {
            let bucketDate = bucketStart(for: t.date, granularity: input.granularity, calendar: calendar)
            buckets[bucketDate, default: 0] += abs(t.amount)
        }

        return buckets
            .map { SpendingDataPoint(date: $0.key, amount: $0.value) }
            .sorted { $0.date < $1.date }
    }

    private func bucketStart(for date: Date, granularity: Granularity, calendar: Calendar) -> Date {
        switch granularity {
        case .daily:
            return calendar.startOfDay(for: date)
        case .weekly:
            let weekday = calendar.component(.weekday, from: date)
            let daysFromStart = (weekday - calendar.firstWeekday + 7) % 7
            return calendar.date(byAdding: .day, value: -daysFromStart, to: calendar.startOfDay(for: date))!
        case .monthly:
            let components = calendar.dateComponents([.year, .month], from: date)
            return calendar.date(from: components)!
        }
    }
}
