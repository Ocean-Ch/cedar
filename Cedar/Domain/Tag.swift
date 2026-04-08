import Foundation

struct Tag: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var name: String
}
