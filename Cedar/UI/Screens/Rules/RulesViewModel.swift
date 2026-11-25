import SwiftUI

// MARK: - RulesViewModel
// Management surface for categorization rules: ordered list (priority),
// activate/deactivate, delete, and broken-rule detection (a rule whose action
// targets a category or tag that no longer exists — DeleteCategoryUseCase
// deactivates these rather than deleting them, so the user decides here).

@Observable
final class RulesViewModel {

    // MARK: - State

    var rules: [Rule] = []
    var errorMessage: String? = nil
    /// Feedback from the most recent editor save's backfill run
    /// ("Categorized 12 transactions."). Cleared on the next edit.
    var lastApplyMessage: String? = nil

    private var categoriesById: [UUID: Category] = [:]
    private var tagsById: [UUID: Tag] = [:]
    private var accountsById: [UUID: Account] = [:]

    /// The editor VM currently presented, retained so its post-save
    /// `applySummary` survives sheet dismissal (SwiftUI nils the sheet item
    /// before `onDismiss` runs).
    private var activeEditor: RuleEditorViewModel?

    // MARK: - Use cases

    private let container: DependencyContainer
    private let getRulesUseCase: GetRulesUseCase
    private let updateRuleUseCase: UpdateRuleUseCase
    private let deleteRuleUseCase: DeleteRuleUseCase
    private let reorderRulesUseCase: ReorderRulesUseCase
    private let getCategoriesUseCase: GetCategoriesUseCase
    private let getTagsUseCase: GetTagsUseCase
    private let getAccountsUseCase: GetAccountsUseCase

    // MARK: - Init

    init(container: DependencyContainer) {
        self.container = container
        self.getRulesUseCase = container.getRules
        self.updateRuleUseCase = container.updateRule
        self.deleteRuleUseCase = container.deleteRule
        self.reorderRulesUseCase = container.reorderRules
        self.getCategoriesUseCase = container.getCategories
        self.getTagsUseCase = container.getTags
        self.getAccountsUseCase = container.getAccounts
    }

    // MARK: - Load

    @MainActor
    func load() {
        do {
            rules = try getRulesUseCase.execute(.init(activeOnly: false))
                .sorted { $0.priority < $1.priority }
            let categories = try getCategoriesUseCase.execute(.init(includeSystem: true, parentId: nil))
            categoriesById = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
            let tags = (try? getTagsUseCase.execute()) ?? []
            tagsById = Dictionary(uniqueKeysWithValues: tags.map { ($0.id, $0) })
            let accounts = (try? getAccountsUseCase.execute()) ?? []
            accountsById = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Row actions

    @MainActor
    func setActive(_ ruleId: UUID, _ isActive: Bool) {
        do {
            _ = try updateRuleUseCase.execute(.init(id: ruleId, isActive: isActive))
            if let index = rules.firstIndex(where: { $0.id == ruleId }) {
                rules[index].isActive = isActive
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    func deleteRule(_ ruleId: UUID) {
        do {
            try deleteRuleUseCase.execute(.init(id: ruleId))
            rules.removeAll { $0.id == ruleId }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        rules.move(fromOffsets: source, toOffset: destination)
        do {
            try reorderRulesUseCase.execute(.init(orderedIds: rules.map(\.id)))
        } catch {
            errorMessage = error.localizedDescription
            load()  // restore persisted order
        }
    }

    // MARK: - Editor lifecycle

    @MainActor
    func makeCreateEditor() -> RuleEditorViewModel {
        lastApplyMessage = nil
        let editor = RuleEditorViewModel(container: container)
        activeEditor = editor
        return editor
    }

    @MainActor
    func makeEditEditor(for rule: Rule) -> RuleEditorViewModel {
        lastApplyMessage = nil
        let editor = RuleEditorViewModel(container: container, editing: rule)
        activeEditor = editor
        return editor
    }

    /// Called from the editor sheet's `onDismiss`: refresh the list and pull
    /// the backfill summary (if the editor saved) into the footer message.
    @MainActor
    func editorDidClose() {
        if let editor = activeEditor, editor.didSave {
            lastApplyMessage = editor.applySummary
        }
        activeEditor = nil
        load()
    }

    // MARK: - Row display

    /// Broken = the action targets something that no longer exists. Shown as
    /// a badge; the rule is typically already inactive (DeleteCategoryUseCase).
    func isBroken(_ rule: Rule) -> Bool {
        switch rule.action {
        case .setCategory(let id): return categoriesById[id] == nil
        case .addTag(let id):      return tagsById[id] == nil
        case .setMerchantName:     return false
        case .transferToAccount(let id): return accountsById[id] == nil
        }
    }

    /// One-line "condition → action" summary for the list row.
    func summary(for rule: Rule) -> String {
        "\(describe(rule.condition)) → \(describe(rule.action))"
    }

    private func describe(_ condition: RuleCondition) -> String {
        switch condition {
        case .merchantContains(let s):  return "merchant contains “\(s)”"
        case .noteContains(let s):      return "note contains “\(s)”"
        case .amountGreaterThan(let d): return "amount > \(d)"
        case .amountLessThan(let d):    return "amount < \(d)"
        case .accountIs(let id):        return "account is \(accountsById[id]?.name ?? "?")"
        case .isExpense:                return "is an expense"
        case .isIncome:                 return "is income"
        case .allOf(let conditions):
            return conditions.map(describe).joined(separator: " and ")
        }
    }

    private func describe(_ action: RuleAction) -> String {
        switch action {
        case .setCategory(let id):
            return categoriesById[id]?.name ?? "deleted category"
        case .addTag(let id):
            return "tag “\(tagsById[id]?.name ?? "deleted tag")”"
        case .setMerchantName(let name):
            return "rename to “\(name)”"
        case .transferToAccount(let id):
            return "transfer to \(accountsById[id]?.name ?? "deleted account")"
        }
    }
}

// MARK: - Preview support

extension RulesViewModel {
    static var preview: RulesViewModel {
        let db = try! AppDatabase.makeInMemory()
        let container = DependencyContainer(db: db)
        return RulesViewModel(container: container)
    }
}
