import Foundation

/// Evaluates a list of rules against a transaction and applies matching actions.
/// Returns the modified transaction and the tag IDs to add (for setTags calls by the caller).
enum RuleEngine {

    /// Applies all matching active rules to the transaction in priority order.
    /// Returns the modified transaction and the accumulated tag IDs to add.
    ///
    /// `validCategoryIds` guards `.setCategory` against the live category set:
    /// a rule targeting a category the user has since deleted degrades to a
    /// no-op rather than writing a dangling `categoryId`. (`DeleteCategoryUseCase`
    /// also deactivates or retargets such rules, but the guard keeps the engine
    /// safe against any rule row that slipped through.)
    static func apply(
        _ rules: [Rule],
        to transaction: Transaction,
        validCategoryIds: Set<UUID>
    ) -> (Transaction, [UUID]) {
        var result = transaction
        var tagIdsToAdd: [UUID] = []

        for rule in rules.sorted(by: { $0.priority < $1.priority }) {
            guard rule.isActive, matches(rule.condition, transaction: result) else { continue }
            applyAction(rule.action, to: &result, tagIds: &tagIdsToAdd, validCategoryIds: validCategoryIds)
        }

        return (result, tagIdsToAdd)
    }

    /// Whether a single condition matches. Internal (not private) so the rule
    /// editor's live "would match N transactions" preview can reuse the exact
    /// matching semantics.
    static func matches(_ condition: RuleCondition, transaction: Transaction) -> Bool {
        switch condition {
        case .merchantContains(let substring):
            return transaction.merchant.localizedCaseInsensitiveContains(substring)
        case .noteContains(let substring):
            return transaction.note?.localizedCaseInsensitiveContains(substring) ?? false
        case .amountGreaterThan(let threshold):
            return transaction.amount > threshold
        case .amountLessThan(let threshold):
            return transaction.amount < threshold
        case .accountIs(let accountId):
            return transaction.accountId == accountId
        case .isExpense:
            return transaction.amount < 0
        case .isIncome:
            return transaction.amount > 0
        case .allOf(let conditions):
            return !conditions.isEmpty
                && conditions.allSatisfy { matches($0, transaction: transaction) }
        }
    }

    private static func applyAction(
        _ action: RuleAction,
        to transaction: inout Transaction,
        tagIds: inout [UUID],
        validCategoryIds: Set<UUID>
    ) {
        switch action {
        case .setCategory(let id):
            if transaction.categoryId == nil, validCategoryIds.contains(id) {
                transaction.categoryId = id
            }
        case .addTag(let id):
            if !tagIds.contains(id) {
                tagIds.append(id)
            }
        case .setMerchantName(let name):
            transaction.merchant = name
        case .transferToAccount:
            // Creates a second row, which a per-transaction pass can't —
            // `BrokerageContribution.ruleLinks` applies it after this.
            break
        }
    }
}
