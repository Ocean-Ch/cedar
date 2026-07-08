import Foundation

/// Describes what triggers a Rule. Stored as JSON in the database — the
/// type-tagged encoding below is the persisted contract, so new cases may be
/// added but existing tags must keep decoding forever.
indirect enum RuleCondition: Codable, Equatable {
    case merchantContains(String)
    case noteContains(String)
    case amountGreaterThan(Decimal)
    case amountLessThan(Decimal)
    case accountIs(UUID)
    case isExpense
    case isIncome
    /// Matches only when every sub-condition matches (AND). A second rule is
    /// the OR — there is deliberately no `anyOf`.
    case allOf([RuleCondition])

    private enum CodingKeys: String, CodingKey {
        case type, value, conditions
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .merchantContains(let s):
            try container.encode("merchantContains", forKey: .type)
            try container.encode(s, forKey: .value)
        case .noteContains(let s):
            try container.encode("noteContains", forKey: .type)
            try container.encode(s, forKey: .value)
        case .amountGreaterThan(let d):
            try container.encode("amountGreaterThan", forKey: .type)
            try container.encode("\(d)", forKey: .value)
        case .amountLessThan(let d):
            try container.encode("amountLessThan", forKey: .type)
            try container.encode("\(d)", forKey: .value)
        case .accountIs(let id):
            try container.encode("accountIs", forKey: .type)
            try container.encode(id.uuidString, forKey: .value)
        case .isExpense:
            try container.encode("isExpense", forKey: .type)
        case .isIncome:
            try container.encode("isIncome", forKey: .type)
        case .allOf(let conditions):
            try container.encode("allOf", forKey: .type)
            try container.encode(conditions, forKey: .conditions)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "merchantContains":
            self = .merchantContains(try container.decode(String.self, forKey: .value))
        case "noteContains":
            self = .noteContains(try container.decode(String.self, forKey: .value))
        case "amountGreaterThan":
            let value = try container.decode(String.self, forKey: .value)
            self = .amountGreaterThan(Decimal(string: value) ?? 0)
        case "amountLessThan":
            let value = try container.decode(String.self, forKey: .value)
            self = .amountLessThan(Decimal(string: value) ?? 0)
        case "accountIs":
            let value = try container.decode(String.self, forKey: .value)
            guard let id = UUID(uuidString: value) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Invalid UUID in accountIs condition")
                )
            }
            self = .accountIs(id)
        case "isExpense":
            self = .isExpense
        case "isIncome":
            self = .isIncome
        case "allOf":
            self = .allOf(try container.decode([RuleCondition].self, forKey: .conditions))
        default:
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown RuleCondition type: \(type)")
            )
        }
    }
}
