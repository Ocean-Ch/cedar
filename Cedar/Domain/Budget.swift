import Foundation

struct Budget: Equatable, Identifiable {
    let id: UUID
    let createdAt: Date
    var categoryId: UUID
    var amount: Decimal
    var period: BudgetPeriod
    var startDate: Date
    var endDate: Date?
    var rollover: Bool
    var alertThreshold: Decimal
}
