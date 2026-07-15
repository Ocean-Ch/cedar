import Foundation

struct Transaction: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var accountId: UUID
    var amount: Decimal
    var date: Date
    var merchant: String
    var note: String?
    var categoryId: UUID?
    var receiptImagePath: String?
    var isRecurring: Bool
    var recurrenceRule: String?
    var transferPairId: UUID?
    var isPending: Bool
    var plaidTransactionId: String?
    var importSource: String?
    var needsReview: Bool
    /// Plaid's `personal_finance_category.detailed` (e.g.
    /// `LOAN_PAYMENTS_CREDIT_CARD_PAYMENT`). `nil` for manual transactions.
    /// Drives transfer-pair detection in `PlaidSyncEngine`.
    var plaidCategory: String?
    /// Which layer set `categoryId` (see `CategorySource`). `nil` when
    /// uncategorized. Auto sources are re-derivable; `manual` never is.
    var categorySource: CategorySource?
    /// Who set `transferPairId` (see `TransferSource`). `nil` when unpaired.
    /// `auto` pairs may be unlinked by the sync's reconcile pass; `manual`
    /// pairs are only ever undone by an explicit unmark.
    var transferSource: TransferSource?
    /// What the user actually entered when the row was denominated in a
    /// currency other than the account's. `amount` is always the converted
    /// figure in the account's currency; this pair is display provenance
    /// only and never participates in balances or flows. Both nil for
    /// same-currency rows.
    var originalAmount: Decimal?
    var originalCurrency: String?

    init(
        id: UUID,
        createdAt: Date,
        accountId: UUID,
        amount: Decimal,
        date: Date,
        merchant: String,
        note: String? = nil,
        categoryId: UUID? = nil,
        receiptImagePath: String? = nil,
        isRecurring: Bool = false,
        recurrenceRule: String? = nil,
        transferPairId: UUID? = nil,
        isPending: Bool = false,
        plaidTransactionId: String? = nil,
        importSource: String? = nil,
        needsReview: Bool = false,
        plaidCategory: String? = nil,
        categorySource: CategorySource? = nil,
        transferSource: TransferSource? = nil,
        originalAmount: Decimal? = nil,
        originalCurrency: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.accountId = accountId
        self.amount = amount
        self.date = date
        self.merchant = merchant
        self.note = note
        self.categoryId = categoryId
        self.receiptImagePath = receiptImagePath
        self.isRecurring = isRecurring
        self.recurrenceRule = recurrenceRule
        self.transferPairId = transferPairId
        self.isPending = isPending
        self.plaidTransactionId = plaidTransactionId
        self.importSource = importSource
        self.needsReview = needsReview
        self.plaidCategory = plaidCategory
        self.categorySource = categorySource
        self.transferSource = transferSource
        self.originalAmount = originalAmount
        self.originalCurrency = originalCurrency
    }
}
