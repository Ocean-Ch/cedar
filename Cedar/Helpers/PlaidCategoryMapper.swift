import Foundation

/// Layer 2 of auto-categorization (after user rules, L1 — see
/// `CategorizationPipeline`): a deterministic, offline map from Plaid's
/// `personal_finance_category.detailed` taxonomy onto Cedar's built-in system
/// categories. Free, no model, no network — it only ever applies to Plaid
/// transactions, since those are the only ones that carry a `plaidCategory`.
///
/// Two things this intentionally does **not** do, by design:
///   • It maps only to the frozen **system** categories (keyed by the stable
///     `SystemCategories` UUIDs). Routing to user-created custom categories is
///     the job of `Rule`s and the on-device LLM layer, which see the live
///     category list. This map can't, and shouldn't, guess at them.
///   • It does **not** verify the mapped category still exists. A user may have
///     deleted a default. The *caller* is responsible for guarding the result
///     against the live category set before assigning it (so a deleted default
///     degrades to "no suggestion", never a dangling `categoryId`). Keeping the
///     integrity check out of here leaves this a pure, table-driven function.
///
/// Transfer-class primaries (`TRANSFER_IN`, `TRANSFER_OUT`, `LOAN_PAYMENTS`)
/// return `nil` on purpose: `PlaidSyncEngine` pairs those as transfers, and a
/// transfer is not spending — mislabeling one as an expense would pollute
/// spending reports. Unmatched transfers fall through to manual review.
enum PlaidCategoryMapper {

    /// Returns the built-in system category UUID that best fits a Plaid
    /// `personal_finance_category.detailed` value (e.g. `FOOD_AND_DRINK_GROCERIES`),
    /// or `nil` when there is no sensible built-in bucket (transfers, unknown
    /// values, or a `nil` category).
    static func cedarCategoryId(forPlaidDetailed detailed: String?) -> UUID? {
        guard let detailed, !detailed.isEmpty else { return nil }

        if let name = detailedOverrides[detailed] {
            return id(forSystemCategoryNamed: name)
        }
        // Every `detailed` value begins with its primary category token, so a
        // prefix match against the known primaries resolves the default bucket.
        for (primary, name) in primaryDefaults where detailed == primary || detailed.hasPrefix(primary + "_") {
            return id(forSystemCategoryNamed: name)
        }
        return nil
    }

    // MARK: - Taxonomy

    /// Default Cedar bucket per Plaid PFC primary. Transfer-class primaries are
    /// deliberately absent (see the type doc) so they resolve to `nil`.
    private static let primaryDefaults: [String: String] = [
        "INCOME": "Income",
        "BANK_FEES": "Other",
        "ENTERTAINMENT": "Entertainment",
        "FOOD_AND_DRINK": "Dining Out",
        "GENERAL_MERCHANDISE": "Shopping",
        "GENERAL_SERVICES": "Other",
        "GOVERNMENT_AND_NON_PROFIT": "Other",
        "HOME_IMPROVEMENT": "Housing",
        "MEDICAL": "Health",
        "PERSONAL_CARE": "Personal Care",
        "RENT_AND_UTILITIES": "Utilities",
        "TRANSPORTATION": "Transport",
        "TRAVEL": "Travel",
        // Some institutions emit a bare OTHER_* group; map it to the catch-all
        // Other bucket rather than leaving it uncategorized.
        "OTHER": "Other",
    ]

    /// Detailed values that map to a bucket other than their primary's default.
    private static let detailedOverrides: [String: String] = [
        // INCOME — split the generic "Income" bucket into the finer income kinds.
        "INCOME_WAGES": "Salary",
        "INCOME_SALARY": "Salary",
        "INCOME_CONTRACTOR": "Freelance",
        "INCOME_DIVIDENDS": "Dividend",
        "INCOME_INTEREST_EARNED": "Interest",
        "INCOME_TAX_REFUND": "Refund",
        // FOOD_AND_DRINK — groceries are a distinct bucket from dining out.
        "FOOD_AND_DRINK_GROCERIES": "Groceries",
        // GENERAL_SERVICES — education is its own bucket.
        "GENERAL_SERVICES_EDUCATION": "Education",
        // RENT_AND_UTILITIES — rent belongs under Housing, not Utilities.
        "RENT_AND_UTILITIES_RENT": "Housing",
    ]

    // MARK: - System-category resolution

    /// System category names → their frozen UUIDs, resolved once from the
    /// canonical seed list. Names are the stable identity of system categories
    /// (they cannot be renamed), so this keeps the map DRY without duplicating
    /// UUID literals from `SystemCategories`.
    private static let idsByName: [String: UUID] = Dictionary(
        SystemCategories.all.map { ($0.name, $0.id) },
        uniquingKeysWith: { first, _ in first }
    )

    private static func id(forSystemCategoryNamed name: String) -> UUID? {
        idsByName[name]
    }
}
