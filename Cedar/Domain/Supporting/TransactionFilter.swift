import Foundation

struct TransactionFilter {
    var accountId: UUID?
    var categoryId: UUID?
    var tagId: UUID?
    var interval: DateInterval?
    var isPending: Bool?
    var isRecurring: Bool?
    var needsReview: Bool?
    /// `true` → only transactions with no category (the manual-review backlog);
    /// `false` → only categorized transactions; `nil` → no constraint. Distinct
    /// from `categoryId`, which filters *to* a specific category.
    var isUncategorized: Bool?

    init(
        accountId: UUID? = nil,
        categoryId: UUID? = nil,
        tagId: UUID? = nil,
        interval: DateInterval? = nil,
        isPending: Bool? = nil,
        isRecurring: Bool? = nil,
        needsReview: Bool? = nil,
        isUncategorized: Bool? = nil
    ) {
        self.accountId = accountId
        self.categoryId = categoryId
        self.tagId = tagId
        self.interval = interval
        self.isPending = isPending
        self.isRecurring = isRecurring
        self.needsReview = needsReview
        self.isUncategorized = isUncategorized
    }
}
