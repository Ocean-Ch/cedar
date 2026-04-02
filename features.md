# Budget App — Feature List

> **Note:** This document is a living reference, not a contract. Everything here is preliminary and subject to change as the project evolves. Features may be added, removed, reprioritized, or redesigned at any point. AI agents and collaborators should treat this as a starting point for understanding intent, not a final spec.

---

## Account Management
- Add, edit, delete accounts
- Multiple account types (chequing, savings, credit card, investment, cash)
- View current balance per account
- Multi-currency support

## Transactions
- Manually log a transaction
- Edit or delete a transaction
- Attach a note to a transaction
- Attach a receipt image to a transaction
- Assign a single primary category to a transaction (used for budgeting and reporting)
- Assign one or more tags to a transaction (used for flexible filtering, e.g. "Subscription", "Business", "Reimbursable")
- View transaction history (filterable by account, category, tag, date range)
- Mark a transaction as recurring

## Categories
- Single primary category per transaction — keeps budgets and pie charts cleanly partitioned
- System-default categories (Groceries, Dining, Transport, Entertainment, etc.)
- Create custom categories
- Subcategories (e.g. Food → Groceries, Dining Out)
- Assign a color and icon to categories

## Tags
- Freeform labels applied to transactions independently of category (e.g. "Subscription", "Joint", "Reimbursable", "Business")
- A transaction can have multiple tags
- Tags are user-created; no system defaults required
- Filter and search transactions by tag across all categories

## Budgets
- Set a spending limit per category per period (monthly, weekly, custom)
- Track spending against budget in real time
- Get alerted when approaching or exceeding a budget
- Rollover unused budget to next period (optional)

## Import / Export
- Import transactions from a CSV (standard bank export format)
- Export transactions to CSV or JSON

## Assets & Liabilities
- Log non-financial assets (e.g. car, property, valuables)
- Asset types include: vehicle (make/model/year), real estate (address/type), and other
- Record purchase price and date
- Store a current estimated value (used in net worth calculation)
- Valuation source tracked: manual override or AI-generated estimate
- Log liabilities (e.g. mortgage, car loan, student debt, line of credit)
- Net worth = sum(account balances) + sum(asset values) − sum(liabilities)

## Reports & Insights
- Spending by category over a time period
- Spending over time (weekly/monthly trend)
- Full net worth snapshot: accounts + assets − liabilities
- Budget vs actual comparison

## Automation / Rules
- Define rules that auto-categorize transactions (e.g. "merchant contains Spotify → category: Entertainment, tag: Subscription")

## AI / Agent Layer
> Targets Phase 4–5, but influences data model and architecture decisions early.

- Natural language transaction entry (e.g. "add $40 at Loblaws under Groceries")
- Receipt scanning and auto-fill
- Anomaly detection and budget forecasting
- AI-powered asset valuation (e.g. provide car make/model/year → AI estimates current market value, stored and refreshable)
- Manual override of any AI-generated valuation
- External agent access via a typed service interface
