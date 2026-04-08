import Foundation

/// Describes what a Rule does when its condition is met. Stored as JSON in the database.
enum RuleAction: Codable, Equatable {
    case setCategory(UUID)
    case addTag(UUID)
    case setMerchantName(String)

    private enum CodingKeys: String, CodingKey {
        case type, value
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .setCategory(let id):
            try container.encode("setCategory", forKey: .type)
            try container.encode(id.uuidString, forKey: .value)
        case .addTag(let id):
            try container.encode("addTag", forKey: .type)
            try container.encode(id.uuidString, forKey: .value)
        case .setMerchantName(let s):
            try container.encode("setMerchantName", forKey: .type)
            try container.encode(s, forKey: .value)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        let value = try container.decode(String.self, forKey: .value)
        switch type {
        case "setCategory":
            guard let id = UUID(uuidString: value) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Invalid UUID in setCategory action")
                )
            }
            self = .setCategory(id)
        case "addTag":
            guard let id = UUID(uuidString: value) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Invalid UUID in addTag action")
                )
            }
            self = .addTag(id)
        case "setMerchantName":
            self = .setMerchantName(value)
        default:
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown RuleAction type: \(type)")
            )
        }
    }
}
