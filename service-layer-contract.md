# Budget App — Service Layer Contract

> **Note:** This is a living document. All interfaces, method signatures, and types are preliminary and subject to change. AI agents and collaborators should treat this as the current agreed-upon contract between the UI layer and the data layer — not a finalized API.

---

## Architecture Overview

The service layer follows the **use case + repository** pattern:

- **Repositories** — thin protocols for data access only. No business logic. One per domain.
- **Use Cases** — one file, one operation. Depends only on repository protocols. All business logic lives here.
- **Stateless Helpers** — pure functions/enums with no dependencies (e.g. `RuleEngine`, `CurrencyConverter`). Shared freely across use cases.

```
UI / AI Agent
     ↓
Use Case  (depends on repository protocols)
     ↓
Repository Protocol
     ↓
GRDB / SQLite
```

Nothing skips a layer. UI never touches repositories. Use cases never touch other use cases.

---

## Conventions

### Naming
- Repositories: `{Domain}RepositoryProtocol` → `AccountRepositoryProtocol`
- Use cases: `{Verb}{Noun}UseCase` → `CreateTransactionUseCase`
- Inputs: `{UseCase}.Input` struct defined inside the use case
- Outputs: domain model directly, or a dedicated `{UseCase}.Output` struct for aggregations

### Error Handling
- All repository methods and use case `execute()` calls throw `AppError`
- `AppError` is a shared enum covering: `notFound`, `validationFailed(String)`, `databaseError(Error)`, `unknown`
- Use cases validate input before hitting the repository and throw `validationFailed` early

### Async Strategy
- Phase 0–1: synchronous (`throws`, no `async`) — GRDB supports sync reads/writes on a background queue
- Phase 3+: migrate to `async throws` when cloud sync and AI valuation calls require it
- Design note: repositories and use cases should be easy to make `async` later — avoid fire-and-forget patterns

### Testing
- Each use case is tested by injecting mock repositories conforming to the protocol
- Repositories are tested against a real in-memory GRDB instance (not mocked)
- Stateless helpers are tested with pure unit tests — no mocks needed

---

## Repository Protocols

### AccountRepositoryProtocol
```swift
protocol AccountRepositoryProtocol {
    func fetchAll() throws -> [Account]
    func fetch(id: UUID) throws -> Account?
    func save(_ account: Account) throws          // insert or update
    func delete(id: UUID) throws
    func updateBalance(id: UUID, newBalance: Decimal) throws
}
```

### TransactionRepositoryProtocol
```swift
protocol TransactionRepositoryProtocol {
    func fetchAll(filter: TransactionFilter) throws -> [Transaction]
    func fetch(id: UUID) throws -> Transaction?
    func save(_ transaction: Transaction) throws
    func saveAll(_ transactions: [Transaction]) throws   // batch insert for CSV import
    func delete(id: UUID) throws
    func sumSpending(categoryId: UUID, interval: DateInterval) throws -> Decimal
    func fetchTransfer(pairId: UUID) throws -> [Transaction]
}

// TransactionFilter — passed to fetchAll to scope results
// Defined in Domain/Supporting/TransactionFilter.swift
struct TransactionFilter {
    var accountId: UUID?
    var categoryId: UUID?
    var tagId: UUID?
    var interval: DateInterval?
    var isPending: Bool?
    var isRecurring: Bool?
}
```

### CategoryRepositoryProtocol
```swift
protocol CategoryRepositoryProtocol {
    func fetchAll() throws -> [Category]
    func fetch(id: UUID) throws -> Category?
    func fetchChildren(of parentId: UUID) throws -> [Category]
    func save(_ category: Category) throws
    func delete(id: UUID) throws                 // fails if category is system or has transactions
}
```

### TagRepositoryProtocol
```swift
protocol TagRepositoryProtocol {
    func fetchAll() throws -> [Tag]
    func fetch(id: UUID) throws -> Tag?
    func save(_ tag: Tag) throws
    func delete(id: UUID) throws
    func fetchTags(for transactionId: UUID) throws -> [Tag]
    func setTags(_ tagIds: [UUID], for transactionId: UUID) throws  // replaces existing
}
```

### BudgetRepositoryProtocol
```swift
protocol BudgetRepositoryProtocol {
    func fetchAll() throws -> [Budget]
    func fetch(id: UUID) throws -> Budget?
    func fetch(categoryId: UUID) throws -> Budget?
    func save(_ budget: Budget) throws
    func delete(id: UUID) throws
}
```

### RuleRepositoryProtocol
```swift
protocol RuleRepositoryProtocol {
    func fetchAll() throws -> [Rule]
    func fetchActive() throws -> [Rule]
    func fetch(id: UUID) throws -> Rule?
    func save(_ rule: Rule) throws
    func delete(id: UUID) throws
    func updatePriorities(_ orderedIds: [UUID]) throws   // reorder rules
}
```

### AssetRepositoryProtocol
```swift
protocol AssetRepositoryProtocol {
    func fetchAll() throws -> [Asset]
    func fetch(id: UUID) throws -> Asset?
    func save(_ asset: Asset) throws
    func delete(id: UUID) throws
    func updateValuation(id: UUID, value: Decimal, source: ValuationSource) throws
}
```

### LiabilityRepositoryProtocol
```swift
protocol LiabilityRepositoryProtocol {
    func fetchAll() throws -> [Liability]
    func fetch(id: UUID) throws -> Liability?
    func save(_ liability: Liability) throws
    func delete(id: UUID) throws
    func updateBalance(id: UUID, newBalance: Decimal) throws
}
```

---

## Use Cases

### Account

**CreateAccountUseCase**
```swift
Input:  { name: String, type: AccountType, currency: String, openingBalance: Decimal }
Output: Account
```

**UpdateAccountUseCase**
```swift
Input:  { id: UUID, name: String?, type: AccountType?, currency: String? }
Output: Account
```

**DeleteAccountUseCase**
```swift
Input:  { id: UUID }
Output: Void
// Note: fails if account has transactions
```

**GetAccountsUseCase**
```swift
Input:  none
Output: [Account]
```

**GetAccountBalanceUseCase**
```swift
Input:  { id: UUID }
Output: Decimal
// Derived: sums all non-transfer transactions for the account
// Dependencies: AccountRepositoryProtocol, TransactionRepositoryProtocol
```

---

### Transaction

**CreateTransactionUseCase**
```swift
Input:  { accountId: UUID, amount: Decimal, date: Date, merchant: String,
          note: String?, categoryId: UUID?, tagIds: [UUID], receiptImagePath: String?,
          isRecurring: Bool, recurrenceRule: String? }
Output: Transaction
// Side effects: evaluates active rules, applies auto-categorization if no categoryId provided
```

**UpdateTransactionUseCase**
```swift
Input:  { id: UUID, amount: Decimal?, date: Date?, merchant: String?,
          note: String?, categoryId: UUID?, tagIds: [UUID]?,
          receiptImagePath: String?, isRecurring: Bool?, recurrenceRule: String? }
Output: Transaction
```

**DeleteTransactionUseCase**
```swift
Input:  { id: UUID }
Output: Void
// Note: if part of a transfer pair, deletes both legs
```

**GetTransactionsUseCase**
```swift
Input:  TransactionFilter
Output: [Transaction]
```

**GetTransactionUseCase**
```swift
Input:  { id: UUID }
Output: Transaction
```

**CreateTransferUseCase**
```swift
Input:  { fromAccountId: UUID, toAccountId: UUID, amount: Decimal, date: Date, note: String? }
Output: (debit: Transaction, credit: Transaction)
// Creates two linked transactions excluded from spending reports
```

**ImportTransactionsUseCase**
```swift
Input:  { csvData: Data, accountId: UUID }
Output: ImportResult
// ImportResult: { imported: Int, skipped: Int, errors: [ImportError] }
// Applies rules to each imported transaction
```

**ExportTransactionsUseCase**
```swift
Input:  { filter: TransactionFilter, format: ExportFormat }  // ExportFormat: csv | json
Output: Data
```

---

### Category

**CreateCategoryUseCase**
```swift
Input:  { name: String, color: String, icon: String, parentCategoryId: UUID? }
Output: Category
```

**UpdateCategoryUseCase**
```swift
Input:  { id: UUID, name: String?, color: String?, icon: String? }
Output: Category
// Note: cannot update isSystem categories' names
```

**DeleteCategoryUseCase**
```swift
Input:  { id: UUID, reassignTo: UUID? }
Output: Void
// Reassigns transactions to reassignTo category (or Uncategorized) before deleting
// Fails if category isSystem
```

**GetCategoriesUseCase**
```swift
Input:  { includeSystem: Bool, parentId: UUID? }
Output: [Category]
```

---

### Tag

**CreateTagUseCase**
```swift
Input:  { name: String }
Output: Tag
```

**UpdateTagUseCase**
```swift
Input:  { id: UUID, name: String }
Output: Tag
```

**DeleteTagUseCase**
```swift
Input:  { id: UUID }
Output: Void
// Removes tag from all transactions before deleting
```

**GetTagsUseCase**
```swift
Input:  none
Output: [Tag]
```

---

### Budget

**CreateBudgetUseCase**
```swift
Input:  { categoryId: UUID, amount: Decimal, period: BudgetPeriod,
          startDate: Date, endDate: Date?, rollover: Bool, alertThreshold: Decimal }
Output: Budget
// Fails if a budget already exists for this category
```

**UpdateBudgetUseCase**
```swift
Input:  { id: UUID, amount: Decimal?, period: BudgetPeriod?,
          rollover: Bool?, alertThreshold: Decimal? }
Output: Budget
```

**DeleteBudgetUseCase**
```swift
Input:  { id: UUID }
Output: Void
```

**GetBudgetSummaryUseCase**
```swift
Input:  { categoryId: UUID, asOf: Date }
Output: BudgetSummary
// BudgetSummary: { budget: Budget, spent: Decimal, remaining: Decimal,
//                  percentUsed: Decimal, isOverBudget: Bool }
```

**GetAllBudgetSummariesUseCase**
```swift
Input:  { asOf: Date }
Output: [BudgetSummary]
```

---

### Rule

**RuleCondition and RuleAction types**

These are Swift types that serialize to/from the JSON stored on the `Rule` domain model. Defined in `Domain/Supporting/`:

```swift
// RuleCondition — what triggers the rule
enum RuleCondition: Codable {
    case merchantContains(String)
    case amountGreaterThan(Decimal)
    case amountLessThan(Decimal)
    // extensible: add new cases as needed without schema migration
}

// RuleAction — what the rule does when triggered
enum RuleAction: Codable {
    case setCategory(UUID)
    case addTag(UUID)
    case setMerchantName(String)
    // extensible: add new cases as needed without schema migration
}
```

**CreateRuleUseCase**
```swift
Input:  { name: String, condition: RuleCondition, action: RuleAction, priority: Int? }
Output: Rule
```

**UpdateRuleUseCase**
```swift
Input:  { id: UUID, name: String?, condition: RuleCondition?,
          action: RuleAction?, isActive: Bool? }
Output: Rule
```

**DeleteRuleUseCase**
```swift
Input:  { id: UUID }
Output: Void
```

**GetRulesUseCase**
```swift
Input:  { activeOnly: Bool }
Output: [Rule]
```

**ReorderRulesUseCase**
```swift
Input:  { orderedIds: [UUID] }
Output: Void
```

> **Note:** Rule *evaluation* is not a use case — it is handled by the stateless `RuleEngine` helper, called internally by `CreateTransactionUseCase` and `ImportTransactionsUseCase`.

---

### Asset

**CreateAssetUseCase**
```swift
Input:  { name: String, type: AssetType, purchasePrice: Decimal?, purchaseDate: Date?,
          currentValue: Decimal, metadata: [String: String], notes: String? }
Output: Asset
```

**UpdateAssetUseCase**
```swift
Input:  { id: UUID, name: String?, type: AssetType?, purchasePrice: Decimal?,
          purchaseDate: Date?, notes: String?, metadata: [String: String]? }
Output: Asset
```

**DeleteAssetUseCase**
```swift
Input:  { id: UUID }
Output: Void
```

**GetAssetsUseCase**
```swift
Input:  none
Output: [Asset]
```

**UpdateAssetValuationUseCase**
```swift
Input:  { id: UUID, currentValue: Decimal, source: ValuationSource }
Output: Asset
// ValuationSource: manual | ai_estimated
// Called by both manual user overrides and the Phase 5 AI valuation pipeline
```

---

### Liability

**CreateLiabilityUseCase**
```swift
Input:  { name: String, type: LiabilityType, originalAmount: Decimal,
          currentBalance: Decimal, interestRate: Decimal?,
          linkedAssetId: UUID?, linkedAccountId: UUID?, notes: String? }
Output: Liability
```

**UpdateLiabilityUseCase**
```swift
Input:  { id: UUID, name: String?, type: LiabilityType?, originalAmount: Decimal?,
          currentBalance: Decimal?, interestRate: Decimal?,
          linkedAssetId: UUID?, linkedAccountId: UUID?, notes: String? }
Output: Liability
```

**DeleteLiabilityUseCase**
```swift
Input:  { id: UUID }
Output: Void
```

**GetLiabilitiesUseCase**
```swift
Input:  none
Output: [Liability]
```

---

### Reports & Net Worth

**GetNetWorthUseCase**
```swift
Input:  none
Output: NetWorthSummary
// NetWorthSummary: {
//   accountsTotal: Decimal,
//   assetsTotal: Decimal,
//   liabilitiesTotal: Decimal,
//   netWorth: Decimal,           // = accountsTotal + assetsTotal - liabilitiesTotal
//   breakdown: [NetWorthLineItem]
// }
```

**GetSpendingByCategoryUseCase**
```swift
Input:  { interval: DateInterval, includeSubcategories: Bool }
Output: [CategorySpending]
// CategorySpending: { category: Category, amount: Decimal, percentOfTotal: Decimal }
```

**GetSpendingOverTimeUseCase**
```swift
Input:  { interval: DateInterval, granularity: Granularity }  // Granularity: daily | weekly | monthly
Output: [SpendingDataPoint]
// SpendingDataPoint: { date: Date, amount: Decimal }
```

**GetBudgetVsActualUseCase**
```swift
Input:  { asOf: Date }
Output: [BudgetVsActual]
// BudgetVsActual: { category: Category, budgeted: Decimal, actual: Decimal, delta: Decimal }
```

---

## Stateless Helpers

These are pure functions with no stored state or dependencies — freely usable anywhere.

| Helper | Responsibility |
|---|---|
| `RuleEngine` | Evaluates a `[Rule]` against a `Transaction`, returns a modified `Transaction` |
| `CSVParser` | Parses raw CSV data into `[CreateTransactionInput]` |
| `CurrencyConverter` | Converts amounts between currencies given a rate (rate source TBD) |
| `RecurrenceCalculator` | Given a recurrence rule + start date, generates next occurrence dates |
