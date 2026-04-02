# Budget App — Project Structure

> **Note:** Preliminary. Structure may evolve as the project grows. AI agents should use this as a map for where to find and place files.

---

## Overview

The folder structure directly reflects the architecture: domain models at the bottom, repositories above them, use cases above that, UI at the top. Nothing reaches down more than one layer.

```
BudgetApp/
│
├── App/
├── Domain/
├── Repositories/
│   ├── Protocols/
│   └── GRDB/
├── Database/
│   └── Migrations/
├── UseCases/
│   ├── Account/
│   ├── Transaction/
│   ├── Category/
│   ├── Tag/
│   ├── Budget/
│   ├── Rule/
│   ├── Asset/
│   ├── Liability/
│   └── Reports/
├── Helpers/
├── UI/
│   └── Shared/
└── Tests/
    ├── UseCaseTests/
    ├── RepositoryTests/
    └── HelperTests/
```

---

## Full Structure

```
BudgetApp/
│
├── App/
│   ├── BudgetAppApp.swift              ← @main entry point
│   └── DependencyContainer.swift       ← wires repositories into use cases (see note below)
│
├── Domain/                             ← pure Swift structs, no UI, no DB imports
│   ├── Account.swift
│   ├── Transaction.swift
│   ├── Category.swift
│   ├── Tag.swift
│   ├── Budget.swift
│   ├── Rule.swift
│   ├── Asset.swift
│   ├── Liability.swift
│   └── Supporting/                     ← enums and value types used across domains
│       ├── AccountType.swift
│       ├── BudgetPeriod.swift
│       ├── AssetType.swift
│       ├── LiabilityType.swift
│       ├── ValuationSource.swift
│       ├── TransactionFilter.swift
│       ├── ExportFormat.swift
│       ├── Granularity.swift
│       ├── RuleCondition.swift
│       ├── RuleAction.swift
│       └── AppError.swift
│
├── Repositories/
│   ├── Protocols/                      ← the contracts (pure Swift, no GRDB)
│   │   ├── AccountRepositoryProtocol.swift
│   │   ├── TransactionRepositoryProtocol.swift
│   │   ├── CategoryRepositoryProtocol.swift
│   │   ├── TagRepositoryProtocol.swift
│   │   ├── BudgetRepositoryProtocol.swift
│   │   ├── RuleRepositoryProtocol.swift
│   │   ├── AssetRepositoryProtocol.swift
│   │   └── LiabilityRepositoryProtocol.swift
│   │
│   └── GRDB/                           ← concrete implementations (GRDB-aware)
│       ├── GRDBAccountRepository.swift
│       ├── GRDBTransactionRepository.swift
│       ├── GRDBCategoryRepository.swift
│       ├── GRDBTagRepository.swift
│       ├── GRDBBudgetRepository.swift
│       ├── GRDBRuleRepository.swift
│       ├── GRDBAssetRepository.swift
│       └── GRDBLiabilityRepository.swift
│
├── Database/                           ← GRDB setup, schema, migrations
│   ├── AppDatabase.swift               ← database connection and queue configuration
│   └── Migrations/
│       ├── Migration_001_InitialSchema.swift
│       └── Migration_002_AddTags.swift  ← one file per migration, numbered sequentially
│
├── UseCases/                           ← one file per operation
│   ├── Account/
│   │   ├── CreateAccountUseCase.swift
│   │   ├── UpdateAccountUseCase.swift
│   │   ├── DeleteAccountUseCase.swift
│   │   ├── GetAccountsUseCase.swift
│   │   └── GetAccountBalanceUseCase.swift
│   │
│   ├── Transaction/
│   │   ├── CreateTransactionUseCase.swift
│   │   ├── UpdateTransactionUseCase.swift
│   │   ├── DeleteTransactionUseCase.swift
│   │   ├── GetTransactionUseCase.swift
│   │   ├── GetTransactionsUseCase.swift
│   │   ├── CreateTransferUseCase.swift
│   │   ├── ImportTransactionsUseCase.swift
│   │   └── ExportTransactionsUseCase.swift
│   │
│   ├── Category/
│   │   ├── CreateCategoryUseCase.swift
│   │   ├── UpdateCategoryUseCase.swift
│   │   ├── DeleteCategoryUseCase.swift
│   │   └── GetCategoriesUseCase.swift
│   │
│   ├── Tag/
│   │   ├── CreateTagUseCase.swift
│   │   ├── UpdateTagUseCase.swift
│   │   ├── DeleteTagUseCase.swift
│   │   └── GetTagsUseCase.swift
│   │
│   ├── Budget/
│   │   ├── CreateBudgetUseCase.swift
│   │   ├── UpdateBudgetUseCase.swift
│   │   ├── DeleteBudgetUseCase.swift
│   │   ├── GetBudgetSummaryUseCase.swift
│   │   └── GetAllBudgetSummariesUseCase.swift
│   │
│   ├── Rule/
│   │   ├── CreateRuleUseCase.swift
│   │   ├── UpdateRuleUseCase.swift
│   │   ├── DeleteRuleUseCase.swift
│   │   ├── GetRulesUseCase.swift
│   │   └── ReorderRulesUseCase.swift
│   │
│   ├── Asset/
│   │   ├── CreateAssetUseCase.swift
│   │   ├── UpdateAssetUseCase.swift
│   │   ├── DeleteAssetUseCase.swift
│   │   ├── GetAssetsUseCase.swift
│   │   └── UpdateAssetValuationUseCase.swift
│   │
│   ├── Liability/
│   │   ├── CreateLiabilityUseCase.swift
│   │   ├── UpdateLiabilityUseCase.swift
│   │   ├── DeleteLiabilityUseCase.swift
│   │   └── GetLiabilitiesUseCase.swift
│   │
│   └── Reports/
│       ├── GetNetWorthUseCase.swift
│       ├── GetSpendingByCategoryUseCase.swift
│       ├── GetSpendingOverTimeUseCase.swift
│       └── GetBudgetVsActualUseCase.swift
│
├── Helpers/                            ← stateless, pure functions, no dependencies
│   ├── RuleEngine.swift
│   ├── CSVParser.swift
│   ├── CurrencyConverter.swift
│   └── RecurrenceCalculator.swift
│
├── UI/                                 ← SwiftUI views, grouped by feature (Phase 1B+)
│   ├── Dashboard/
│   ├── Accounts/
│   ├── Transactions/
│   ├── Categories/
│   ├── Budgets/
│   ├── Assets/
│   └── Shared/                         ← reusable components, view modifiers, styles
│
└── Tests/
    ├── Mocks/                          ← mock repository implementations, shared across all use case tests
    │   ├── MockAccountRepository.swift
    │   ├── MockTransactionRepository.swift
    │   ├── MockCategoryRepository.swift
    │   ├── MockTagRepository.swift
    │   ├── MockBudgetRepository.swift
    │   ├── MockRuleRepository.swift
    │   ├── MockAssetRepository.swift
    │   └── MockLiabilityRepository.swift
    ├── UseCaseTests/                   ← inject mock repositories, test business logic
    │   ├── Account/
    │   ├── Transaction/
    │   ├── Category/
    │   ├── Tag/
    │   ├── Budget/
    │   ├── Rule/
    │   ├── Asset/
    │   ├── Liability/
    │   └── Reports/
    ├── RepositoryTests/                ← test against real in-memory GRDB instance
    └── HelperTests/                    ← pure unit tests, no mocks needed
```

---

## Key Files Explained

### `App/DependencyContainer.swift`
The only place in the app where concrete types are instantiated and wired together. Everything else depends on protocols.

```swift
// Rough shape — implementation detail, not a contract
// Must be a class: holds a shared database connection and mutable lazy state
class DependencyContainer {
    let db: AppDatabase

    // Repositories (concrete)
    lazy var accountRepo: AccountRepositoryProtocol = GRDBAccountRepository(db: db)
    lazy var transactionRepo: TransactionRepositoryProtocol = GRDBTransactionRepository(db: db)
    // ... etc

    // Use cases (assembled from repos)
    lazy var createTransaction = CreateTransactionUseCase(
        transactions: transactionRepo,
        rules: ruleRepo,
        accounts: accountRepo
    )
    // ... etc
}
```

UI views receive only the use cases they need — never the container itself, never a repository directly.

### `Database/AppDatabase.swift`
Owns the GRDB `DatabaseQueue`, runs migrations in order, and is the single source of the database connection. Nothing else manages the database file.

### `Domain/Supporting/AppError.swift`
The shared error type thrown by all repositories and use cases:

```swift
enum AppError: Error {
    case notFound
    case validationFailed(String)
    case databaseError(Error)
    case unknown
}
```

---

## Rules for AI Agents

- **New feature?** Add a use case file in the relevant `UseCases/{Domain}/` folder. Do not add methods to existing use case files.
- **New domain model field?** Update `Domain/{Model}.swift` and the corresponding migration in `Database/Migrations/`.
- **New query needed?** Add it to the repository protocol first, then implement in `GRDB/`.
- **Shared logic between use cases?** It goes in `Helpers/` as a stateless function — not in a use case, not in a repository.
- **UI only?** Stays entirely within `UI/`. Never imports GRDB or touches repositories.
