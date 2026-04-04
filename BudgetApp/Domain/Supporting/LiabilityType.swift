import Foundation

enum LiabilityType: String, Codable, CaseIterable {
    case mortgage
    case autoLoan = "auto_loan"
    case studentLoan = "student_loan"
    case creditLine = "credit_line"
    case other
}
