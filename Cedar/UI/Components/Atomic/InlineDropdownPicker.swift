import SwiftUI

// MARK: - InlineDropdownPicker
// Compact-trigger sibling of `SearchableSinglePicker`. Where the latter wears
// the full-width FormField silhouette appropriate to modal forms, this
// variant wears a small capsule pill (`CODE ▾` in primary-on-surfaceBright)
// for row-aligned settings. Both pickers ride the same floating panel
// machinery (see `floatingPickerOverlayHost`) and reuse `PickerSearchRow` /
// `PickerRow`, so the two feel like one family closed-or-open.

struct InlineDropdownPicker<Item, ID: Hashable>: View {
    let items: [Item]
    @Binding var selection: ID
    let id: KeyPath<Item, ID>
    let display: (Item) -> String
    /// Optional muted second column, shown in the list only — the trigger
    /// pill keeps `display` alone so a long secondary never inflates it.
    /// Also widens the search: a query matches either column.
    var secondary: (Item) -> String? = { _ in nil }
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
        return items.filter { item in
            display(item).localizedCaseInsensitiveContains(query)
                || secondary(item)?.localizedCaseInsensitiveContains(query) == true
        }
    }

    var body: some View {
        trigger
            .anchorPreference(
                key: FloatingPickerPresentationKey.self,
                value: .bounds
            ) { anchor in
                guard isOpen else { return nil }
                return FloatingPickerPresentation(
                    anchor: anchor,
                    layout: .fixed(width: panelWidth, alignment: .trailing),
                    panel: { AnyView(panel(maxHeight: $0)) },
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

    private func panel(maxHeight budget: CGFloat) -> some View {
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
                                rowContent(item)
                            }
                        }
                    }
                }
                .padding(AppSpacing.xs)
            }
            // Explicit height (not max) because SwiftUI ScrollView's
            // .frame(maxHeight:) is unreliable when wrapped in a VStack whose
            // parent proposes a larger height — the ScrollView happily fills
            // the proposed space. Fixed height = predictable panel.
            .frame(height: FloatingPickerMetrics.listHeight(
                budget: budget,
                searchable: searchable,
                preferred: panelMaxHeight
            ))
        }
        .frame(width: panelWidth)
        .background(Color.appSurfaceContainerLowest)
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)
    }

    /// One or two columns depending on whether the caller supplied a
    /// `secondary`. The primary gets a floor width so the second column lines
    /// up down the list (uniform-length codes hit it exactly); the secondary
    /// truncates rather than wraps, keeping every row one line tall.
    @ViewBuilder
    private func rowContent(_ item: Item) -> some View {
        if let detail = secondary(item) {
            HStack(spacing: AppSpacing.sm) {
                Text(display(item))
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .frame(minWidth: 34, alignment: .leading)
                Text(detail)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        } else {
            Text(display(item))
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
        }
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

// MARK: - Floating panel infrastructure
// Both InlineDropdownPicker (compact pill) and SearchableSinglePicker
// (full-width form field) publish their open panel through this single key,
// so a screen only needs one host modifier to support either.

struct FloatingPickerPresentation {
    let anchor: Anchor<CGRect>
    let layout: Layout
    /// Built with the vertical room the host can actually offer, so the picker
    /// shrinks its own list to fit instead of being clipped. This is what lets
    /// the host keep the panel *below* the trigger in merely-tight space and
    /// reserve the flip for when there is no usable room at all.
    let panel: (CGFloat) -> AnyView
    let dismiss: () -> Void

    enum Layout {
        /// Fixed panel width, aligned to one edge of the trigger. `.trailing`
        /// for right-anchored capsule pills, `.leading` for left-anchored.
        case fixed(width: CGFloat, alignment: HorizontalAlignment)
        /// Panel matches the trigger's measured width, left-aligned to it —
        /// for full-width form-field pickers, so the panel reads as the
        /// trigger expanding downward.
        case matchTrigger
    }
}

/// Sizing rules shared by both pickers and the host, kept in one place so the
/// host's flip decision and the panels' self-sizing can't drift apart.
enum FloatingPickerMetrics {
    /// Search field + its hairline divider. Measures 38pt; rounded up so the
    /// panel always lands a hair *under* the budget it was handed — erring the
    /// other way would clip the panel's bottom border against the host edge.
    static let searchChromeHeight: CGFloat = 39

    /// Below this much room, a dropdown is too squeezed to be worth keeping
    /// under its trigger — roughly the search row plus four list rows.
    static let minimumUsableHeight: CGFloat = 200

    /// List height for a given vertical budget: never taller than the
    /// picker's preferred size, never so short it collapses to a sliver.
    static func listHeight(
        budget: CGFloat,
        searchable: Bool,
        preferred: CGFloat
    ) -> CGFloat {
        let chrome = searchable ? searchChromeHeight : 0
        return min(preferred, max(80, budget - chrome))
    }
}

struct FloatingPickerPresentationKey: PreferenceKey {
    // `nil` literal — no shared mutable state in practice; the Sendable
    // check trips because the envelope carries an AnyView/closure.
    nonisolated(unsafe) static let defaultValue: FloatingPickerPresentation? = nil
    static func reduce(
        value: inout FloatingPickerPresentation?,
        nextValue: () -> FloatingPickerPresentation?
    ) {
        // Last non-nil wins. Sibling pickers can both publish on the same
        // pass: the open one will produce a non-nil; closed ones produce nil
        // which we don't allow to clobber an already-set presentation.
        if let next = nextValue() { value = next }
    }
}

extension View {
    /// Apply at the root of any screen that hosts floating pickers,
    /// _above_ any clipping ancestor (ScrollView, masked card). The host
    /// renders the open picker's panel in its own coordinate space so the
    /// panel never participates in the screen's normal layout.
    ///
    /// Placement is space-aware:
    ///   • If there's enough room below the trigger, the panel renders
    ///     below (the usual case).
    ///   • If below is tight and above has more room, the panel flips up
    ///     and anchors its bottom edge at the trigger's top.
    ///   • Either way, the panel's height is clamped to the available
    ///     space minus a margin, so the panel never extends past the host
    ///     bounds (no more clipping at the sheet edge).
    func floatingPickerOverlayHost() -> some View {
        overlayPreferenceValue(FloatingPickerPresentationKey.self) { presentation in
            if let p = presentation {
                GeometryReader { proxy in
                    let triggerFrame = proxy[p.anchor]
                    let (originX, panelWidth) = floatingPickerPanelGeometry(
                        for: p.layout,
                        trigger: triggerFrame
                    )
                    let gap = AppSpacing.xs
                    let spaceBelow = max(0, proxy.size.height - triggerFrame.maxY - gap)
                    let spaceAbove = max(0, triggerFrame.minY - gap)
                    // Downward is the default reading direction, and flipping
                    // up throws the panel over whatever the user was just
                    // looking at — so flip only when below is too cramped to
                    // be *usable*, never merely because it can't hold the
                    // panel's full preferred height. Since the panel now sizes
                    // its list to the budget it's handed, tight-but-workable
                    // space yields a shorter dropdown rather than a flip.
                    let flipUp = spaceBelow < FloatingPickerMetrics.minimumUsableHeight
                        && spaceAbove > spaceBelow
                    let availableHeight = flipUp ? spaceAbove : spaceBelow

                    ZStack(alignment: .topLeading) {
                        // Hit-only backdrop: invisible but tappable. Outside-
                        // click dismiss matches the system popover instinct
                        // without dragging in the system chrome.
                        Color.black.opacity(0.0001)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture { p.dismiss() }

                        if flipUp {
                            // Container is exactly the height of the room
                            // above the trigger. Color.clear fills the whole
                            // container (it accepts any proposed size); the
                            // panel rides ZStack's .bottom alignment to land
                            // just above the trigger. ZStack alignment is
                            // robust to fixedSize behavior from descendants
                            // — VStack + Spacer is not.
                            ZStack(alignment: .bottom) {
                                Color.clear
                                p.panel(availableHeight)
                                    .frame(
                                        maxHeight: max(120, availableHeight),
                                        alignment: .bottom
                                    )
                            }
                            .frame(
                                width: panelWidth,
                                height: max(0, triggerFrame.minY - gap)
                            )
                            .offset(x: max(0, originX), y: 0)
                        } else {
                            p.panel(availableHeight)
                                .frame(
                                    width: panelWidth,
                                    alignment: .topLeading
                                )
                                // `alignment` is load-bearing, not cosmetic: a
                                // `maxHeight` frame resolves to the *clamped
                                // proposal* (the whole space below the
                                // trigger), not to the panel's own height, so
                                // the default .center alignment floated the
                                // panel down by half the leftover room — the
                                // "dropdown opens way below the pill" bug.
                                // Pinning .top makes the frame's top edge the
                                // panel's top edge, which is what the offset
                                // below positions.
                                .frame(
                                    maxHeight: max(120, availableHeight),
                                    alignment: .top
                                )
                                .offset(
                                    x: max(0, originX),
                                    y: triggerFrame.maxY + gap
                                )
                        }
                    }
                }
            }
        }
    }
}

private func floatingPickerPanelGeometry(
    for layout: FloatingPickerPresentation.Layout,
    trigger: CGRect
) -> (originX: CGFloat, width: CGFloat) {
    switch layout {
    case .fixed(let width, let alignment):
        switch alignment {
        case .leading:  return (trigger.minX, width)
        case .trailing: return (trigger.maxX - width, width)
        default:        return (trigger.midX - width / 2, width)
        }
    case .matchTrigger:
        return (trigger.minX, trigger.width)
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
            .floatingPickerOverlayHost()
        }
    }
    return Demo()
}
