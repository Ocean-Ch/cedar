#if DEBUG
import Foundation

/// DEBUG-only seeder that fills an **empty** database with a realistic,
/// multi-currency (CAD + USD) demo dataset — accounts, transactions, transfers,
/// assets, liabilities, budgets, and a cached FX snapshot.
///
/// Enabled only under the **`Cedar-Mock`** scheme (`CEDAR_PLAID_ENV=mock`),
/// which routes the app to the isolated `cedar-mock.sqlite` file (see
/// `PlaidEnvironment`), so seeding never touches the real `cedar.sqlite`.
///
/// It writes exclusively through the app's own repositories — the same paths
/// the UI uses — so every row is schema-correct (Decimal-as-String, real
/// migrations) with no duplicated persistence logic. Compiled out of Release.
///
/// Idempotent by refusal: if any user data already exists it does nothing, so
/// re-running `make mock` on a populated mock DB is a safe no-op. To reseed,
/// wipe the file first with `make reset-mock-db`.
struct MockDataSeeder {

    let container: DependencyContainer

    // MARK: - Entry point

    /// Seeds the database iff it holds no user data yet. Never throws into the
    /// caller — a failed seed logs and leaves the app to start normally.
    func seedIfEmpty() {
        // NSLog (not print) so the summary is unbuffered and reliably visible
        // whether stdout is a terminal (`make mock`) or a file — same reason
        // DebugServer uses it. The `%@` form avoids treating interpolated text
        // as a format string.
        do {
            guard try isEmpty() else {
                NSLog("[MockDataSeeder] Database already has data — skipping seed.")
                return
            }
            try seedExchangeRates()
            let accounts = try seedAccounts()
            let categoriesByName = try categoryLookup()
            let txCount = try seedTransactions(accounts: accounts, categoriesByName: categoriesByName)
            let assets = try seedAssets()
            try seedLiabilities(assets: assets)
            try seedBudgets(categoriesByName: categoriesByName)
            NSLog("%@", "[MockDataSeeder] Seeded cedar-mock.sqlite: 8 accounts (CAD + USD), "
                + "\(txCount) transactions, 3 assets, 3 liabilities, 5 budgets.")
        } catch {
            NSLog("%@", "[MockDataSeeder] Seeding failed: \(error) — starting with an empty database.")
        }
    }

    // MARK: - Emptiness guard

    /// "Empty" means no *user* data. A fresh DB always carries the built-in
    /// system categories (seeded by Migration_001), so those are ignored here —
    /// only accounts, transactions, assets, and liabilities count.
    private func isEmpty() throws -> Bool {
        try container.accountRepo.fetchAll().isEmpty
            && container.transactionRepo.fetchAll(filter: TransactionFilter()).isEmpty
            && container.assetRepo.fetchAll().isEmpty
            && container.liabilityRepo.fetchAll().isEmpty
    }

    // MARK: - Exchange rates (USD pivot)

    /// Caches a plausible FX snapshot quoted against USD (the converter's
    /// pivot) and rebuilds the shared converter so the very first render already
    /// converts CAD balances into the display currency — no network needed.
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
        // Rebuild the process-wide converter from what we just cached.
        container.refreshExchangeRates.loadFromCache()
    }

    // MARK: - Accounts

    /// UUIDs of the seeded accounts, so transactions/transfers can reference them.
    private struct SeededAccounts {
        let tdChequing: UUID     // CAD
        let tdSavings: UUID      // CAD
        let scotiaVisa: UUID     // CAD (credit)
        let questrade: UUID      // CAD (investment)
        let cashCAD: UUID        // CAD
        let chaseChecking: UUID  // USD
        let chaseSapphire: UUID  // USD (credit)
        let fidelity: UUID       // USD (investment)
    }

    private func seedAccounts() throws -> SeededAccounts {
        let created = daysAgo(180)
        func account(_ name: String, _ type: AccountType, _ currency: String, _ opening: String) throws -> UUID {
            let acct = Account(
                id: UUID(), createdAt: created, name: name,
                type: type, currency: currency, openingBalance: dec(opening)
            )
            try container.accountRepo.save(acct)
            return acct.id
        }

        let accounts = SeededAccounts(
            tdChequing:    try account("TD Chequing",        .chequing,   "CAD", "3200.00"),
            tdSavings:     try account("TD Savings",         .savings,    "CAD", "15000.00"),
            scotiaVisa:    try account("Scotiabank Visa",    .credit,     "CAD", "-1250.00"),
            questrade:     try account("Questrade TFSA",     .investment, "CAD", "42000.00"),
            cashCAD:       try account("Cash (CAD)",         .cash,       "CAD", "300.00"),
            chaseChecking: try account("Chase Checking",     .chequing,   "USD", "5400.00"),
            chaseSapphire: try account("Chase Sapphire",     .credit,     "USD", "-800.00"),
            fidelity:      try account("Fidelity Brokerage", .investment, "USD", "28500.00")
        )
        return accounts
    }

    // MARK: - Transactions

    private func seedTransactions(
        accounts a: SeededAccounts,
        categoriesByName cats: [String: UUID]
    ) throws -> Int {
        var txns: [Transaction] = []

        // Core append, keyed on an explicit date.
        func add(
            on date: Date, _ account: UUID, _ amount: String, _ merchant: String,
            category: String? = nil, pending: Bool = false, needsReview: Bool = false,
            importSource: String? = nil, plaidCategory: String? = nil, note: String? = nil
        ) {
            txns.append(Transaction(
                id: UUID(), createdAt: date, accountId: account, amount: dec(amount),
                date: date, merchant: merchant, note: note,
                categoryId: category.flatMap { cats[$0] },
                isPending: pending, importSource: importSource,
                needsReview: needsReview, plaidCategory: plaidCategory
            ))
        }

        // Day-offset convenience over `add`.
        func tx(
            _ daysAgo: Int, _ account: UUID, _ amount: String, _ merchant: String,
            category: String? = nil, pending: Bool = false, needsReview: Bool = false,
            importSource: String? = nil, plaidCategory: String? = nil, note: String? = nil
        ) {
            add(on: self.daysAgo(daysAgo), account, amount, merchant,
                category: category, pending: pending, needsReview: needsReview,
                importSource: importSource, plaidCategory: plaidCategory, note: note)
        }

        func transfer(from: UUID, to: UUID, _ amount: String, daysAgo: Int, note: String) {
            let date = self.daysAgo(daysAgo)
            let pairId = UUID()
            let value = dec(amount)
            txns.append(Transaction(
                id: UUID(), createdAt: date, accountId: from, amount: -value, date: date,
                merchant: "Transfer", note: note, transferPairId: pairId
            ))
            txns.append(Transaction(
                id: UUID(), createdAt: date, accountId: to, amount: value, date: date,
                merchant: "Transfer", note: note, transferPairId: pairId
            ))
        }

        // Recurring monthly items — four cycles at ~30-day cadence.
        for i in 0..<4 {
            let m = i * 30
            tx(m + 5,  a.chaseChecking, "5200.00", "Acme Corp Payroll",   category: "Salary")
            tx(m + 3,  a.tdChequing,    "4800.00", "Northern Softworks",  category: "Salary")
            tx(m + 1,  a.tdChequing,   "-2100.00", "Rent — Landlord",     category: "Housing")
            tx(m + 8,  a.tdChequing,    "-142.30", "Toronto Hydro",       category: "Utilities")
            tx(m + 12, a.chaseChecking,  "-75.00", "Verizon",             category: "Utilities")
            tx(m + 15, a.tdChequing,     "-55.00", "GoodLife Fitness",    category: "Health")
            tx(m + 18, a.scotiaVisa,     "-20.99", "Netflix",             category: "Entertainment")
            tx(m + 20, a.chaseSapphire,  "-11.99", "Spotify",             category: "Entertainment")
        }

        // Recurring weekly items — 16 weeks, varied by index.
        let groceries = [("Loblaws", "-132.45"), ("No Frills", "-156.80"), ("Costco", "-118.20"), ("Metro", "-174.05")]
        let diningCAD = [("The Keg", "-48.60"), ("Tim Hortons", "-12.40"), ("Boston Pizza", "-64.20"), ("Earls", "-38.90")]
        let diningUSD = [("Chipotle", "-16.20"), ("Sweetgreen", "-22.10"), ("Shake Shack", "-14.75")]
        let transitCAD = [("Petro-Canada", "-72.00"), ("Presto Transit", "-15.50")]
        let transitUSD = [("Uber", "-24.30"), ("Lyft", "-18.90")]
        for i in 0..<16 {
            let w = i * 7
            let g = groceries[i % groceries.count]
            tx(w + 2, a.tdChequing, g.1, g.0, category: "Groceries")
            let dc = diningCAD[i % diningCAD.count]
            tx(w + 4, a.scotiaVisa, dc.1, dc.0, category: "Dining Out")
            let du = diningUSD[i % diningUSD.count]
            tx(w + 5, a.chaseSapphire, du.1, du.0, category: "Dining Out")
            let tc = transitCAD[i % transitCAD.count]
            tx(w + 6, a.tdChequing, tc.1, tc.0, category: "Transport")
            let tu = transitUSD[i % transitUSD.count]
            tx(w + 3, a.chaseSapphire, tu.1, tu.0, category: "Transport")
        }

        // One-off purchases and income across both currencies.
        tx(20, a.chaseSapphire,  "-215.99", "Amazon",              category: "Shopping")
        tx(35, a.scotiaVisa,      "-89.99", "Canadian Tire",       category: "Shopping")
        tx(15, a.tdChequing,     "-124.50", "Shoppers Drug Mart",  category: "Health")
        tx(10, a.tdSavings,        "14.32", "Interest",            category: "Interest")
        tx(22, a.chaseChecking,   "900.00", "Upwork Client",       category: "Freelance")
        tx(48, a.scotiaVisa,     "-642.80", "Air Canada",          category: "Travel")
        tx(60, a.chaseSapphire, "-1299.00", "Best Buy",            category: "Shopping", note: "New laptop")
        tx(5,  a.chaseSapphire,   "-49.99", "Apple Store",         category: "Entertainment")

        // Pending + needs-review rows (simulated Plaid imports, no live connection).
        tx(2, a.chaseSapphire, "-64.20", "Bruno's Trattoria", category: "Dining Out", pending: true)
        tx(1, a.scotiaVisa,    "-19.99", "App Store",         category: "Entertainment", pending: true)
        tx(4, a.tdChequing,    "-88.40", "Loblaws",           category: "Groceries",
           needsReview: true, importSource: "plaid", plaidCategory: "FOOD_AND_DRINK_GROCERIES")
        tx(3, a.chaseSapphire, "-45.00", "Uber",              category: "Transport",
           needsReview: true, importSource: "plaid", plaidCategory: "TRANSPORTATION_TAXIS_AND_RIDE_SHARES")

        // A spread of current-month activity so the dashboard's "this month"
        // view and budget utilization are populated no matter which day the seed
        // runs — the weekly cadence above thins out right after a month rolls
        // over. Spans both currencies and every budgeted category.
        add(on: thisMonth(0.15), a.tdChequing,   "-128.90", "No Frills",     category: "Groceries")
        add(on: thisMonth(0.55), a.tdChequing,   "-142.30", "Loblaws",       category: "Groceries")
        add(on: thisMonth(0.30), a.scotiaVisa,    "-52.40", "The Keg",       category: "Dining Out")
        add(on: thisMonth(0.70), a.chaseSapphire, "-19.80", "Chipotle",      category: "Dining Out")
        add(on: thisMonth(0.40), a.tdChequing,    "-64.00", "Petro-Canada",  category: "Transport")
        add(on: thisMonth(0.80), a.chaseSapphire, "-22.50", "Uber",          category: "Transport")
        add(on: thisMonth(0.50), a.chaseSapphire, "-14.99", "Spotify",       category: "Entertainment")
        add(on: thisMonth(0.60), a.chaseSapphire, "-78.20", "Amazon",        category: "Shopping")
        add(on: thisMonth(0.25), a.scotiaVisa,    "-45.60", "Canadian Tire", category: "Shopping")
        add(on: thisMonth(0.35), a.tdChequing,    "-35.00", "Rexall",        category: "Health")
        add(on: thisMonth(0.90), a.chaseChecking, "250.00", "Upwork Client", category: "Freelance")

        // Internal transfers (paired) — excluded from inflow/outflow by default.
        transfer(from: a.tdChequing,    to: a.tdSavings, "1000.00", daysAgo: 30, note: "Monthly savings")
        transfer(from: a.chaseChecking, to: a.fidelity,  "1500.00", daysAgo: 45, note: "Brokerage top-up")
        transfer(from: a.tdChequing,    to: a.scotiaVisa, "500.00", daysAgo: 14, note: "Credit card payment")

        try container.transactionRepo.saveAll(txns)
        return txns.count
    }

    // MARK: - Assets

    /// Names → UUID so linked liabilities can reference the right asset. Assets
    /// carry no currency of their own (entered in the display currency), so
    /// values read naturally against the USD default.
    private func seedAssets() throws -> [String: UUID] {
        func asset(
            _ name: String, _ type: AssetType, current: String,
            purchase: String, purchasedDaysAgo: Int
        ) throws -> UUID {
            let asset = Asset(
                id: UUID(), createdAt: daysAgo(120), name: name, type: type,
                purchasePrice: dec(purchase), purchaseDate: daysAgo(purchasedDaysAgo),
                currentValue: dec(current), valuationSource: .manual,
                valuedAt: daysAgo(7), metadata: [:], notes: nil
            )
            try container.assetRepo.save(asset)
            return asset.id
        }

        return [
            "civic": try asset("2022 Honda Civic", .vehicle, current: "24000.00", purchase: "31000.00", purchasedDaysAgo: 900),
            "condo": try asset("Condo — Toronto", .realEstate, current: "720000.00", purchase: "610000.00", purchasedDaysAgo: 1500),
            "laptop": try asset("MacBook Pro 16\"", .other, current: "1800.00", purchase: "2599.00", purchasedDaysAgo: 60),
        ]
    }

    // MARK: - Liabilities

    private func seedLiabilities(assets: [String: UUID]) throws {
        func liability(
            _ name: String, _ type: LiabilityType, original: String,
            balance: String, rate: String, linkedAssetId: UUID? = nil
        ) throws {
            let liability = Liability(
                id: UUID(), createdAt: daysAgo(120), name: name, type: type,
                originalAmount: dec(original), currentBalance: dec(balance),
                interestRate: dec(rate), linkedAssetId: linkedAssetId,
                linkedAccountId: nil, notes: nil
            )
            try container.liabilityRepo.save(liability)
        }

        try liability("Mortgage", .mortgage, original: "610000.00", balance: "540000.00", rate: "0.0489", linkedAssetId: assets["condo"])
        try liability("Auto Loan", .autoLoan, original: "31000.00", balance: "12400.00", rate: "0.0629", linkedAssetId: assets["civic"])
        try liability("Student Loan", .studentLoan, original: "45000.00", balance: "8900.00", rate: "0.0450")
    }

    // MARK: - Budgets

    private func seedBudgets(categoriesByName cats: [String: UUID]) throws {
        let calendar = Calendar.current
        let monthStart = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        let created = daysAgo(120)

        func budget(_ category: String, _ amount: String, alert: String) throws {
            guard let categoryId = cats[category] else { return }
            let budget = Budget(
                id: UUID(), createdAt: created, categoryId: categoryId,
                amount: dec(amount), period: .monthly, startDate: monthStart,
                endDate: nil, rollover: false, alertThreshold: dec(alert)
            )
            try container.budgetRepo.save(budget)
        }

        try budget("Groceries", "800.00", alert: "0.80")
        try budget("Dining Out", "400.00", alert: "0.90")
        try budget("Transport", "250.00", alert: "0.85")
        try budget("Entertainment", "150.00", alert: "0.90")
        try budget("Shopping", "350.00", alert: "0.80")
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

    /// A date `n` days before now, at the current time-of-day.
    private func daysAgo(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -n, to: Date()) ?? Date()
    }

    /// A date at `fraction` (0…1) through the current calendar month, never
    /// later than now. Even on the 1st this lands inside the month and in the
    /// past, so seeded "this month" rows always populate the dashboard's
    /// current period and budget utilization whenever `make mock` runs.
    private func thisMonth(_ fraction: Double) -> Date {
        let now = Date()
        let start = Calendar.current.dateInterval(of: .month, for: now)?.start ?? now
        return start.addingTimeInterval(now.timeIntervalSince(start) * fraction)
    }
}
#endif
