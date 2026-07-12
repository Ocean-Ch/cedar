import Foundation

/// Updates a category's name, color, icon, or kind (system categories included).
struct UpdateCategoryUseCase {

    struct Input {
        var id: UUID
        var name: String?
        var color: String?
        var icon: String?
        var kind: CategoryKind?
    }

    private let categories: CategoryRepositoryProtocol

    init(categories: CategoryRepositoryProtocol) {
        self.categories = categories
    }

    func execute(_ input: Input) throws -> Category {
        guard var category = try categories.fetch(id: input.id) else {
            throw AppError.notFound
        }
        if let name = input.name {
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw AppError.validationFailed("Category name cannot be empty")
            }
            category.name = name
        }
        if let color = input.color {
            category.color = color
        }
        if let icon = input.icon {
            category.icon = icon
        }
        if let kind = input.kind {
            category.kind = kind
        }

        try categories.save(category)
        return category
    }
}
