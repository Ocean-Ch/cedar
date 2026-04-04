import Foundation

/// Renames an existing tag.
struct UpdateTagUseCase {

    struct Input {
        var id: UUID
        var name: String
    }

    private let tags: TagRepositoryProtocol

    init(tags: TagRepositoryProtocol) {
        self.tags = tags
    }

    func execute(_ input: Input) throws -> Tag {
        guard var tag = try tags.fetch(id: input.id) else {
            throw AppError.notFound
        }
        guard !input.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Tag name cannot be empty")
        }
        tag.name = input.name
        try tags.save(tag)
        return tag
    }
}
