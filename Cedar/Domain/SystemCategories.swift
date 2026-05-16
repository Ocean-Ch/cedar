import Foundation

// Canonical seed list for the built-in "system" categories. Both
// Migration_002_SeedSystemCategories (initial install) and
// RestoreSystemCategoriesUseCase (re-insert deleted defaults) read from this
// table so the two paths stay in lockstep.
//
// UUIDs are fixed and MUST NOT change — they're the key the restore flow uses
// to decide whether a default is missing.

enum SystemCategories {

    struct Seed {
        let id: UUID
        let name: String
        let icon: String
        let color: String
        let kind: CategoryKind
    }

    /// Frozen install date stamped on every seeded system category.
    static let seedCreatedAt: Date = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: "2024-01-01T00:00:00.000Z") ?? Date(timeIntervalSince1970: 1_704_067_200)
    }()

    static let all: [Seed] = [
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000001")!, name: "Housing",       icon: "house.fill",             color: "indigo",  kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000002")!, name: "Groceries",     icon: "cart.fill",              color: "green",   kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000003")!, name: "Dining Out",    icon: "fork.knife",             color: "orange",  kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000004")!, name: "Transport",     icon: "car.fill",               color: "blue",    kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000005")!, name: "Health",        icon: "cross.fill",             color: "red",     kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000006")!, name: "Entertainment", icon: "tv.fill",                color: "purple",  kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000007")!, name: "Shopping",      icon: "bag.fill",               color: "pink",    kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000008")!, name: "Personal Care", icon: "sparkles",               color: "teal",    kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000009")!, name: "Travel",        icon: "airplane",               color: "cyan",    kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000010")!, name: "Utilities",     icon: "bolt.fill",              color: "yellow",  kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000011")!, name: "Education",     icon: "book.fill",              color: "brown",   kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000012")!, name: "Savings",       icon: "banknote.fill",          color: "mint",    kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000013")!, name: "Income",        icon: "dollarsign.circle.fill", color: "emerald", kind: .income),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000014")!, name: "Other",         icon: "square.grid.2x2.fill",   color: "gray",    kind: .expense),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000101")!, name: "Salary",        icon: "briefcase.fill",          color: "emerald", kind: .income),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000102")!, name: "Freelance",     icon: "paintbrush.fill",         color: "mint",    kind: .income),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000103")!, name: "Interest",      icon: "percent",                 color: "teal",    kind: .income),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000104")!, name: "Dividend",      icon: "chart.line.uptrend.xyaxis", color: "cyan",  kind: .income),
        Seed(id: UUID(uuidString: "A1000000-0000-0000-0000-000000000105")!, name: "Refund",        icon: "arrow.uturn.left.circle", color: "blue",   kind: .income),
    ]
}
