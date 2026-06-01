import Foundation

// MARK: - GrainIntensity
// Continuous strength for the canvas grain overlay, expressed as a
// dimensionless opacity multiplier in [min, max]. The picker on Settings is
// a slider over this range. Tuned against the darkest theme surface — past
// ~0.22 the grain starts to dominate the palette.

enum GrainIntensity {
    static let min: Double = 0.0
    static let max: Double = 0.08
    static let `default`: Double = 0.06   // ~75% of max — the warm, lived-in
                                          // setting that pairs with Lamplit Oak.

    /// Clamp arbitrary input back into the valid range so persisted /
    /// restored values can't drift out of bounds.
    static func clamp(_ value: Double) -> Double {
        Swift.min(Swift.max(value, min), max)
    }
}
