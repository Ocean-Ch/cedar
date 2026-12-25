import SwiftUI

// MARK: - ShareBar
// One horizontal bar split by share of a whole. The segments never overrun
// the width they're given: gaps come out of the drawable width first, and
// whatever the segments don't account for (the long tail of small
// categories) stays visible as the track rather than being stretched away.

struct ShareBar: View {
    struct Segment: Identifiable {
        let id: AnyHashable
        let color: Color
        /// 0…1 of the whole the bar stands for.
        let share: Double
    }

    let segments: [Segment]
    var height: CGFloat = 10

    private let gap: CGFloat = 2
    private let minimumWidth: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: gap) {
                ForEach(Array(zip(segments, widths(in: geo.size.width))), id: \.0.id) { segment, width in
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .fill(segment.color)
                        .frame(width: width)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .leading) {
                RoundedRectangle(cornerRadius: AppRadius.lg)
                    .fill(Color.appSurfaceContainerHigh)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// Widths that sum (with gaps) to at most `total`, tiny shares lifted to
    /// a visible sliver at the expense of the larger ones.
    private func widths(in total: CGFloat) -> [CGFloat] {
        guard !segments.isEmpty else { return [] }
        let drawable = max(total - gap * CGFloat(segments.count - 1), 0)
        let raw = segments.map { max(minimumWidth, drawable * CGFloat($0.share)) }
        let sum = raw.reduce(0, +)
        guard sum > drawable, sum > 0 else { return raw }
        return raw.map { $0 * drawable / sum }
    }
}

// MARK: - Preview

#Preview("ShareBar") {
    VStack(spacing: AppSpacing.lg) {
        ShareBar(segments: [
            .init(id: UUID(), color: .appPrimary, share: 0.53),
            .init(id: UUID(), color: .appSecondary, share: 0.14),
            .init(id: UUID(), color: .appTertiary, share: 0.08),
        ])
        ShareBar(segments: [.init(id: UUID(), color: .appPrimary, share: 1)])
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}
