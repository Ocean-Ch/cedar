#if DEBUG
import Foundation

/// DEBUG-only seeder that fills an **empty** database with two years of
/// believable demo data: a Toronto-based person paid in CAD with some USD
/// freelance income, everyday spending at real-sounding merchants, card
/// payments, savings sweeps, and two brokerage accounts whose market value
/// drifts upward. It is what the README screenshots show.
///
/// Enabled only under the **`Cedar-Mock`** scheme (`CEDAR_PLAID_ENV=mock`),
/// which routes the app to the isolated `cedar-mock.sqlite` file (see
/// `PlaidEnvironment`), so seeding never touches the real `cedar.sqlite`.
///
/// Randomness comes from a fixed-seed generator, so every reseed produces the
/// same ledger (shifted to end today). Rows are written through the app's own
/// repositories — the same paths the UI uses — so every row is schema-correct.
/// Compiled out of Release.
///
/// Idempotent by refusal: if any user data already exists it does nothing, so
/// re-running `make mock` on a populated mock DB is a safe no-op. To reseed,
/// wipe the file first with `make reset-mock-db`.
struct MockDataSeeder {

    let container: DependencyContainer

    /// How far back the ledger starts.
    private static let historyDays = 730

    // MARK: - Entry point

    /// Seeds the database iff it holds no user data yet. Never throws into the
    /// caller — a failed seed logs and leaves the app to start normally.
    func seedIfEmpty() {
        // NSLog (not print) so the summary is unbuffered and reliably visible
        // whether stdout is a terminal (`make mock`) or a file.
        do {
            guard try isEmpty() else {
                NSLog("[MockDataSeeder] Database already has data — skipping seed.")
                return
            }
            try seedExchangeRates()
            let accounts = try seedAccounts()
            let categoriesByName = try categoryLookup()
            let counts = try seedLedger(accounts: accounts, categoriesByName: categoriesByName)
            try seedBudgets(categoriesByName: categoriesByName)
            NSLog("%@", "[MockDataSeeder] Seeded cedar-mock.sqlite: 8 accounts (CAD + USD), "
                + "\(counts.transactions) transactions, \(counts.snapshots) brokerage values, 6 budgets.")
        } catch {
            NSLog("%@", "[MockDataSeeder] Seeding failed: \(error) — starting with an empty database.")
        }
    }

    // MARK: - Emptiness guard

    /// "Empty" means no *user* data. A fresh DB always carries the built-in
    /// system categories (seeded by Migration_001), so those are ignored here.
    private func isEmpty() throws -> Bool {
        try container.accountRepo.fetchAll().isEmpty
            && container.transactionRepo.fetchAll(filter: TransactionFilter()).isEmpty
            && container.assetRepo.fetchAll().isEmpty
            && container.liabilityRepo.fetchAll().isEmpty
    }

    // MARK: - Exchange rates (USD pivot)

    /// Caches a plausible FX snapshot quoted against USD (the converter's
    /// pivot) so the first render already converts CAD into the display
    /// currency — no network needed.
    private func seedExchangeRates() throws {
        let asOf = Date()
        let quotes: [(String, String)] = [
            ("CAD", "1.37"), ("EUR", "0.92"), ("GBP", "0.79"),
            ("JPY", "156.0"), ("AUD", "1.52"), ("MXN", "18.6"), ("CHF", "0.89"),
        ]
        let rates = quotes.map { code, rate in
            ExchangeRate(base: "USD", quote: code, rate: dec(rate), asOf: asOf)
        }
        try container.exchangeRateRepo.upsert(rates)
        container.refreshExchangeRates.loadFromCache()
    }

    // MARK: - Accounts

    private struct SeededAccounts {
        let chequing: UUID       // CAD
        let savings: UUID        // CAD
        let visa: UUID           // CAD (credit)
        let tfsa: UUID           // CAD (investment, market-valued)
        let cash: UUID           // CAD
        let usChecking: UUID     // USD
        let usCard: UUID         // USD (credit)
        let brokerage: UUID      // USD (investment, market-valued)
    }

    /// Opening balances, also the starting points the ledger simulation tracks.
    private enum Opening {
        static let chequing = 2_400.0, savings = 6_000.0, visa = -450.0
        static let tfsa = 14_000.0, cash = 120.0
        static let usChecking = 2_800.0, usCard = -180.0, brokerage = 9_500.0
    }

    private func seedAccounts() throws -> SeededAccounts {
        let created = daysAgo(Self.historyDays + 1)
        func account(_ name: String, _ type: AccountType, _ currency: String, _ opening: Double) throws -> UUID {
            let acct = Account(
                id: UUID(), createdAt: created, name: name,
                type: type, currency: currency, openingBalance: money(opening)
            )
            try container.accountRepo.save(acct)
            return acct.id
        }

        return SeededAccounts(
            chequing:   try account("TD Chequing",          .chequing,   "CAD", Opening.chequing),
            savings:    try account("EQ Bank Savings",      .savings,    "CAD", Opening.savings),
            visa:       try account("TD Visa Infinite",     .credit,     "CAD", Opening.visa),
            tfsa:       try account("Wealthsimple TFSA",    .investment, "CAD", Opening.tfsa),
            cash:       try account("Cash",                 .cash,       "CAD", Opening.cash),
            usChecking: try account("Chase Checking",       .chequing,   "USD", Opening.usChecking),
            usCard:     try account("Chase Sapphire",       .credit,     "USD", Opening.usCard),
            brokerage:  try account("Fidelity Brokerage",   .investment, "USD", Opening.brokerage)
        )
    }

    // MARK: - Ledger

    private struct Counts { let transactions: Int; let snapshots: Int }

    /// Walks every day from the start of the history to today and writes what
    /// would have happened on it.
    private func seedLedger(
        accounts a: SeededAccounts,
        categoriesByName cats: [String: UUID]
    ) throws -> Counts {
        var rng = SeededGenerator(seed: 0xCEDA_2026)
        var txns: [Transaction] = []
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -Self.historyDays, to: today) ?? today

        // Running balances the simulation reacts to (card payoffs, sweeps).
        var chequing = Opening.chequing, savings = Opening.savings
        var visaOwed = -Opening.visa, usCardOwed = -Opening.usCard
        var usChecking = Opening.usChecking
        var tfsaValue = Opening.tfsa, brokerageValue = Opening.brokerage
        var snapshots: [AccountValueSnapshot] = []

        func r(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &rng) }
        func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &rng) < p }
        func pick<T>(_ items: [T]) -> T { items.randomElement(using: &rng)! }

        // Cents, so the balances tracked here match the Decimals written.
        func cents(_ value: Double) -> Double { (value * 100).rounded() / 100 }
        // A time on `date`, but never later than now — today's rows stay past.
        func time(on date: Date, _ hours: ClosedRange<Double>) -> Date {
            min(date.addingTimeInterval(r(hours) * 3600), now.addingTimeInterval(-r(60...3_600)))
        }

        func add(_ date: Date, _ account: UUID, _ amount: Double, _ merchant: String,
                 _ category: String?, note: String? = nil) {
            let amount = cents(amount)
            // Spread rows through the day so same-day lists sort naturally.
            let at = time(on: date, 8...21)
            txns.append(Transaction(
                id: UUID(), createdAt: at, accountId: account, amount: money(amount),
                date: at, merchant: merchant, note: note,
                categoryId: category.flatMap { cats[$0] }
            ))
            switch account {
            case a.chequing:   chequing += amount
            case a.savings:    savings += amount
            case a.visa:       visaOwed -= amount
            case a.usChecking: usChecking += amount
            case a.usCard:     usCardOwed -= amount
            default: break
            }
        }

        func transfer(_ date: Date, from: UUID, to: UUID, _ amount: Double,
                      out outName: String, in inName: String) {
            let amount = cents(amount)
            let at = time(on: date, 9...17)
            let pair = UUID()
            let value = money(amount)
            txns.append(Transaction(id: UUID(), createdAt: at, accountId: from, amount: -value,
                                    date: at, merchant: outName, transferPairId: pair))
            txns.append(Transaction(id: UUID(), createdAt: at, accountId: to, amount: value,
                                    date: at, merchant: inName, transferPairId: pair))
            for (account, delta) in [(from, -amount), (to, amount)] {
                switch account {
                case a.chequing:   chequing += delta
                case a.savings:    savings += delta
                case a.visa:       visaOwed -= delta
                case a.usChecking: usChecking += delta
                case a.usCard:     usCardOwed -= delta
                case a.tfsa:       tfsaValue += delta
                case a.brokerage:  brokerageValue += delta
                default: break
                }
            }
        }

        // Spending a card would see: CAD mostly on the Visa, the odd debit.
        func spend(_ date: Date, _ amount: Double, _ merchant: String, _ category: String) {
            let account = chance(0.85) ? a.visa : a.chequing
            add(date, account, -amount, merchant, category)
        }

        // Trips: (days ago they start, length, what happens).
        let trips = Self.trips

        var day = start
        var dayIndex = 0
        var firstPayday: Date?
        while day <= today {
            let comps = calendar.dateComponents([.day, .weekday], from: day)
            let dom = comps.day ?? 1
            let weekday = comps.weekday ?? 1   // 1 = Sunday
            let isWeekday = (2...6).contains(weekday)
            let isLastOfMonth = calendar.component(.day, from: calendar.date(byAdding: .day, value: 1, to: day)!) == 1
            let secondYear = dayIndex >= 365
            let daysBack = Self.historyDays - dayIndex

            // Income — biweekly payroll on Fridays, a raise after a year.
            if weekday == 6 {
                if firstPayday == nil { firstPayday = day }
                let weeks = calendar.dateComponents([.day], from: firstPayday!, to: day).day! / 7
                if weeks % 2 == 0 {
                    add(day, a.chequing, secondYear ? 3_312.48 : 3_084.16, "Northwind Software Payroll", "Salary")
                }
            }
            // USD freelance, paid out a couple of times a month.
            if chance(1.6 / 30) {
                add(day, a.usChecking, (r(350...1_650) / 25).rounded() * 25, "Upwork Escrow Inc", "Freelance")
            }

            // Fixed monthly costs.
            if dom == 1 {
                add(day, a.chequing, secondYear ? -2_250 : -2_150, "Liberty Village Properties", "Housing", note: "Rent")
            }
            if dom == 3 { add(day, a.visa, -84.75, "Rogers", "Utilities") }
            if dom == 9 {
                let month = calendar.component(.month, from: day)
                let winter = [12, 1, 2].contains(month)
                add(day, a.chequing, -(winter ? r(98...128) : r(46...74)), "Toronto Hydro", "Utilities")
            }
            if dom == 14 { add(day, a.visa, -55.00, "Fido Mobile", "Utilities") }
            if dom == 6 { add(day, a.visa, -20.99, "Netflix", "Entertainment") }
            if dom == 11 { add(day, a.visa, -12.99, "Spotify", "Entertainment") }
            if dom == 17 { add(day, a.visa, -3.99, "Apple iCloud", "Other") }
            if dom == 15 { add(day, a.chequing, -59.99, "GoodLife Fitness", "Health") }
            if dom == 8 { add(day, a.usCard, -10.00, "GitHub", "Other") }

            // Saving and investing.
            if dom == 2 {
                transfer(day, from: a.chequing, to: a.savings, secondYear ? 1_000 : 750,
                         out: "Transfer to EQ Bank", in: "Transfer from TD")
            }
            if dom == 16 {
                transfer(day, from: a.chequing, to: a.tfsa, 500,
                         out: "Wealthsimple Contribution", in: "Contribution")
            }
            if dom == 26 && chequing > 7_000 {
                transfer(day, from: a.chequing, to: a.savings, ((chequing - 4_000) / 500).rounded(.down) * 500,
                         out: "Transfer to EQ Bank", in: "Transfer from TD")
            }
            if dom == 27 && usChecking > 4_500 {
                transfer(day, from: a.usChecking, to: a.brokerage, ((usChecking - 2_000) / 500).rounded(.down) * 500,
                         out: "Fidelity Investments", in: "Electronic Funds Transfer")
            }
            if isLastOfMonth {
                add(day, a.savings, savings * 0.0275 / 12, "Interest Paid", "Interest")
            }

            // Card payoffs — the full statement balance.
            if dom == 24 && visaOwed > 0 {
                transfer(day, from: a.chequing, to: a.visa, visaOwed,
                         out: "TD Visa Payment", in: "Payment — Thank You")
            }
            if dom == 25 && usCardOwed > 0 {
                transfer(day, from: a.usChecking, to: a.usCard, usCardOwed,
                         out: "Chase Card Autopay", in: "Automatic Payment — Thank You")
            }

            // Groceries.
            if weekday == 1 {
                spend(day, r(68...168), pick(["Loblaws", "No Frills", "Farm Boy", "Metro"]), "Groceries")
            }
            if weekday == 4 && chance(0.55) {
                spend(day, r(12...46), pick(["Metro", "Farm Boy", "T&T Supermarket", "Sobeys"]), "Groceries")
            }
            if weekday == 7 && (8...14).contains(dom) {
                spend(day, r(160...265), "Costco Wholesale", "Groceries")
            }

            // Eating out.
            if isWeekday && chance(0.42) {
                let (name, range): (String, ClosedRange<Double>) = pick([
                    ("Tim Hortons", 2.6...8.4), ("Balzac's Coffee", 4.5...7.8), ("Starbucks", 5.2...8.9),
                ])
                spend(day, r(range), name, "Dining Out")
            }
            if isWeekday && chance(0.28) {
                let (name, range): (String, ClosedRange<Double>) = pick([
                    ("Banh Mi Boys", 13...19), ("Freshii", 13...17), ("Chipotle", 14...19),
                    ("Sansotei Ramen", 17...25), ("Pai Northern Thai", 22...34),
                ])
                spend(day, r(range), name, "Dining Out")
            }
            if (weekday == 6 || weekday == 7) && chance(0.6) {
                let (name, range): (String, ClosedRange<Double>) = pick([
                    ("Pizzeria Libretto", 44...86), ("Gusto 101", 62...138), ("Uber Eats", 27...56),
                    ("Uber Eats", 27...56), ("DoorDash", 24...49), ("Bar Raval", 48...110),
                    ("The Keg Steakhouse", 96...185),
                ])
                spend(day, r(range), name, "Dining Out")
            }

            // Getting around.
            if dom == 1 || dom == 15 { add(day, a.visa, -50.00, "PRESTO Auto-load", "Transport") }
            if dayIndex % 11 == 4 { spend(day, r(46...79), pick(["Petro-Canada", "Esso", "Shell"]), "Transport") }
            if chance(2.2 / 30) { spend(day, r(11...34), "Uber", "Transport") }
            if chance(1.2 / 30) { spend(day, r(6...16), "Green P Parking", "Transport") }

            // Everything else.
            if chance(3.2 / 30) {
                let (name, range): (String, ClosedRange<Double>) = pick([
                    ("Amazon.ca", 14...118), ("Amazon.ca", 14...118), ("Uniqlo", 39...112),
                    ("Indigo", 17...46), ("Canadian Tire", 18...94), ("Simons", 45...160),
                    ("IKEA", 70...310), ("Best Buy", 30...240),
                ])
                spend(day, r(range), name, "Shopping")
            }
            if chance(0.6 / 30) { add(day, a.visa, r(15...60), "Amazon.ca", "Refund") }
            if dom == 19 { spend(day, 42.00, "Crow's Nest Barbershop", "Personal Care") }
            if chance(1.8 / 30) { spend(day, r(9...48), "Shoppers Drug Mart", "Personal Care") }
            if daysBack == 610 || daysBack == 430 || daysBack == 245 || daysBack == 64 {
                add(day, a.chequing, -r(160...240), "Queen West Dental", "Health")
            }
            if chance(0.8 / 30) { spend(day, r(18...38), "Cineplex", "Entertainment") }
            if chance(0.25 / 30) { spend(day, r(115...240), "Ticketmaster", "Entertainment") }
            if chance(0.15 / 30) { add(day, a.cash, -r(10...30), "Kensington Market", "Groceries") }

            // Trips.
            for trip in trips where (trip.startDaysAgo - trip.length + 1...trip.startDaysAgo).contains(daysBack) {
                let tripDay = trip.startDaysAgo - daysBack
                if tripDay == 0 {
                    for booking in trip.bookings { add(day, booking.usd ? a.usCard : a.visa, -booking.amount, booking.merchant, "Travel") }
                }
                for _ in 0..<2 {
                    let (name, range) = pick(trip.dining)
                    add(day, trip.usd ? a.usCard : a.visa, -r(range), name, "Dining Out")
                }
                if chance(0.5) {
                    add(day, trip.usd ? a.usCard : a.visa, -r(trip.transit.1), trip.transit.0, "Transport")
                }
            }

            // Brokerage market value: a slow upward drift with daily noise and
            // one stretch of drawdown, so the chart reads like a real market.
            if isWeekday {
                let drawdown = (380...404).contains(daysBack)
                let drift = drawdown ? -0.0024 : 0.00058
                tfsaValue *= 1 + drift + gaussian(&rng) * 0.0062
                brokerageValue *= 1 + drift + gaussian(&rng) * 0.0072
            }
            for (account, value) in [(a.tfsa, tfsaValue), (a.brokerage, brokerageValue)] {
                snapshots.append(AccountValueSnapshot(
                    accountId: account, date: day, value: money(value), recordedAt: day.addingTimeInterval(20 * 3600)
                ))
            }

            dayIndex += 1
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? today.addingTimeInterval(86_400)
        }

        // The last few days look like a fresh bank sync: two still pending,
        // a handful waiting for review.
        let recent = txns.indices
            .filter { txns[$0].transferPairId == nil && txns[$0].date > today.addingTimeInterval(-5 * 86_400) }
            .sorted { txns[$0].date > txns[$1].date }
        for (n, i) in recent.prefix(6).enumerated() {
            txns[i].importSource = "plaid"
            txns[i].needsReview = true
            txns[i].isPending = n < 2
        }

        try container.transactionRepo.saveAll(txns)
        for snapshot in snapshots { try container.accountValueSnapshotRepo.save(snapshot) }
        return Counts(transactions: txns.count, snapshots: snapshots.count)
    }

    // MARK: - Trips

    private struct Booking { let merchant: String; let amount: Double; let usd: Bool }
    private struct Trip {
        let startDaysAgo: Int
        let length: Int
        let usd: Bool
        let bookings: [Booking]
        let dining: [(String, ClosedRange<Double>)]
        let transit: (String, ClosedRange<Double>)
    }

    private static let trips: [Trip] = [
        Trip(startDaysAgo: 540, length: 4, usd: false,
             bookings: [Booking(merchant: "VIA Rail Canada", amount: 184.20, usd: false),
                        Booking(merchant: "Airbnb", amount: 412.66, usd: false)],
             dining: [("Schwartz's Deli", 24...41), ("St-Viateur Bagel", 9...18), ("Joe Beef", 140...210), ("Café Olimpico", 5...11)],
             transit: ("STM Montréal", 3.75...11)),
        Trip(startDaysAgo: 300, length: 5, usd: true,
             bookings: [Booking(merchant: "Air Canada", amount: 486.31, usd: false),
                        Booking(merchant: "Ace Hotel New York", amount: 1_184.40, usd: true)],
             dining: [("Joe's Pizza", 9...18), ("Katz's Delicatessen", 31...52), ("Blue Bottle Coffee", 6...11), ("Los Tacos No. 1", 14...26)],
             transit: ("MTA NYC Transit", 2.9...34)),
        Trip(startDaysAgo: 96, length: 6, usd: false,
             bookings: [Booking(merchant: "WestJet", amount: 398.75, usd: false),
                        Booking(merchant: "Airbnb", amount: 864.12, usd: false)],
             dining: [("Japadog", 9...16), ("Miku Vancouver", 58...120), ("49th Parallel Coffee", 5...10), ("Earls Kitchen + Bar", 42...88)],
             transit: ("Compass Card", 3.2...12)),
    ]

    // MARK: - Budgets

    private func seedBudgets(categoriesByName cats: [String: UUID]) throws {
        let calendar = Calendar.current
        let monthStart = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        let created = daysAgo(Self.historyDays)

        func budget(_ category: String, _ amount: String, alert: String) throws {
            guard let categoryId = cats[category] else { return }
            let budget = Budget(
                id: UUID(), createdAt: created, categoryId: categoryId,
                amount: dec(amount), period: .monthly, startDate: monthStart,
                endDate: nil, rollover: false, alertThreshold: dec(alert)
            )
            try container.budgetRepo.save(budget)
        }

        try budget("Groceries", "650.00", alert: "0.80")
        try budget("Dining Out", "550.00", alert: "0.90")
        try budget("Transport", "300.00", alert: "0.85")
        try budget("Shopping", "300.00", alert: "0.80")
        try budget("Entertainment", "100.00", alert: "0.90")
        try budget("Personal Care", "120.00", alert: "0.85")
    }

    // MARK: - Helpers

    private func categoryLookup() throws -> [String: UUID] {
        Dictionary(
            try container.categoryRepo.fetchAll().map { ($0.name, $0.id) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Parse an exact decimal from its shortest string form so seeded money
    /// never inherits binary-float noise.
    private func dec(_ string: String) -> Decimal { Decimal(string: string) ?? 0 }

    /// A simulated amount, rounded to cents and stored as an exact Decimal.
    private func money(_ value: Double) -> Decimal { dec(String(format: "%.2f", value)) }

    /// A date `n` days before now, at the current time-of-day.
    private func daysAgo(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -n, to: Date()) ?? Date()
    }

    /// Standard normal sample (Box–Muller).
    private func gaussian(_ rng: inout SeededGenerator) -> Double {
        let u1 = Double.random(in: Double.ulpOfOne..<1, using: &rng)
        let u2 = Double.random(in: 0..<1, using: &rng)
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

/// SplitMix64 — tiny, fast, and deterministic, so the demo ledger is the same
/// on every reseed.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
#endif
