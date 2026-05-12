import Foundation

/// Creates a new category.
struct CreateCategoryUseCase {

    struct Input {
        var name: String
        var color: String
        var icon: String
        var parentCategoryId: UUID?
        var kind: CategoryKind = .expense
    }

    private let categories: CategoryRepositoryProtocol

    init(categories: CategoryRepositoryProtocol) {
        self.categories = categories
    }

    func execute(_ input: Input) throws -> Category {
        guard !input.name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AppError.validationFailed("Category name cannot be empty")
        }

        let category = Category(
            id: UUID(),
            createdAt: Date(),
            name: input.name,
            color: input.color,
            icon: input.icon,
            parentCategoryId: input.parentCategoryId,
            isSystem: false,
            kind: input.kind
        )

        try categories.save(category)
        return category
    }
}
