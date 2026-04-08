import Foundation

/// Returns all tags.
struct GetTagsUseCase {

    private let tags: TagRepositoryProtocol

    init(tags: TagRepositoryProtocol) {
        self.tags = tags
    }

    func execute() throws -> [Tag] {
        try tags.fetchAll()
    }
}
