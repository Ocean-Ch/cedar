import Foundation

/// Deletes a rule.
struct DeleteRuleUseCase {

    struct Input {
        var id: UUID
    }

    private let rules: RuleRepositoryProtocol

    init(rules: RuleRepositoryProtocol) {
        self.rules = rules
    }

    func execute(_ input: Input) throws {
        guard try rules.fetch(id: input.id) != nil else {
            throw AppError.notFound
        }
        try rules.delete(id: input.id)
    }
}
