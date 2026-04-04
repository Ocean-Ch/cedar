import Foundation

struct Rule: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var name: String
    var condition: RuleCondition
    var action: RuleAction
    var priority: Int
    var isActive: Bool
}
