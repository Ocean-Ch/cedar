import SwiftUI

// MARK: - ChartRangePicker
// Pill row of time-range buttons (1M / 3M / 1Y / 5Y / All Time). Reusable
// across surfaces that need the same selector — wrapped in a soft capsule so
// it can sit in a header next to other affordances without needing its own
// background card.

struct ChartRangePicker: View {
    @Binding var selection: ChartRange

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ChartRange.allCases) { range in
                pill(for: range)
            }
        }
        .padding(.vertical, AppSpacing.xs)
        .padding(.horizontal, AppSpacing.xs)
        .background(Color.appSurfaceBright.opacity(0.8))
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.full))
        // Never compress — see `SegmentedPillPicker`.
        .fixedSize()
    }

    private func pill(for range: ChartRange) -> some View {
        let isSelected = selection == range
        return Button {
            selection = range
        } label: {
            Text(range.label)
                .appLabelStyle()
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color.appOnPrimary : Color.appPrimary)
                .padding(.horizontal, AppSpacing.sm)
                .padding(.vertical, AppSpacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.full)
                        .fill(isSelected ? Color.appPrimary : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }
}

// MARK: - Preview

#Preview("ChartRangePicker") {
    StatefulPreviewWrapper(ChartRange.oneMonth) { binding in
        ChartRangePicker(selection: binding)
            .padding(AppSpacing.xl)
            .background(Color.appSurface)
    }
}

private struct StatefulPreviewWrapper<Value, Content: View>: View {
    @State private var value: Value
    let content: (Binding<Value>) -> Content

    init(_ initial: Value, @ViewBuilder content: @escaping (Binding<Value>) -> Content) {
        _value = State(initialValue: initial)
        self.content = content
    }

    var body: some View { content($value) }
}
