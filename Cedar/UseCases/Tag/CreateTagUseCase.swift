import Foundation

/// Creates a new tag.
struct CreateTagUseCase {

    struct Input {
        var name: String
    }

    private let tags: TagRepositoryProtocol

    init(tags: TagRepositoryProtocol) {
        self.tags = tags
    }

    func execute(_ input: Input) throws -> Tag {
        guard !input.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Tag name cannot be empty")
        }

        let tag = Tag(
            id: UUID(),
            createdAt: Date(),
            name: input.name
        )

        try tags.save(tag)
        return tag
    }
}
