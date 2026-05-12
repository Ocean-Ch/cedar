import Foundation

/// Returns categories, optionally filtered by system flag, parent, and kind.
struct GetCategoriesUseCase {

    struct Input {
        var includeSystem: Bool
        var parentId: UUID?
        var kind: CategoryKind? = nil
    }

    private let categories: CategoryRepositoryProtocol

    init(categories: CategoryRepositoryProtocol) {
        self.categories = categories
    }

    func execute(_ input: Input) throws -> [Category] {
        let pool: [Category]
        if let parentId = input.parentId {
            pool = try categories.fetchChildren(of: parentId)
        } else {
            pool = try categories.fetchAll()
        }

        return pool.filter { category in
            if !input.includeSystem && category.isSystem { return false }
            if let kind = input.kind, category.kind != kind { return false }
            return true
        }
    }
}
