import SwiftUI

// MARK: - SegmentedPillPicker
// Capsule-tracked segmented selector used wherever a screen needs to scope
// its content to one of a small set of values — chart range on the dashboard,
// account group on Accounts, category kind on Categories. The same visual
// vocabulary across all three: surface-bright track, primary-on-primary
// selected pill, primary text on the inactive pills.
//
// Generic over the bound value (any Hashable, including Optional<Hashable>).

struct SegmentedPillPicker<Value: Hashable>: View {
    struct Segment {
        let label: String
        let value: Value
    }

    let segments: [Segment]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(segments, id: \.value) { segment in
                pill(segment)
            }
        }
        .padding(AppSpacing.xs)
        .background(Color.appSurfaceBright.opacity(0.8))
        .clipShape(Capsule())
        // Never compress: a squeezed picker wraps its labels a letter per
        // line. Rows that can't fit it re-flow instead (`ViewThatFits`).
        .fixedSize()
        #if os(iOS)
        // Five ranges can't grow past this and still fit a phone's width;
        // unbounded, the picker pushed the whole page off both edges.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        #endif
    }

    /// Fingers need a taller pill than a pointer does.
    private var pillVerticalPadding: CGFloat {
        #if os(iOS)
        AppSpacing.sm
        #else
        AppSpacing.xs
        #endif
    }

    private func pill(_ segment: Segment) -> some View {
        let isSelected = segment.value == selection
        return Button {
            selection = segment.value
        } label: {
            Text(segment.label)
                .appLabelStyle()
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color.appOnPrimary : Color.appPrimary)
                .padding(.horizontal, AppSpacing.sm)
                .padding(.vertical, pillVerticalPadding)
                .background(
                    Capsule().fill(isSelected ? Color.appPrimary : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
    }
}

// Lets `ForEach(segments, id: \.value)` work when Value is an enum-of-cases.
extension SegmentedPillPicker.Segment: Identifiable where Value: Hashable {
    var id: Value { value }
}

// MARK: - Preview

private enum DemoRange: String, Hashable, CaseIterable { case w, m, y, all }

#Preview("SegmentedPillPicker") {
    @Previewable @State var range: DemoRange = .m
    @Previewable @State var group: String? = nil

    VStack(spacing: AppSpacing.lg) {
        SegmentedPillPicker(
            segments: DemoRange.allCases.map {
                .init(label: $0.rawValue.uppercased(), value: $0)
            },
            selection: $range
        )

        SegmentedPillPicker<String?>(
            segments: [
                .init(label: "All",   value: nil),
                .init(label: "Cash",  value: "cash"),
                .init(label: "Credit", value: "credit"),
            ],
            selection: $group
        )
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}
