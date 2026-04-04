import Foundation

/// Describes what triggers a Rule. Stored as JSON in the database.
enum RuleCondition: Codable, Equatable {
    case merchantContains(String)
    case amountGreaterThan(Decimal)
    case amountLessThan(Decimal)

    private enum CodingKeys: String, CodingKey {
        case type, value
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .merchantContains(let s):
            try container.encode("merchantContains", forKey: .type)
            try container.encode(s, forKey: .value)
        case .amountGreaterThan(let d):
            try container.encode("amountGreaterThan", forKey: .type)
            try container.encode("\(d)", forKey: .value)
        case .amountLessThan(let d):
            try container.encode("amountLessThan", forKey: .type)
            try container.encode("\(d)", forKey: .value)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        let value = try container.decode(String.self, forKey: .value)
        switch type {
        case "merchantContains":
            self = .merchantContains(value)
        case "amountGreaterThan":
            self = .amountGreaterThan(Decimal(string: value) ?? 0)
        case "amountLessThan":
            self = .amountLessThan(Decimal(string: value) ?? 0)
        default:
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown RuleCondition type: \(type)")
            )
        }
    }
}
