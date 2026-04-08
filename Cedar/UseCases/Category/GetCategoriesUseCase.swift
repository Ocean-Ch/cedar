import Foundation

/// Returns categories, optionally filtered by system flag and parent.
struct GetCategoriesUseCase {

    struct Input {
        var includeSystem: Bool
        var parentId: UUID?
    }

    private let categories: CategoryRepositoryProtocol

    init(categories: CategoryRepositoryProtocol) {
        self.categories = categories
    }

    func execute(_ input: Input) throws -> [Category] {
        if let parentId = input.parentId {
            let children = try categories.fetchChildren(of: parentId)
            return input.includeSystem ? children : children.filter { !$0.isSystem }
        }
        let all = try categories.fetchAll()
        return input.includeSystem ? all : all.filter { !$0.isSystem }
    }
}
