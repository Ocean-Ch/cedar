import Foundation

/// Returns all rules, optionally filtering to active only.
struct GetRulesUseCase {

    struct Input {
        var activeOnly: Bool
    }

    private let rules: RuleRepositoryProtocol

    init(rules: RuleRepositoryProtocol) {
        self.rules = rules
    }

    func execute(_ input: Input) throws -> [Rule] {
        input.activeOnly ? try rules.fetchActive() : try rules.fetchAll()
    }
}
