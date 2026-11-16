import XCTest
@testable import Cedar

/// Locks the net-worth-history math that both the dashboard chart and the debug
/// API depend on. All cases pin an explicit UTC calendar + fixed `now` so day
/// bucketing is deterministic regardless of the runner's timezone.
final class NetWorthHistoryCalculatorTests: XCTestCase {

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    /// `now` for every case — 2026-01-15 12:00 UTC → chart end day 2026-01-15.
    private var now: Date { day(2026, 1, 15, hour: 12) }

    private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 9) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = hour
        return utc.date(from: c)!
    }

    private func account(_ currency: String, created: Date, id: UUID = UUID()) -> Account {
        Account(id: id, createdAt: created, name: currency, type: .chequing,
                currency: currency, openingBalance: 0)
    }

    private func tx(_ amount: String, on date: Date, account: UUID) -> Transaction {
        Transaction(id: UUID(), createdAt: date, accountId: account,
                    amount: Decimal(string: amount)!, date: date, merchant: "t")
    }

    private let usdOnly = CurrencyConverter(rates: ["USD": 1])
    private let usdCad = CurrencyConverter(rates: ["USD": 1, "CAD": Decimal(string: "1.4236")!])

    // MARK: - Single-currency walk

    func test_singleCurrency_rewindsFromNetWorthAndSnapsFinalPoint() {
        let acc = account("USD", created: day(2026, 1, 10, hour: 8))
        let txs = [
            tx("100", on: day(2026, 1, 12), account: acc.id),
            tx("-30", on: day(2026, 1, 14), account: acc.id),
        ]

        let points = NetWorthHistoryCalculator.build(
            accounts: [acc], transactions: txs,
            netWorth: 500, nonAccountNetWorth: 0,
            converter: usdOnly, displayCurrency: "USD",
            calendar: utc, now: now)

        // One point per day, inclusive: Jan 10 … Jan 15.
        XCTAssertEqual(points.count, 6)
        XCTAssertEqual(points.first?.date, utc.startOfDay(for: day(2026, 1, 10)))
        XCTAssertEqual(points.last?.date, utc.startOfDay(for: day(2026, 1, 15)))

        // 500 today, rewound: −30 on the 14th, +100 on the 12th → 430 floor.
        XCTAssertEqual(points.map(\.amount), [430, 430, 530, 530, 500, 500])

        // Final point is snapped exactly to the canonical net worth.
        XCTAssertEqual(points.last?.amount ?? .nan, 500, accuracy: 1e-9)
    }

    // MARK: - Multi-currency conversion

    func test_multiCurrency_convertsEachEntryByItsAccountCurrency() {
        let cad = account("CAD", created: day(2026, 1, 14, hour: 8))
        // +142.36 CAD ÷ 1.4236 = +100.00 USD.
        let txs = [tx("142.36", on: day(2026, 1, 14), account: cad.id)]

        let points = NetWorthHistoryCalculator.build(
            accounts: [cad], transactions: txs,
            netWorth: 100, nonAccountNetWorth: 0,
            converter: usdCad, displayCurrency: "USD",
            calendar: utc, now: now)

        XCTAssertEqual(points.count, 2)                 // Jan 14, Jan 15
        XCTAssertEqual(points.first?.amount ?? .nan, 100, accuracy: 1e-6)
        XCTAssertEqual(points.last?.amount ?? .nan, 100, accuracy: 1e-9)
    }

    // MARK: - Assets/liabilities offset held constant

    func test_nonAccountOffset_isHeldConstantAcrossEveryPoint() {
        let acc = account("USD", created: day(2026, 1, 13, hour: 8))
        let txs = [tx("200", on: day(2026, 1, 15), account: acc.id)]

        // net worth 1000, of which 300 is assets−liabilities (no per-day history).
        let points = NetWorthHistoryCalculator.build(
            accounts: [acc], transactions: txs,
            netWorth: 1000, nonAccountNetWorth: 300,
            converter: usdOnly, displayCurrency: "USD",
            calendar: utc, now: now)

        // Accounts floor 500 + constant 300 offset = 800 until the +200 lands today.
        XCTAssertEqual(points.map(\.amount), [800, 800, 1000])
        XCTAssertEqual(points.last?.amount ?? .nan, 1000, accuracy: 1e-9)
    }

    // MARK: - Empty ledger

    func test_noAccountsOrTransactions_returnsEmpty() {
        let points = NetWorthHistoryCalculator.build(
            accounts: [], transactions: [],
            netWorth: 0, nonAccountNetWorth: 0,
            converter: usdOnly, displayCurrency: "USD",
            calendar: utc, now: now)
        XCTAssertTrue(points.isEmpty)
    }

    // MARK: - Market-valued accounts

    private func snapshot(_ value: String, on date: Date, account: UUID) -> AccountValueSnapshot {
        AccountValueSnapshot(accountId: account, date: utc.startOfDay(for: date),
                             value: Decimal(string: value)!, recordedAt: date)
    }

    /// $2,000 leaves the bank on the 12th for a brokerage linked on the 14th.
    /// With the deposit also recorded on the brokerage side, the money is in
    /// exactly one place every day — no dip, no double count — and after the
    /// link the brokerage follows its daily market values.
    func test_marketAccount_followsSnapshots_andDepositPlacesMoneyBeforeLink() {
        let bank = account("USD", created: day(2026, 1, 10, hour: 8))
        let brokerage = account("USD", created: day(2026, 1, 14, hour: 8))
        let txs = [
            tx("-2000", on: day(2026, 1, 12), account: bank.id),
            tx("2000", on: day(2026, 1, 12), account: brokerage.id),
        ]
        let snapshots = [
            snapshot("2000", on: day(2026, 1, 14), account: brokerage.id),
            snapshot("2100", on: day(2026, 1, 15), account: brokerage.id),
        ]

        // Today: bank 1,000 + brokerage 2,100 (its latest value).
        let points = NetWorthHistoryCalculator.build(
            accounts: [bank, brokerage], transactions: txs,
            netWorth: 3100, nonAccountNetWorth: 0,
            valueSnapshots: snapshots,
            converter: usdOnly, displayCurrency: "USD",
            calendar: utc, now: now)

        XCTAssertEqual(points.map(\.amount), [3000, 3000, 3000, 3000, 3000, 3100])
    }

    /// Without any brokerage-side transactions, nothing says when the money
    /// arrived, so the first market value is carried back unchanged.
    func test_marketAccount_withoutTransactions_carriesFirstValueBack() {
        let bank = account("USD", created: day(2026, 1, 10, hour: 8))
        let brokerage = account("USD", created: day(2026, 1, 14, hour: 8))
        let txs = [tx("-2000", on: day(2026, 1, 12), account: bank.id)]
        let snapshots = [
            snapshot("2000", on: day(2026, 1, 14), account: brokerage.id),
            snapshot("2100", on: day(2026, 1, 15), account: brokerage.id),
        ]

        let points = NetWorthHistoryCalculator.build(
            accounts: [bank, brokerage], transactions: txs,
            netWorth: 3100, nonAccountNetWorth: 0,
            valueSnapshots: snapshots,
            converter: usdOnly, displayCurrency: "USD",
            calendar: utc, now: now)

        XCTAssertEqual(points.map(\.amount), [5000, 5000, 3000, 3000, 3000, 3100])
    }

    /// Market moves show up on the day they were recorded, and a gap between
    /// syncs holds the last known value.
    func test_marketAccount_holdsLastValueAcrossGaps() {
        let brokerage = account("USD", created: day(2026, 1, 12, hour: 8))
        let snapshots = [
            snapshot("1000", on: day(2026, 1, 12), account: brokerage.id),
            snapshot("1100", on: day(2026, 1, 14), account: brokerage.id),
        ]

        let points = NetWorthHistoryCalculator.build(
            accounts: [brokerage], transactions: [],
            netWorth: 1100, nonAccountNetWorth: 0,
            valueSnapshots: snapshots,
            converter: usdOnly, displayCurrency: "USD",
            calendar: utc, now: now)

        // Jan 12 … Jan 15: 1000, 1000 (no sync on the 13th), 1100, 1100.
        XCTAssertEqual(points.map(\.amount), [1000, 1000, 1100, 1100])
    }
}
