import SwiftUI

// MARK: - RuleEditorViewModel
// Owns the create/edit form for one categorization rule: a set of AND-ed
// condition drafts, one action, and the "re-apply now" choice. On save it
// persists the rule and immediately runs the categorization backfill so the
// rule takes effect on existing transactions, not just future imports.

@Observable
final class RuleEditorViewModel: Identifiable {

    enum Mode: Equatable {
        case create
        case edit(ruleId: UUID)
    }

    // MARK: - Condition drafts

    /// The user-facing condition vocabulary. One draft row per condition;
    /// multiple rows combine as `RuleCondition.allOf`.
    enum ConditionKind: String, CaseIterable, Identifiable {
        case merchantContains
        case noteContains
        case amountGreaterThan
        case amountLessThan
        case accountIs
        case isExpense
        case isIncome

        var id: String { rawValue }

        var label: String {
            switch self {
            case .merchantContains:  return "Merchant contains"
            case .noteContains:      return "Note contains"
            case .amountGreaterThan: return "Amount greater than"
            case .amountLessThan:    return "Amount less than"
            case .accountIs:         return "Account is"
            case .isExpense:         return "Is an expense"
            case .isIncome:          return "Is income"
            }
        }

        var needsText: Bool { self == .merchantContains || self == .noteContains }
        var needsAmount: Bool { self == .amountGreaterThan || self == .amountLessThan }
        var needsAccount: Bool { self == .accountIs }
    }

    struct ConditionDraft: Identifiable {
        let id = UUID()
        var kind: ConditionKind = .merchantContains
        var text: String = ""
        var amount: String = ""
        var accountId: UUID?
    }

    enum ActionKind: String, CaseIterable {
        case setCategory
        case addTag
        case setMerchantName
        case transferToAccount

        var label: String {
            switch self {
            case .setCategory:       return "Set category"
            case .addTag:            return "Add tag"
            case .setMerchantName:   return "Rename merchant"
            case .transferToAccount: return "Transfer to account"
            }
        }
    }

    // MARK: - Form state

    let id = UUID()
    var mode: Mode = .create
    var name: String = ""
    var conditions: [ConditionDraft] = [ConditionDraft()]
    var actionKind: ActionKind = .setCategory
    var selectedCategoryId: UUID?
    var selectedTagId: UUID?
    var renameTo: String = ""
    var selectedDestinationId: UUID?
    /// When true, saving also re-derives transactions whose category was set
    /// by an auto layer (rule / Plaid map / assistant). Rows the user
    /// categorized are never touched either way.
    var reapplyToAuto = false

    // MARK: - Picker + preview data

    var categories: [Category] = []
    var tags: [Tag] = []
    var accounts: [Account] = []
    /// Accounts a "Transfer to account" rule can send money into — the
    /// market-valued ones (see `BrokerageContribution`).
    var transferDestinations: [Account] = []
    /// Snapshot for the live "matches N transactions" preview. Transfer legs
    /// are excluded — the pipeline never categorizes them.
    private var previewTransactions: [Transaction] = []

    // MARK: - UI state

    var isSaving = false
    var errorMessage: String? = nil
    var didSave = false
    /// After a successful save: human summary of what the backfill did
    /// ("Categorized 12 transactions."), for the presenting screen to surface.
    /// `nil` when the run changed nothing.
    private(set) var applySummary: String?

    var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    var headerTitle: String { isEditing ? "Edit Rule" : "New Rule" }
    var saveButtonLabel: String { isEditing ? "Save Changes" : "Save Rule" }

    // MARK: - Use cases

    private let createRuleUseCase: CreateRuleUseCase
    private let updateRuleUseCase: UpdateRuleUseCase
    private let suggestCategoriesUseCase: SuggestCategoriesUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getTagsUseCase: GetTagsUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let getTransactionsUseCase: GetTransactionsUseCase
    private let getAccountValueHistoryUseCase: GetAccountValueHistoryUseCase
    private let applyTransferRulesUseCase: ApplyTransferRulesUseCase

    // MARK: - Init

    init(container: DependencyContainer) {
        self.createRuleUseCase = container.createRule
        self.updateRuleUseCase = container.updateRule
        self.suggestCategoriesUseCase = container.suggestCategories
        self.getCategoriesUseCase = container.getCategories
        self.getTagsUseCase = container.getTags
        self.getAccountsUseCase = container.getAccounts
        self.getTransactionsUseCase = container.getTransactions
        self.getAccountValueHistoryUseCase = container.getAccountValueHistory
        self.applyTransferRulesUseCase = container.applyTransferRules
    }

    /// Edit an existing rule: decompose its stored condition/action back into
    /// form drafts.
    convenience init(container: DependencyContainer, editing rule: Rule) {
        self.init(container: container)
        mode = .edit(ruleId: rule.id)
        name = rule.name
        conditions = Self.drafts(from: rule.condition)
        switch rule.action {
        case .setCategory(let categoryId):
            actionKind = .setCategory
            selectedCategoryId = categoryId
        case .addTag(let tagId):
            actionKind = .addTag
            selectedTagId = tagId
        case .setMerchantName(let newName):
            actionKind = .setMerchantName
            renameTo = newName
        case .transferToAccount(let accountId):
            actionKind = .transferToAccount
            selectedDestinationId = accountId
        }
    }

    /// "Always categorize like this…" — seed the form from a transaction. The
    /// re-apply toggle defaults on: the user is explicitly fixing labels, so
    /// the rule should correct the auto-categorized siblings too.
    convenience init(container: DependencyContainer, seedTransaction txn: Transaction) {
        self.init(container: container)
        var draft = ConditionDraft()
        draft.kind = .merchantContains
        draft.text = txn.merchant
        conditions = [draft]
        name = "Categorize \(txn.merchant)"
        actionKind = .setCategory
        selectedCategoryId = txn.categoryId
        reapplyToAuto = true
    }

    private static func drafts(from condition: RuleCondition) -> [ConditionDraft] {
        switch condition {
        case .allOf(let subconditions):
            // Flatten recursively — the editor only writes one level, but be
            // defensive about what's in the store.
            return subconditions.flatMap(drafts(from:))
        case .merchantContains(let s):
            var d = ConditionDraft(); d.kind = .merchantContains; d.text = s; return [d]
        case .noteContains(let s):
            var d = ConditionDraft(); d.kind = .noteContains; d.text = s; return [d]
        case .amountGreaterThan(let value):
            var d = ConditionDraft(); d.kind = .amountGreaterThan; d.amount = "\(value)"; return [d]
        case .amountLessThan(let value):
            var d = ConditionDraft(); d.kind = .amountLessThan; d.amount = "\(value)"; return [d]
        case .accountIs(let accountId):
            var d = ConditionDraft(); d.kind = .accountIs; d.accountId = accountId; return [d]
        case .isExpense:
            var d = ConditionDraft(); d.kind = .isExpense; return [d]
        case .isIncome:
            var d = ConditionDraft(); d.kind = .isIncome; return [d]
        }
    }

    // MARK: - Load

    @MainActor
    func load() {
        categories = (try? getCategoriesUseCase.execute(.init(includeSystem: true, parentId: nil))) ?? []
        tags = (try? getTagsUseCase.execute()) ?? []
        accounts = (try? getAccountsUseCase.execute()) ?? []
        transferDestinations = BrokerageContribution.destinations(
            accounts: accounts,
            valueSnapshots: (try? getAccountValueHistoryUseCase.execute()) ?? [])
        if selectedDestinationId == nil {
            selectedDestinationId = transferDestinations.first?.id
        }
        previewTransactions = ((try? getTransactionsUseCase.execute(filter: TransactionFilter())) ?? [])
            .filter { $0.transferPairId == nil }
        if selectedCategoryId == nil {
            selectedCategoryId = categories.first?.id
        }
        if selectedTagId == nil {
            selectedTagId = tags.first?.id
        }
    }

    // MARK: - Drafts

    func addCondition() {
        conditions.append(ConditionDraft())
    }

    func removeCondition(_ draftId: UUID) {
        guard conditions.count > 1 else { return }
        conditions.removeAll { $0.id == draftId }
    }

    // MARK: - Assembly

    /// The stored condition the drafts describe, or `nil` while any draft is
    /// incomplete (empty text, unparseable amount, unpicked account).
    var builtCondition: RuleCondition? {
        var built: [RuleCondition] = []
        for draft in conditions {
            switch draft.kind {
            case .merchantContains:
                let text = draft.text.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { return nil }
                built.append(.merchantContains(text))
            case .noteContains:
                let text = draft.text.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { return nil }
                built.append(.noteContains(text))
            case .amountGreaterThan:
                guard let value = Decimal(string: draft.amount) else { return nil }
                built.append(.amountGreaterThan(value))
            case .amountLessThan:
                guard let value = Decimal(string: draft.amount) else { return nil }
                built.append(.amountLessThan(value))
            case .accountIs:
                guard let accountId = draft.accountId else { return nil }
                built.append(.accountIs(accountId))
            case .isExpense:
                built.append(.isExpense)
            case .isIncome:
                built.append(.isIncome)
            }
        }
        guard let first = built.first else { return nil }
        return built.count == 1 ? first : .allOf(built)
    }

    /// The actions the picker offers. "Transfer to account" only appears once
    /// there is an account to transfer into (a linked brokerage) — or when
    /// editing a rule that already uses it.
    var availableActionKinds: [ActionKind] {
        ActionKind.allCases.filter {
            $0 != .transferToAccount || !transferDestinations.isEmpty || actionKind == .transferToAccount
        }
    }

    var builtAction: RuleAction? {
        switch actionKind {
        case .setCategory:
            return selectedCategoryId.map(RuleAction.setCategory)
        case .addTag:
            return selectedTagId.map(RuleAction.addTag)
        case .setMerchantName:
            let trimmed = renameTo.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : .setMerchantName(trimmed)
        case .transferToAccount:
            return selectedDestinationId.map(RuleAction.transferToAccount)
        }
    }

    // MARK: - Live preview

    /// Existing transactions the drafted condition matches — the editor's
    /// "would affect" preview. Uses `RuleEngine.matches` so the preview and
    /// the engine can never disagree.
    var matchingTransactions: [Transaction] {
        guard let condition = builtCondition else { return [] }
        return previewTransactions.filter {
            // A transfer rule only ever takes money leaving an account.
            (actionKind != .transferToAccount || ($0.amount < 0 && !BrokerageContribution.isLeg($0)))
                && RuleEngine.matches(condition, transaction: $0)
        }
    }

    // MARK: - Save

    @MainActor
    func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Rule name is required."
            return
        }
        guard let condition = builtCondition else {
            errorMessage = "Complete the condition — every row needs a value."
            return
        }
        guard let action = builtAction else {
            errorMessage = "Complete the action."
            return
        }

        isSaving = true
        errorMessage = nil
        do {
            switch mode {
            case .create:
                _ = try createRuleUseCase.execute(.init(
                    name: trimmedName,
                    condition: condition,
                    action: action,
                    priority: nil
                ))
            case .edit(let ruleId):
                _ = try updateRuleUseCase.execute(.init(
                    id: ruleId,
                    name: trimmedName,
                    condition: condition,
                    action: action
                ))
            }

            if case .transferToAccount(let accountId) = action {
                // Make the rule take effect now: record the matching
                // outflows as transfers into the brokerage.
                let linked = try applyTransferRulesUseCase.execute().linked
                let destination = accounts.first { $0.id == accountId }?.name ?? "the account"
                applySummary = linked > 0
                    ? "Recorded \(linked) transfer\(linked == 1 ? "" : "s") into \(destination)."
                    : nil
            } else {
                // Make the rule take effect now: fill the uncategorized
                // backlog, and optionally re-derive auto-categorized rows.
                let outcome = try suggestCategoriesUseCase.execute(
                    scope: reapplyToAuto ? .reapplyToAutoCategorized : .backlog)
                let touched = outcome.categorized + outcome.recategorized
                applySummary = touched > 0
                    ? "Categorized \(touched) transaction\(touched == 1 ? "" : "s")."
                    : nil
            }

            didSave = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }
}

// MARK: - Preview support

extension RuleEditorViewModel {
    static var preview: RuleEditorViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        return RuleEditorViewModel(container: container)
    }
}
