import Foundation

struct Category: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var name: String
    var color: String
    var icon: String
    var parentCategoryId: UUID?
    var isSystem: Bool
}
