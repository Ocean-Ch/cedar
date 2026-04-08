import Foundation

/// Updates rule priorities to match the given ordered list of IDs.
struct ReorderRulesUseCase {

    struct Input {
        var orderedIds: [UUID]
    }

    private let rules: RuleRepositoryProtocol

    init(rules: RuleRepositoryProtocol) {
        self.rules = rules
    }

    func execute(_ input: Input) throws {
        guard !input.orderedIds.isEmpty else { return }
        try rules.updatePriorities(input.orderedIds)
    }
}
