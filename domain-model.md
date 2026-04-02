# Budget App — Domain Model

> **Note:** This is a living document. All fields, types, and relationships are preliminary and subject to change. AI agents and collaborators should treat this as the current best understanding of the data model, not a finalized schema.

---

## Entities

---

### Account
Represents a financial account owned by the user. All transactions belong to an account.

| Field | Type | Notes |
|---|---|---|
| id | UUID | Primary key |
| name | String | e.g. "TD Chequing" |
| type | Enum | `chequing`, `savings`, `credit`, `investment`, `cash` |
| currency | String | ISO 4217 code, e.g. "CAD", "USD" |
| balance | Decimal | Derived from transactions, or manually set as a starting balance |
| createdAt | Timestamp | |

**Notes:**
- Balance may be computed (sum of transactions) or seeded with a manual opening balance — to be decided during implementation
- Credit accounts treat spending as negative and payments as positive
- Multi-currency: each account holds its own currency; net worth calculations will require a home currency and conversion logic (deferred)

---

### Transaction
A single financial event — money in, money out, or a transfer between accounts.

| Field | Type | Notes |
|---|---|---|
| id | UUID | Primary key |
| accountId | UUID | Foreign key → Account |
| amount | Decimal | Negative = expense, positive = income |
| date | Date | |
| merchant | String | e.g. "Loblaws", "Netflix" |
| note | String? | Optional, user-written |
| categoryId | UUID? | Foreign key → Category (single, optional) |
| receiptImagePath | String? | Local file path; cloud storage later |
| isRecurring | Bool | Whether this is a recurring transaction |
| recurrenceRule | String? | Frequency descriptor if recurring (e.g. monthly, weekly) — format TBD |
| transferPairId | UUID? | Links two transactions that form a transfer between accounts |
| isPending | Bool | Pending vs. posted — relevant for bank imports |
| createdAt | Timestamp | |

**Notes:**
- A transaction has exactly **one** category (for budgeting/reporting integrity) and zero or more **tags** (for flexible filtering)
- Transfers between accounts are represented as two linked transactions (one debit, one credit) joined by `transferPairId`; they are excluded from spending reports
- `recurrenceRule` format to be defined during implementation (e.g. iCal RRULE, or a custom simple enum)

---

### Category
A label classifying what a transaction was spent on. Used for budgeting and partitioned reporting (pie charts, totals).

| Field | Type | Notes |
|---|---|---|
| id | UUID | Primary key |
| name | String | e.g. "Groceries", "Entertainment" |
| color | String | Hex color code for UI |
| icon | String | SF Symbol name |
| parentCategoryId | UUID? | Self-reference for subcategories |
| isSystem | Bool | `true` = built-in default, not deletable |
| createdAt | Timestamp | |

**Notes:**
- Each transaction has at most one category — this keeps budgets and pie charts cleanly partitioned
- Subcategories via `parentCategoryId`: e.g. "Food" → "Groceries", "Dining Out"
- Budget scoping against subcategories vs. parent categories to be decided during Phase 1 implementation
- A special "Uncategorized" system category acts as the default for transactions with no assigned category

---

### Tag
A freeform label applied to transactions for flexible filtering, independent of category.

| Field | Type | Notes |
|---|---|---|
| id | UUID | Primary key |
| name | String | e.g. "Subscription", "Business", "Reimbursable", "Joint" |
| createdAt | Timestamp | |

**Relationship:** Transaction ↔ Tag is many-to-many via a `TransactionTag` join table:

| Field | Type | Notes |
|---|---|---|
| transactionId | UUID | Foreign key → Transaction |
| tagId | UUID | Foreign key → Tag |

Primary key is the composite `(transactionId, tagId)`. No other fields needed.

**Notes:**
- Tags are user-created; no system defaults
- A transaction can have zero or more tags
- Tags do not affect budgets or spending totals — they are purely for filtering and organization
- Example: Netflix → `category: Entertainment`, `tags: [Subscription]`; Hellofresh → `category: Groceries`, `tags: [Subscription]`. Both appear when filtering by "Subscription" tag, but they contribute cleanly to separate category totals.

---

### Budget
A spending limit scoped to a category for a defined time period.

| Field | Type | Notes |
|---|---|---|
| id | UUID | Primary key |
| categoryId | UUID | Foreign key → Category |
| amount | Decimal | Spending limit |
| period | Enum | `weekly`, `monthly`, `custom` |
| startDate | Date | Start of the budget period |
| endDate | Date? | Required if period is `custom` |
| rollover | Bool | Whether unused budget carries into the next period |
| alertThreshold | Decimal | e.g. `0.8` = alert at 80% spent |
| createdAt | Timestamp | |

**Notes:**
- One budget per category per period is the initial model; multiple budgets per category may be revisited later
- Rollover logic (carrying forward unused or overspent amounts) to be defined during Phase 1C

---

### Rule
A condition/action pair for automating transaction categorization and tagging. Seed of the Phase 4 agent contract.

| Field | Type | Notes |
|---|---|---|
| id | UUID | Primary key |
| name | String | User-facing label, e.g. "Spotify → Entertainment" |
| condition | JSON | Flexible condition descriptor (see notes) |
| action | JSON | Flexible action descriptor (see notes) |
| priority | Int | Lower number = higher priority; determines winner on conflict |
| isActive | Bool | |
| createdAt | Timestamp | |

**Notes:**
- `condition` and `action` are stored as structured JSON to allow expressiveness to grow over time without schema changes
- Initial condition types: `merchant_contains`, `amount_greater_than`, `amount_less_than`
- Initial action types: `set_category`, `add_tag`, `set_merchant_name`
- `priority` resolves conflicts when multiple rules match the same transaction

---

### Asset
A non-financial asset owned by the user (e.g. a car, property, valuables). Included in net worth calculation.

| Field | Type | Notes |
|---|---|---|
| id | UUID | Primary key |
| name | String | e.g. "2019 Honda Civic", "King St Condo" |
| type | Enum | `vehicle`, `real_estate`, `other` |
| purchasePrice | Decimal? | Original cost |
| purchaseDate | Date? | |
| currentValue | Decimal | Used in net worth calculation |
| valuationSource | Enum | `manual`, `ai_estimated` |
| valuedAt | Timestamp | When `currentValue` was last set |
| metadata | JSON | Type-specific data: make/model/year for vehicles, address/type for real estate |
| notes | String? | Optional, user-written |
| createdAt | Timestamp | |

**Notes:**
- `currentValue` can be manually set or AI-generated; `valuationSource` tracks which
- AI valuation (Phase 5): user provides metadata (e.g. car make/model/year), AI estimates current market value, stores it with a timestamp; user can override at any time
- `metadata` uses flexible JSON so vehicle-specific and property-specific fields don't pollute the main schema

---

### Liability
A debt or financial obligation owed by the user. Subtracted from net worth.

| Field | Type | Notes |
|---|---|---|
| id | UUID | Primary key |
| name | String | e.g. "Car Loan", "Student Debt", "Mortgage" |
| type | Enum | `mortgage`, `auto_loan`, `student_loan`, `credit_line`, `other` |
| originalAmount | Decimal | Total amount borrowed |
| currentBalance | Decimal | Amount still owed |
| interestRate | Decimal? | Annual interest rate (%) |
| linkedAssetId | UUID? | Optional foreign key → Asset (e.g. mortgage linked to condo) |
| linkedAccountId | UUID? | Optional foreign key → Account (e.g. if payments come from a chequing account) |
| notes | String? | |
| createdAt | Timestamp | |

**Notes:**
- `currentBalance` is manually updated for now; automatic sync via bank import is a future consideration
- Linking a liability to an asset (e.g. mortgage → condo) enables richer net worth breakdowns (asset equity = asset value − linked liability balance)

---

## Relationships Summary

```
Account         ──< Transaction         (one account has many transactions)
Category        ──< Transaction         (one category on each transaction, optional)
Transaction     >──< Tag                (many-to-many via TransactionTag)
Category        ──< Budget              (one budget per category)
Category        ──< Category            (self-reference for subcategories)
Asset           ──< Liability           (optional: liability linked to an asset)
Account         ──< Liability           (optional: liability linked to a payment account)
Transaction     ── Transaction          (self-reference via transferPairId for transfers)
```

---

## Net Worth Formula

```
Net Worth = Σ(Account balances) + Σ(Asset currentValues) − Σ(Liability currentBalances)
```
