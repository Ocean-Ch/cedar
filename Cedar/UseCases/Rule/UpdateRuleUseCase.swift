import Foundation

/// Updates mutable fields on an existing rule.
struct UpdateRuleUseCase {

    struct Input {
        var id: UUID
        var name: String?
        var condition: RuleCondition?
        var action: RuleAction?
        var isActive: Bool?
    }

    private let rules: RuleRepositoryProtocol

    init(rules: RuleRepositoryProtocol) {
        self.rules = rules
    }

    func execute(_ input: Input) throws -> Rule {
        guard var rule = try rules.fetch(id: input.id) else {
            throw AppError.notFound
        }
        if let name = input.name {
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw AppError.validationFailed("Rule name cannot be empty")
            }
            rule.name = name
        }
        if let condition = input.condition {
            rule.condition = condition
        }
        if let action = input.action {
            rule.action = action
        }
        if let isActive = input.isActive {
            rule.isActive = isActive
        }

        try rules.save(rule)
        return rule
    }
}
