import SwiftUI

// MARK: - InlineDropdownPicker
// Compact-trigger sibling of `SearchableSinglePicker`. Where the latter wears
// the full-width FormField silhouette appropriate to modal forms, this
// variant wears a small capsule pill (`CODE ▾` in primary-on-surfaceBright)
// for row-aligned settings. The expanded panel reuses `PickerSearchRow` and
// `PickerRow` so the two pickers feel like one family closed-or-open.
//
// The panel does NOT participate in normal layout: an `anchorPreference`
// publishes the trigger's bounds and an `AnyView` of the panel up the tree,
// where a host (`inlineDropdownOverlayHost()`) reads it via
// `overlayPreferenceValue` and renders the panel in its own GeometryReader.
// Hoisting the host above any clipping ancestor (ScrollView, sectionCard) is
// what lets the panel float over siblings without pushing them or being
// clipped.

struct InlineDropdownPicker<Item, ID: Hashable>: View {
    let items: [Item]
    @Binding var selection: ID
    let id: KeyPath<Item, ID>
    let display: (Item) -> String
    var placeholder: String = "—"
    var searchable: Bool = true
    var panelWidth: CGFloat = 220
    var panelMaxHeight: CGFloat = 240

    @State private var isOpen = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var selected: Item? {
        items.first { $0[keyPath: id] == selection }
    }

    private var matches: [Item] {
        guard searchable, !query.isEmpty else { return items }
        return items.filter { display($0).localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        trigger
            .anchorPreference(
                key: InlineDropdownPresentationKey.self,
                value: .bounds
            ) { anchor in
                guard isOpen else { return nil }
                return InlineDropdownPresentation(
                    anchor: anchor,
                    panelWidth: panelWidth,
                    panel: AnyView(panel),
                    dismiss: closePanel
                )
            }
    }

    // MARK: Trigger

    private var trigger: some View {
        Button(action: toggle) {
            HStack(spacing: AppSpacing.xs) {
                Text(selected.map(display) ?? placeholder)
                    .appLabelStyle()
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .foregroundStyle(Color.appPrimary)
            .padding(.horizontal, AppSpacing.sm + AppSpacing.xs)
            .padding(.vertical, AppSpacing.xs + AppSpacing.xs)
            .background(Color.appSurfaceBright.opacity(0.8))
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    // MARK: Panel

    private var panel: some View {
        VStack(spacing: 0) {
            if searchable {
                PickerSearchRow(query: $query, focused: $searchFocused) {
                    if let first = matches.first { commit(first[keyPath: id]) }
                }
                Divider().overlay(Color.appOutlineVariant.opacity(0.5))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    if matches.isEmpty {
                        PickerEmptyState(text: "No matches")
                    } else {
                        ForEach(matches, id: id) { item in
                            PickerRow(
                                isSelected: item[keyPath: id] == selection,
                                action: { commit(item[keyPath: id]) }
                            ) {
                                Text(display(item))
                                    .font(.appBody)
                                    .foregroundStyle(Color.appOnSurface)
                            }
                        }
                    }
                }
                .padding(AppSpacing.xs)
            }
            .frame(maxHeight: panelMaxHeight)
            // Without fixedSize the ScrollView would happily accept the full
            // host height; clamp it to its content so the panel hugs the
            // shortest currency list as tightly as the longest.
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: panelWidth)
        .background(Color.appSurfaceContainerLowest)
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)
    }

    // MARK: Actions

    private func toggle() {
        if isOpen { closePanel() } else { openPanel() }
    }

    private func openPanel() {
        isOpen = true
        if searchable {
            // Slight delay so the panel mounts before focus arrives —
            // FocusState set on an unmounted view is silently dropped.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                searchFocused = true
            }
        }
    }

    private func closePanel() {
        isOpen = false
        query = ""
        searchFocused = false
    }

    private func commit(_ value: ID) {
        selection = value
        closePanel()
    }
}

// MARK: - Presentation envelope

struct InlineDropdownPresentation {
    let anchor: Anchor<CGRect>
    let panelWidth: CGFloat
    let panel: AnyView
    let dismiss: () -> Void
}

struct InlineDropdownPresentationKey: PreferenceKey {
    // `nil` literal — no shared mutable state in practice; the Sendable
    // check trips because the envelope carries an AnyView/closure.
    nonisolated(unsafe) static let defaultValue: InlineDropdownPresentation? = nil
    static func reduce(
        value: inout InlineDropdownPresentation?,
        nextValue: () -> InlineDropdownPresentation?
    ) {
        // Last non-nil wins. Sibling pickers can both publish on the same
        // pass: the open one will produce a non-nil; closed ones produce nil
        // which we don't allow to clobber an already-set presentation.
        if let next = nextValue() { value = next }
    }
}

// MARK: - Overlay host

extension View {
    /// Apply at the root of any screen that hosts `InlineDropdownPicker`s,
    /// _above_ any clipping ancestor (ScrollView, masked card). The host
    /// renders the open picker's panel in its own coordinate space so the
    /// panel never participates in the screen's normal layout.
    func inlineDropdownOverlayHost() -> some View {
        overlayPreferenceValue(InlineDropdownPresentationKey.self) { presentation in
            if let p = presentation {
                GeometryReader { proxy in
                    let triggerFrame = proxy[p.anchor]
                    ZStack(alignment: .topLeading) {
                        // Hit-only backdrop: invisible but tappable. Closing
                        // on outside-click is the same instinct the system
                        // popover has, just without the system chrome.
                        Color.black.opacity(0.0001)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture { p.dismiss() }

                        p.panel
                            .frame(width: p.panelWidth, alignment: .topLeading)
                            .offset(
                                x: max(0, triggerFrame.maxX - p.panelWidth),
                                y: triggerFrame.maxY + AppSpacing.xs
                            )
                    }
                }
            }
        }
    }
}

// MARK: - Preview

#Preview("InlineDropdownPicker") {
    struct Demo: View {
        @State private var code = "USD"
        let codes = ["USD", "EUR", "GBP", "JPY", "CAD", "AUD", "CHF", "SEK"]
        var body: some View {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                HStack {
                    Text("Display currency").font(.appBody).foregroundStyle(Color.appOnSurface)
                    Spacer()
                    InlineDropdownPicker(
                        items: codes,
                        selection: $code,
                        id: \.self,
                        display: { $0 }
                    )
                }
                Text("Selected: \(code)").font(.appBody).foregroundStyle(Color.appOnSurfaceVariant)
            }
            .padding(AppSpacing.xl)
            .frame(width: 520, height: 480, alignment: .topLeading)
            .background(Color.appSurfaceContainerLowest)
            .inlineDropdownOverlayHost()
        }
    }
    return Demo()
}
