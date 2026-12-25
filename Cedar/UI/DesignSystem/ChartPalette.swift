import SwiftUI

// MARK: - ChartPalette
// The theme colours a chart cycles through when its parts have no colour of
// their own. Pure token lookups, so callable from any isolation.

enum ChartPalette {
    static func colors(for count: Int) -> [Color] {
        let palette: [Color] = [
            .appPrimary,
            .appSecondary,
            .appTertiary,
            .appPrimaryFixed,
            .appSecondaryContainer,
            .appTertiaryFixed,
        ]
        return (0..<count).map { palette[$0 % palette.count] }
    }
}
