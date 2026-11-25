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
    /// ISO code the amount is being entered in. Nil = the selected account's
    /// own currency (the overwhelming default). When set to something else,
    /// the amount is converted on save and the entered figure is preserved
    /// as the row's original denomination.
    var selectedCurrency: String? = nil
    var isExpense: Bool = true {
        didSet {
            // A category from the other kind would silently invert meaning on
            // save (an expense tagged "Salary" makes no sense). Clear it on
            // toggle so the dropdown re-prompts the user.
            if oldValue != isExpense, let id = selectedCategoryId,
               let cat = categories.first(where: { $0.id == id }),
               cat.kind != currentKind {
                selectedCategoryId = nil
            }
        }
    }
    var date: Date = Date()
    var selectedAccountId: UUID? = nil
    var merchant: String = ""
    var selectedCategoryId: UUID? = nil
    var tagInput: String = ""
    var selectedTagIds: [UUID] = []
    var memo: String = ""

    // MARK: - Recurrence
    // The disclosure toggle drives both `isRepeating` and `isRepeatExpanded`
    // — the panel can't be "open but off." That keeps the rule we encode on
    // save unambiguously tied to what the user actually sees.

    var isRepeating: Bool = false
    var frequency: RecurrenceFrequency = .monthly
    var endsOnDate: Bool = false
    var endDate: Date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()

    // MARK: - Mode

    var mode: Mode = .create

    var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    // Same name as the toolbar button that opens it.
    var headerTitle: String { isEditing ? "Edit Transaction" : "New Transaction" }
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

    /// Categories restricted to the side the user is currently entering. The
    /// view binds to this — never to the raw `categories` array — so the
    /// dropdown can't surface an expense bucket when Income is selected.
    var filteredCategories: [Category] {
        categories.filter { $0.kind == currentKind }
    }

    var currentKind: CategoryKind { isExpense ? .expense : .income }

    // MARK: - Entry currency

    /// The code shown on the picker beside the amount field.
    var effectiveCurrency: String {
        selectedCurrency ?? selectedAccount?.currency ?? AppPreferences.displayCurrencyCode
    }

    /// Normalizes the picker: choosing the account's own currency clears the
    /// override so same-currency entries never store a redundant original.
    func setEnteredCurrency(_ code: String) {
        if code.uppercased() == selectedAccount?.currency.uppercased() {
            selectedCurrency = nil
        } else {
            selectedCurrency = code
        }
    }

    /// "≈ CA$1,367.20" hint under the amount when entering in a currency
    /// other than the account's. Nil when same-currency, unparsable, or no
    /// cached rate (save-time validation explains a missing rate).
    var conversionPreview: String? {
        guard let account = selectedAccount,
              effectiveCurrency.uppercased() != account.currency.uppercased(),
              let amount = parsedAmount else { return nil }
        let converter = CurrencyConverter.shared
        guard converter.canConvert(from: effectiveCurrency, to: account.currency) else { return nil }
        let converted = converter.convert(abs(amount), from: effectiveCurrency, to: account.currency)
        return "≈ " + NSDecimalNumber(decimal: converted).doubleValue
            .formatted(.currency(code: account.currency))
    }

    /// Label that appears above the merchant input. "Source" reads more
    /// honestly when logging income (a paycheck has a payer, not a payee).
    var merchantFieldLabel: String { isExpense ? "Payee" : "Source" }

    var merchantPlaceholder: String {
        isExpense ? "e.g. Hudson Coffee Roasters" : "e.g. Acme Corp"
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
        // Rows entered in a foreign currency re-open in that denomination —
        // editing the converted figure would silently re-author the entry.
        if let originalAmount = txn.originalAmount, let originalCurrency = txn.originalCurrency {
            amountText = String(format: "%.2f", abs(NSDecimalNumber(decimal: originalAmount).doubleValue))
            selectedCurrency = originalCurrency
        } else {
            let absAmount = abs(NSDecimalNumber(decimal: txn.amount).doubleValue)
            amountText = String(format: "%.2f", absAmount)
            selectedCurrency = nil
        }
        isExpense = txn.amount < 0
        date = txn.date
        selectedAccountId = txn.accountId
        merchant = txn.merchant
        selectedCategoryId = txn.categoryId
        memo = txn.note ?? ""

        if txn.isRecurring, let stored = txn.recurrenceRule,
           let parsed = RecurrenceRule.decode(stored) {
            isRepeating = true
            frequency = parsed.frequency
            if case .on(let date) = parsed.end {
                endsOnDate = true
                endDate = date
            } else {
                endsOnDate = false
            }
        } else {
            isRepeating = false
        }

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
            errorMessage = "\(merchantFieldLabel) is required."
            return
        }
        if isRepeating && endsOnDate && endDate <= date {
            errorMessage = "Recurrence end date must be after the start date."
            return
        }

        let rule: String? = isRepeating
            ? RecurrenceRule.encode(
                frequency: frequency,
                end: endsOnDate ? .on(endDate) : .never
            )
            : nil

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
                    isRecurring: isRepeating,
                    recurrenceRule: rule,
                    currency: selectedCurrency
                ))
            case .edit(let id):
                _ = try updateTransactionUseCase.execute(.init(
                    id: id,
                    amount: amount,
                    currency: selectedCurrency,
                    date: date,
                    merchant: merchant,
                    note: memo.isEmpty ? nil : memo,
                    categoryId: selectedCategoryId,
                    tagIds: selectedTagIds,
                    receiptImagePath: nil,
                    isRecurring: isRepeating,
                    recurrenceRule: rule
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
        selectedCurrency = nil
        isExpense = true
        date = Date()
        selectedAccountId = accounts.first?.id
        merchant = ""
        selectedCategoryId = nil
        tagInput = ""
        selectedTagIds = []
        memo = ""
        isRepeating = false
        frequency = .monthly
        endsOnDate = false
        endDate = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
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
            Category(id: UUID(), createdAt: now, name: "Food & Dining",       color: "#77574d", icon: "fork.knife", parentCategoryId: nil, isSystem: false, kind: .expense),
            Category(id: UUID(), createdAt: now, name: "Housing & Utilities", color: "#173124", icon: "house",      parentCategoryId: nil, isSystem: false, kind: .expense),
        ]
        vm.tags = [
            Tag(id: UUID(), createdAt: now, name: "Groceries"),
            Tag(id: UUID(), createdAt: now, name: "Recurring"),
        ]
        return vm
    }
}
