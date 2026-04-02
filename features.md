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
- Tag a transaction with a category
- View transaction history (filterable by account, category, date range)
- Mark a transaction as recurring

## Categories
- System-default categories (Groceries, Dining, Transport, etc.)
- Create custom categories
- Subcategories (e.g. Food → Groceries, Dining Out)
- Assign a color and icon to categories

## Budgets
- Set a spending limit per category per period (monthly, weekly, custom)
- Track spending against budget in real time
- Get alerted when approaching or exceeding a budget
- Rollover unused budget to next period (optional)

## Import / Export
- Import transactions from a CSV (standard bank export format)
- Export transactions to CSV or JSON

## Reports & Insights
- Spending by category over a time period
- Spending over time (weekly/monthly trend)
- Net worth snapshot (assets vs liabilities across accounts)
- Budget vs actual comparison

## Automation / Rules
- Define rules that auto-categorize transactions (e.g. "Spotify" → Subscriptions)

## AI / Agent Layer
> Targets Phase 4–5, but influences data model and architecture decisions early.

- Natural language transaction entry (e.g. "add $40 at Loblaws under Groceries")
- Receipt scanning and auto-fill
- Anomaly detection and budget forecasting
- External agent access via a typed service interface
