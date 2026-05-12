import Foundation

/// Re-inserts any default (system) categories that aren't currently in the
/// database. Idempotent: matches against the canonical `SystemCategories.all`
/// seed list by UUID, so already-present defaults are left alone.
struct RestoreSystemCategoriesUseCase {

    struct Output {
        let restored: [Category]
    }

    private let categories: CategoryRepositoryProtocol

    init(categories: CategoryRepositoryProtocol) {
        self.categories = categories
    }

    @discardableResult
    func execute() throws -> Output {
        let existing = try categories.fetchAll()
        let existingIds = Set(existing.map(\.id))

        var restored: [Category] = []
        for seed in SystemCategories.all where !existingIds.contains(seed.id) {
            let category = Category(
                id: seed.id,
                createdAt: SystemCategories.seedCreatedAt,
                name: seed.name,
                color: seed.color,
                icon: seed.icon,
                parentCategoryId: nil,
                isSystem: true,
                kind: seed.kind
            )
            try categories.save(category)
            restored.append(category)
        }
        return Output(restored: restored)
    }

    /// Number of seed defaults currently absent. Used to decide whether to
    /// show a "Restore Defaults" affordance.
    func missingCount() throws -> Int {
        let existingIds = Set(try categories.fetchAll().map(\.id))
        return SystemCategories.all.reduce(0) { count, seed in
            count + (existingIds.contains(seed.id) ? 0 : 1)
        }
    }
}
