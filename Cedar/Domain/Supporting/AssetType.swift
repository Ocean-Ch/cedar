import Foundation

enum AssetType: String, Codable, CaseIterable {
    case vehicle
    case realEstate = "real_estate"
    case other
}
