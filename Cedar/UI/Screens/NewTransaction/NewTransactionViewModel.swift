import Foundation

// MARK: - NewTransactionViewModel
// Owns CreateTransactionUseCase, UpdateTransactionUseCase, GetAccountsUseCase,
// GetCategoriesUseCase, GetTagsUseCase. Used as a sheet for both create and
// edit flows — sets didSave = true on success so the View can dismiss.

@Observable
final class NewTransactionViewModel {

    enum Mode: Equatable {
        case create
        case edit(transactionId: UUID)
    }

    // MARK: - Form state

    var amountText: String = ""
    var isExpense: Bool = true
    var date: Date = Date()
    var selectedAccountId: UUID? = nil
    var merchant: String = ""
    var selectedCategoryId: UUID? = nil
    var tagInput: String = ""
    var selectedTagIds: [UUID] = []
    var memo: String = ""

    // MARK: - Mode

    var mode: Mode = .create

    var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var headerTitle: String { isEditing ? "Edit Entry" : "Record Entry" }
    var saveButtonLabel: String { isEditing ? "Save Changes" : "Save Transaction" }

    // MARK: - Data state

    var accounts: [Account] = []
    var categories: [Category] = []
    var tags: [Tag] = []
    var isLoading = false
    var isSaving = false
    var errorMessage: String? = nil
    var didSave = false

    // MARK: - Computed helpers

    var selectedAccount: Account? {
        accounts.first { $0.id == selectedAccountId }
    }

    var selectedCategory: Category? {
        categories.first { $0.id == selectedCategoryId }
    }

    var selectedTags: [Tag] {
        tags.filter { selectedTagIds.contains($0.id) }
    }

    var parsedAmount: Decimal? {
        let cleaned = amountText.replacingOccurrences(of: ",", with: "")
        guard let value = Decimal(string: cleaned), value > 0 else { return nil }
        return isExpense ? -value : value
    }

    // MARK: - Use Cases

    private let createTransactionUseCase: CreateTransactionUseCase
    private let updateTransactionUseCase: UpdateTransactionUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getTagsUseCase: GetTagsUseCase

    // Pre-staged seed when constructed for editing — applied during load() once
    // accounts/categories/tags are available.
    private var pendingSeed: Transaction? = nil

    // MARK: - Init

    init(container: DependencyContainer) {
        self.createTransactionUseCase = container.createTransaction
        self.updateTransactionUseCase = container.updateTransaction
        self.getAccountsUseCase = container.getAccounts
        self.getCategoriesUseCase = container.getCategories
        self.getTagsUseCase = container.getTags
    }

    convenience init(container: DependencyContainer, editing transaction: Transaction) {
        self.init(container: container)
        self.mode = .edit(transactionId: transaction.id)
        self.pendingSeed = transaction
    }

    // MARK: - Load

    @MainActor
    func load() {
        isLoading = true
        errorMessage = nil
        do {
            accounts = try getAccountsUseCase.execute()
            categories = try getCategoriesUseCase.execute(.init(includeSystem: true, parentId: nil))
            tags = try getTagsUseCase.execute()

            if let seed = pendingSeed {
                applySeed(seed)
                pendingSeed = nil
            } else if selectedAccountId == nil {
                selectedAccountId = accounts.first?.id
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    @MainActor
    private func applySeed(_ txn: Transaction) {
        let absAmount = abs(NSDecimalNumber(decimal: txn.amount).doubleValue)
        amountText = String(format: "%.2f", absAmount)
        isExpense = txn.amount < 0
        date = txn.date
        selectedAccountId = txn.accountId
        merchant = txn.merchant
        selectedCategoryId = txn.categoryId
        memo = txn.note ?? ""

        if let existing = try? getTagsUseCase.execute(for: txn.id) {
            selectedTagIds = existing.map { $0.id }
        }
    }

    // MARK: - Save

    @MainActor
    func save() {
        guard let amount = parsedAmount else {
            errorMessage = "Enter a valid amount."
            return
        }
        guard let accountId = selectedAccountId else {
            errorMessage = "Select an account."
            return
        }
        guard !merchant.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage = "Payee name is required."
            return
        }

        isSaving = true
        errorMessage = nil
        do {
            switch mode {
            case .create:
                _ = try createTransactionUseCase.execute(.init(
                    accountId: accountId,
                    amount: amount,
                    date: date,
                    merchant: merchant,
                    note: memo.isEmpty ? nil : memo,
                    categoryId: selectedCategoryId,
                    tagIds: selectedTagIds,
                    receiptImagePath: nil,
                    isRecurring: false,
                    recurrenceRule: nil
                ))
            case .edit(let id):
                _ = try updateTransactionUseCase.execute(.init(
                    id: id,
                    amount: amount,
                    date: date,
                    merchant: merchant,
                    note: memo.isEmpty ? nil : memo,
                    categoryId: selectedCategoryId,
                    tagIds: selectedTagIds,
                    receiptImagePath: nil,
                    isRecurring: nil,
                    recurrenceRule: nil
                ))
            }
            didSave = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    // MARK: - Tag management
    // Phase 1B: selects existing tags by name. Creating new tags deferred to Phase 2.

    func addTagByName() {
        let name = tagInput.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if let existing = tags.first(where: { $0.name.lowercased() == name.lowercased() }),
           !selectedTagIds.contains(existing.id) {
            selectedTagIds.append(existing.id)
        }
        tagInput = ""
    }

    func removeTag(_ id: UUID) {
        selectedTagIds.removeAll { $0 == id }
    }

    func toggleTag(_ id: UUID) {
        if selectedTagIds.contains(id) {
            selectedTagIds.removeAll { $0 == id }
        } else {
            selectedTagIds.append(id)
        }
    }

    // MARK: - Reset

    @MainActor
    func reset() {
        amountText = ""
        isExpense = true
        date = Date()
        selectedAccountId = accounts.first?.id
        merchant = ""
        selectedCategoryId = nil
        tagInput = ""
        selectedTagIds = []
        memo = ""
        errorMessage = nil
        didSave = false
        mode = .create
        pendingSeed = nil
    }
}

// MARK: - Preview support

extension NewTransactionViewModel {
    static var preview: NewTransactionViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        let vm = NewTransactionViewModel(container: container)

        let now = Date()
        let acct0 = Account(id: UUID(), createdAt: now, name: "Premier Checking",   type: .chequing, currency: "USD", openingBalance: 42850)
        let acct1 = Account(id: UUID(), createdAt: now, name: "High-Yield Reserve", type: .savings,  currency: "USD", openingBalance: 215400)
        vm.accounts = [acct0, acct1]
        vm.selectedAccountId = acct0.id

        vm.categories = [
            Category(id: UUID(), createdAt: now, name: "Food & Dining",       color: "#77574d", icon: "fork.knife", parentCategoryId: nil, isSystem: false),
            Category(id: UUID(), createdAt: now, name: "Housing & Utilities", color: "#173124", icon: "house",      parentCategoryId: nil, isSystem: false),
        ]
        vm.tags = [
            Tag(id: UUID(), createdAt: now, name: "Groceries"),
            Tag(id: UUID(), createdAt: now, name: "Recurring"),
        ]
        return vm
    }
}
