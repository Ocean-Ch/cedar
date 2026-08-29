import SwiftUI

// MARK: - WrapLayout
// Left-aligned flow layout: subviews take their ideal size and wrap onto new
// rows when the proposed width runs out. Used for chip collections (tags)
// where a grid's equal-width cells would distort the pill silhouettes.

struct WrapLayout: Layout {
    var spacing: CGFloat = AppSpacing.sm

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = makeRows(maxWidth: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in makeRows(maxWidth: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                // Center each chip vertically within its row so mixed-height
                // neighbours share a visual midline.
                let dy = (row.height - size.height) / 2
                subviews[index].place(
                    at: CGPoint(x: x, y: y + dy),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func makeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let widthIfAdded = current.indices.isEmpty
                ? size.width
                : current.width + spacing + size.width
            if !current.indices.isEmpty && widthIfAdded > maxWidth {
                rows.append(current)
                current = Row()
                current.indices = [index]
                current.width = size.width
                current.height = size.height
            } else {
                current.indices.append(index)
                current.width = widthIfAdded
                current.height = max(current.height, size.height)
            }
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

// MARK: - Preview

#Preview("WrapLayout") {
    WrapLayout(spacing: AppSpacing.sm) {
        ForEach(
            ["japan trip", "reimbursable", "wedding", "subscriptions",
             "one-off", "tax deductible", "shared with roommates"],
            id: \.self
        ) { name in
            TagChip(label: name, onRemove: {})
        }
    }
    .padding(AppSpacing.xl)
    .frame(width: 320)
    .background(Color.appSurface)
}
