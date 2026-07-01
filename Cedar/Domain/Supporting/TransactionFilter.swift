import Foundation

struct TransactionFilter {
    var accountId: UUID?
    var categoryId: UUID?
    var tagId: UUID?
    var interval: DateInterval?
    var isPending: Bool?
    var isRecurring: Bool?
    var needsReview: Bool?

    init(
        accountId: UUID? = nil,
        categoryId: UUID? = nil,
        tagId: UUID? = nil,
        interval: DateInterval? = nil,
        isPending: Bool? = nil,
        isRecurring: Bool? = nil,
        needsReview: Bool? = nil
    ) {
        self.accountId = accountId
        self.categoryId = categoryId
        self.tagId = tagId
        self.interval = interval
        self.isPending = isPending
        self.isRecurring = isRecurring
        self.needsReview = needsReview
    }
}
