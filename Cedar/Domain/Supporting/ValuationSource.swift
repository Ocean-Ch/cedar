import Foundation

enum ValuationSource: String, Codable, CaseIterable {
    case manual
    case aiEstimated = "ai_estimated"
}
