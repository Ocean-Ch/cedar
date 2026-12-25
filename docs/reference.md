# Cedar — Reference

> This is the conceptual map: the entities Cedar models and the shape of the service layer. Field-level detail (types, optional flags, exact method signatures) lives in source — read `Cedar/Domain/`, `Cedar/Repositories/Protocols/`, and `Cedar/UseCases/` for the live values. What lives here is the *concept*, which is stable.

---

## Domain entities

### Account
A financial account the user owns. Every transaction belongs to one. Types span everyday banking and brokerage: chequing, savings, credit, investment, cash. Each account carries an opening balance recorded at creation; the **live balance is always derived** (`openingBalance + Σ posted transactions`) — never edited directly. Pending transactions stay visible in lists but are excluded from balances and net worth (see `Sequence.posted`), so the total tracks the bank's posted balance and doesn't drift when a pending charge later posts. Each account holds a single currency.

The exception is a **market-valued account** — a brokerage linked through Plaid Investments. Its value moves with prices, which no transaction records, so each sync stores the brokerage's reported value as one `AccountValueSnapshot` per day, and the latest snapshot *is* the live balance (`AccountBalanceCalculator`). The same snapshots draw that account's line in net-worth history. Its current positions live in `InvestmentHolding`, replaced on every sync. More generally, any linked account that no product on its Item keeps current takes its daily snapshot from the balance Plaid reports (`recordReportedValues`): a brokerage link's cash account or card (no ledger), and a brokerage shared through a bank's Transactions link, like Chase Self-Directed (no holdings).

Money moved *into* a market-valued account (Chase → Fidelity) arrives with no ledger leg on the brokerage side — the investments Item carries no transactions — so Cedar records one: a **contribution leg** (`importSource = "contribution"`), paired with the bank outflow as a manual transfer. Both drop out of spending and income; the leg never moves the brokerage's balance. It has no life of its own: unmarking, deleting, or the bank removing the outflow deletes it, and it follows the outflow's amount and date. Made by hand (`MarkTransferToAccountUseCase`) or by a rule's `transferToAccount` action, applied on rule save and after every sync (`BrokerageContribution`).

### Transaction
A single money event — in, out, or a transfer between accounts. Signed `amount` (negative = expense, positive = income), always denominated in the owning account's currency. An entry made in another currency is converted at the cached rate on save, with the entered figure preserved as `originalAmount`/`originalCurrency` (display provenance only — never summed). Has exactly **one category** and zero or more **tags**. Optional note and receipt path. Transfers are represented as two linked transactions joined by a shared `transferPairId`; transfers are excluded from spending reports. Pending vs. posted is tracked for bank imports.

Category totals are **net** (`CategoryNet`): a refund or a payback filed under the category it offsets takes money back off that category, so a $423.90 dinner with $352.66 sent back is $71.24 of Dining Out. The spending report, category cards, dashboard and budgets all use this rule, and so does the drill-in list that opens from them. A category whose refunds outweigh its spending reads zero and drops out of the distribution. Uncategorized rows count toward no category.

### Category
A label that classifies *what* a transaction was. Carries a color and SF Symbol icon for UI; carries a `kind` (`expense` | `income`) so reporting and totals can partition cleanly without inference. System categories are seeded on first launch and cannot be renamed (their identity is fixed) but can be deleted; a "Restore Defaults" affordance re-adds removed ones. Categories support a self-reference for subcategories.

### Tag
A freeform, user-created label applied to transactions. Many-to-many with Transaction. Tags do not affect budgets or category totals — they exist purely for cross-cutting filters (Subscription, Joint, Business, Reimbursable, etc.).

### Budget
A spending limit scoped to a category for a period (weekly, monthly, or custom date range). Carries an alert threshold (where its bar turns amber) and a rollover flag that is stored but has no effect yet. One budget per category per period is the current model.

### Rule
A condition/action pair that auto-categorizes or auto-tags a transaction at creation or import time. Condition and action are stored as structured JSON (`RuleCondition`, `RuleAction` enums on the Swift side) so the vocabulary can grow without schema migrations. Priority resolves conflicts when multiple rules match. One action, `transferToAccount`, isn't applied by `RuleEngine` (it adds a second row) — see contribution legs above.

### Asset
A non-financial asset the user owns (vehicle, real estate, other). Carries an optional purchase price and date, a current value, a `valuationSource` (manual vs. AI-estimated), and a `valuedAt` timestamp. Type-specific metadata (make/model/year, address/type) lives in a flexible JSON bag so different asset shapes don't pollute the main schema.

### Liability
A debt the user owes (mortgage, auto loan, student loan, credit line, other). Carries `originalAmount`, `currentBalance`, optional interest rate, and optional links to an Asset (e.g., mortgage → property) and/or an Account (e.g., the chequing account that pays it).

### Relationships at a glance

```
Account      ──< Transaction      (many transactions per account)
Category     ──< Transaction      (one category per transaction, optional)
Transaction  >──< Tag             (many-to-many via TransactionTag)
Category     ──< Budget           (one budget per category per period)
Category     ──< Category         (self-reference for subcategories)
Transaction  ── Transaction       (self-reference via transferPairId)
Asset        ──< Liability        (optional: liability linked to an asset)
Account      ──< Liability        (optional: liability linked to a payment account)
```

### Net worth

```
Net Worth = Σ(account live balances) + Σ(asset current values) − Σ(liability current balances)
```

Computed by `GetNetWorthUseCase`. Today, accounts and assets in different currencies are summed at face value — multi-currency conversion is a Phase 1D concern.

---

## Service layer shape

The service layer is the contract between the UI (and, eventually, agents) and the data. It is two things:

### Repositories — thin protocols for data access

One protocol per domain (`AccountRepositoryProtocol`, `TransactionRepositoryProtocol`, etc.). They expose CRUD plus a small number of domain-meaningful queries (`sumSpending(categoryId:interval:)`, `fetchActive()` for rules, `updateBalance(id:newBalance:)`). They contain no business logic. `save()` is upsert; `fetch(id:)` returns Optional and never throws `notFound`; `fetchAll()` returns `[]` on empty. The live list lives in `Cedar/Repositories/Protocols/`.

### Use cases — one operation per file

Every meaningful operation is its own `struct` with an `execute(Input) throws -> Output` method. Naming: `{Verb}{Noun}UseCase`. Inputs and outputs are nested types on the use case. The live list lives in `Cedar/UseCases/`.

The use case grid spans:

- **Account** — Create, Update, Delete, GetAccounts, GetAccountBalance
- **Transaction** — Create, Update, Delete, Get, GetMany (filtered), CreateTransfer, Import (CSV), Export
- **Category** — Create, Update, Delete (with reassign), GetCategories, RestoreSystemCategories
- **Tag** — Create, Update, Delete, GetTags
- **Budget** — Create, Update, Delete, GetBudgetSummary, GetAllBudgetSummaries
- **Rule** — Create, Update, Delete, GetRules, ReorderRules
- **Asset** — Create, Update, Delete, GetAssets, UpdateAssetValuation
- **Liability** — Create, Update, Delete, GetLiabilities
- **Reports** — GetNetWorth, GetSpendingByCategory, GetSpendingOverTime, GetBudgetVsActual

### Helpers (stateless)

| Helper | Responsibility |
|---|---|
| `RuleEngine` | Evaluates a `[Rule]` against a `Transaction` and returns the modified transaction |
| `CategorizationPipeline` | Layered auto-categorization for incoming transactions (L1 user rules → L2 Plaid map); stamps `categorySource` and the review flag. See `docs/specs/categorization.md` |
| `PlaidCategoryMapper` | Deterministic map from Plaid `personal_finance_category` onto the built-in system categories (L2) |
| `CSVParser` | Parses raw CSV data into transaction inputs |
| `CurrencyConverter` | Converts amounts between currencies given a rate (rate source TBD) |
| `RecurrenceCalculator` | Given a recurrence rule + start date, generates next occurrence dates |

---

## Reading this map alongside the code

- For the exact field shape of a domain entity, open `Cedar/Domain/{Entity}.swift`.
- For the exact methods on a repository, open `Cedar/Repositories/Protocols/{Entity}RepositoryProtocol.swift`.
- For the exact `Input` / `Output` of a use case, open the use case file directly.
- For supporting enums (`AccountType`, `CategoryKind`, `BudgetPeriod`, `AssetType`, `LiabilityType`, `ValuationSource`, `Granularity`, `ExportFormat`, `TransactionFilter`, `RuleCondition`, `RuleAction`, `AppError`), open `Cedar/Domain/Supporting/`.

If something in this doc disagrees with the source, the source wins and the doc is stale — fix the doc.
