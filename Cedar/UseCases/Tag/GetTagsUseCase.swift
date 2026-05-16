import Foundation

/// Returns all tags, or the tags attached to a specific transaction.
struct GetTagsUseCase {

    private let tags: TagRepositoryProtocol

    init(tags: TagRepositoryProtocol) {
        self.tags = tags
    }

    func execute() throws -> [Tag] {
        try tags.fetchAll()
    }

    func execute(for transactionId: UUID) throws -> [Tag] {
        try tags.fetchTags(for: transactionId)
    }
}
