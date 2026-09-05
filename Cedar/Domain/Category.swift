import Foundation

enum CategoryKind: String, Codable, CaseIterable, Equatable {
    case expense
    case income
}

struct Category: Equatable, Hashable, Identifiable {
    let id: UUID
    let createdAt: Date
    var name: String
    var color: String
    var icon: String
    var parentCategoryId: UUID?
    var isSystem: Bool
    var kind: CategoryKind
}
