import Foundation

/// Creates a new automation rule.
struct CreateRuleUseCase {

    struct Input {
        var name: String
        var condition: RuleCondition
        var action: RuleAction
        var priority: Int?
    }

    private let rules: RuleRepositoryProtocol

    init(rules: RuleRepositoryProtocol) {
        self.rules = rules
    }

    func execute(_ input: Input) throws -> Rule {
        guard !input.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Rule name cannot be empty")
        }

        let allRules = try rules.fetchAll()
        let priority = input.priority ?? (allRules.map { $0.priority }.max().map { $0 + 1 } ?? 0)

        let rule = Rule(
            id: UUID(),
            createdAt: Date(),
            name: input.name,
            condition: input.condition,
            action: input.action,
            priority: priority,
            isActive: true
        )

        try rules.save(rule)
        return rule
    }
}
