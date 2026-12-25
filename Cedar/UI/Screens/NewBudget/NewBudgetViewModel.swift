import Foundation

// MARK: - NewBudgetViewModel
// Owns CreateBudgetUseCase / UpdateBudgetUseCase / DeleteBudgetUseCase plus
// the supporting category + summary reads. Used as a sheet for both create
// and edit flows — sets didSave = true on success so the View can dismiss.
//
// In create mode, the category picker is filtered to expense categories
// that do not already have a budget (the create use case rejects duplicates
// with a validation error; this just keeps that invariant out of the UI).
// In edit mode, category / startDate / period boundaries are immutable;
// the update use case only takes amount / period / rollover / alertThreshold.

@Observable
final class NewBudgetViewModel {

    enum Mode: Equatable {
        case create
        case edit(budgetId: UUID)
    }

    // MARK: - Form state

    var selectedCategoryId: UUID? = nil
    var amountText: String = ""
    /// Initial value re-seeded from `preferences.defaultBudgetPeriod` in `reset()`.
    var period: BudgetPeriod = .monthly
    var startDate: Date = Date()
    var endDate: Date = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
    var rollover: Bool = false
    /// Stored as an integer percent (0–100) to keep the UI picker arithmetic
    /// honest. Converted to the 0…1 Decimal the use case expects on save.
    var alertPercent: Int = 90

    // MARK: - Mode

    var mode: Mode = .create

    var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var headerTitle: String { isEditing ? "Edit Budget" : "New Budget" }
    var saveButtonLabel: String { isEditing ? "Save Changes" : "Save Budget" }

    // MARK: - Data state

    /// All expense categories — system + user.
    var categories: [Category] = []
    /// Category ids that already have a budget. In create mode the picker
    /// hides these; in edit mode they're shown so the current row stays
    /// selectable.
    var budgetedCategoryIds: Set<UUID> = []

    /// Categories the picker shows. Includes the currently-edited row's
    /// category in edit mode even though it's "budgeted" (otherwise the
    /// picker would render its own selection as missing).
    var availableCategories: [Category] {
        guard !isEditing else { return categories }
        return categories.filter { !budgetedCategoryIds.contains($0.id) }
    }

    var isLoading = false
    var isSaving = false
    var isDeleting = false
    var errorMessage: String? = nil
    var didSave = false

    // MARK: - Computed helpers

    var parsedAmount: Decimal? {
        let cleaned = amountText.replacingOccurrences(of: ",", with: "")
        guard let value = Decimal(string: cleaned), value > 0 else { return nil }
        return value
    }

    /// The picker stops for when a budget starts reading as nearly spent.
    /// A stored value between the stops (set by an agent, or by an older
    /// default) joins them, so an edit never opens with nothing selected.
    var alertOptions: [Int] {
        Set([50, 75, 90, 100, alertPercent]).sorted()
    }

    // MARK: - Use Cases

    private let createBudgetUseCase: CreateBudgetUseCase
    private let updateBudgetUseCase: UpdateBudgetUseCase
    private let deleteBudgetUseCase: DeleteBudgetUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getAllBudgetSummariesUseCase: GetAllBudgetSummariesUseCase
    private let getSpendingByCategoryUseCase: GetSpendingByCategoryUseCase
    private let preferences: AppPreferences

    private var pendingSeed: Budget? = nil

    // MARK: - Init

    init(container: DependencyContainer) {
        self.createBudgetUseCase = container.createBudget
        self.updateBudgetUseCase = container.updateBudget
        self.deleteBudgetUseCase = container.deleteBudget
        self.getCategoriesUseCase = container.getCategories
        self.getAllBudgetSummariesUseCase = container.getAllBudgetSummaries
        self.getSpendingByCategoryUseCase = container.getSpendingByCategory
        self.preferences = container.preferences
        self.period = container.preferences.defaultBudgetPeriod
    }

    convenience init(container: DependencyContainer, editing budget: Budget) {
        self.init(container: container)
        self.mode = .edit(budgetId: budget.id)
        self.pendingSeed = budget
    }

    /// A new budget for a category the user is already looking at.
    convenience init(container: DependencyContainer, for categoryId: UUID) {
        self.init(container: container)
        self.selectedCategoryId = categoryId
    }

    // MARK: - Default category

    /// Where a new budget most likely belongs: the category with the most
    /// spending this month that has no budget yet. Falls back to the first
    /// unbudgeted category when nothing has been spent.
    private func suggestedCategoryId() throws -> UUID? {
        let available = Set(availableCategories.map(\.id))
        if let month = Calendar.current.dateInterval(of: .month, for: Date()) {
            let spending = try getSpendingByCategoryUseCase.execute(
                .init(interval: month, includeSubcategories: false))
            if let top = spending
                .filter({ available.contains($0.category.id) })
                .max(by: { $0.amount < $1.amount }) {
                return top.category.id
            }
        }
        return availableCategories.first?.id
    }

    // MARK: - Load

    @MainActor
    func load() {
        isLoading = true
        errorMessage = nil
        do {
            categories = try getCategoriesUseCase.execute(
                .init(includeSystem: true, parentId: nil, kind: .expense)
            )
            let summaries = try getAllBudgetSummariesUseCase.execute(.init(asOf: Date()))
            budgetedCategoryIds = Set(summaries.map { $0.budget.categoryId })

            if let seed = pendingSeed {
                applySeed(seed)
                pendingSeed = nil
            } else if !isEditing {
                // Re-seed period on every open so changes in Settings take
                // effect immediately — init only fires once, and `reset()`
                // only runs after a successful save.
                period = preferences.defaultBudgetPeriod
                if selectedCategoryId == nil {
                    selectedCategoryId = try suggestedCategoryId()
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    @MainActor
    private func applySeed(_ budget: Budget) {
        selectedCategoryId = budget.categoryId
        amountText = budget.amount.formattedForInput()
        period = budget.period
        startDate = budget.startDate
        if let end = budget.endDate { endDate = end }
        rollover = budget.rollover
        let pct = (NSDecimalNumber(decimal: budget.alertThreshold).doubleValue * 100).rounded()
        alertPercent = Int(pct)
    }

    // MARK: - Save

    @MainActor
    func save() {
        guard let amount = parsedAmount else {
            errorMessage = "Enter a valid amount."
            return
        }
        guard let categoryId = selectedCategoryId else {
            errorMessage = "Select a category."
            return
        }
        if period == .custom && endDate <= startDate {
            errorMessage = "End date must be after the start date."
            return
        }
        let threshold = Decimal(alertPercent) / Decimal(100)

        isSaving = true
        errorMessage = nil
        do {
            switch mode {
            case .create:
                _ = try createBudgetUseCase.execute(.init(
                    categoryId: categoryId,
                    amount: amount,
                    period: period,
                    startDate: startDate,
                    endDate: period == .custom ? endDate : nil,
                    rollover: rollover,
                    alertThreshold: threshold
                ))
            case .edit(let id):
                _ = try updateBudgetUseCase.execute(.init(
                    id: id,
                    amount: amount,
                    period: period,
                    rollover: rollover,
                    alertThreshold: threshold
                ))
            }
            didSave = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    // MARK: - Delete

    @MainActor
    func delete() {
        guard case .edit(let id) = mode else { return }
        isDeleting = true
        errorMessage = nil
        do {
            try deleteBudgetUseCase.execute(.init(id: id))
            didSave = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isDeleting = false
    }

    // MARK: - Reset

    @MainActor
    func reset() {
        selectedCategoryId = nil
        amountText = ""
        period = preferences.defaultBudgetPeriod
        startDate = Date()
        endDate = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
        rollover = false
        alertPercent = 90
        isSaving = false
        isDeleting = false
        errorMessage = nil
        didSave = false
        mode = .create
        pendingSeed = nil
    }
}

// MARK: - Decimal helper

private extension Decimal {
    /// Renders a Decimal as a plain dotted-decimal string suitable for the
    /// amount text field, dropping trailing zeros past two places.
    func formattedForInput() -> String {
        let dbl = NSDecimalNumber(decimal: self).doubleValue
        return String(format: "%.2f", dbl)
    }
}

// MARK: - Preview support

extension NewBudgetViewModel {
    static var preview: NewBudgetViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = NewBudgetViewModel(container: container)
        let now = Date()
        vm.categories = [
            Category(id: UUID(), createdAt: now, name: "Housing & Utilities",
                     color: "#173124", icon: "house", parentCategoryId: nil, isSystem: false, kind: .expense),
            Category(id: UUID(), createdAt: now, name: "Food & Dining",
                     color: "#77574d", icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense),
            Category(id: UUID(), createdAt: now, name: "Transport",
                     color: "#3d4a5f", icon: "car", parentCategoryId: nil, isSystem: false, kind: .expense),
        ]
        vm.selectedCategoryId = vm.categories.first?.id
        vm.amountText = "1500.00"
        return vm
    }
}
