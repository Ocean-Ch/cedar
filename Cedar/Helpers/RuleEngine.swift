import Foundation

/// Evaluates a list of rules against a transaction and applies matching actions.
/// Returns the modified transaction and the tag IDs to add (for setTags calls by the caller).
enum RuleEngine {

    /// Applies all matching active rules to the transaction in priority order.
    /// Returns the modified transaction and the accumulated tag IDs to add.
    static func apply(_ rules: [Rule], to transaction: Transaction) -> (Transaction, [UUID]) {
        var result = transaction
        var tagIdsToAdd: [UUID] = []

        for rule in rules.sorted(by: { $0.priority < $1.priority }) {
            guard rule.isActive, matches(rule.condition, transaction: result) else { continue }
            applyAction(rule.action, to: &result, tagIds: &tagIdsToAdd)
        }

        return (result, tagIdsToAdd)
    }

    private static func matches(_ condition: RuleCondition, transaction: Transaction) -> Bool {
        switch condition {
        case .merchantContains(let substring):
            return transaction.merchant.localizedCaseInsensitiveContains(substring)
        case .amountGreaterThan(let threshold):
            return transaction.amount > threshold
        case .amountLessThan(let threshold):
            return transaction.amount < threshold
        }
    }

    private static func applyAction(_ action: RuleAction, to transaction: inout Transaction, tagIds: inout [UUID]) {
        switch action {
        case .setCategory(let id):
            if transaction.categoryId == nil {
                transaction.categoryId = id
            }
        case .addTag(let id):
            if !tagIds.contains(id) {
                tagIds.append(id)
            }
        case .setMerchantName(let name):
            transaction.merchant = name
        }
    }
}
