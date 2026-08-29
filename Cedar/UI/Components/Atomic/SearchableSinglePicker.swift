import SwiftUI

// MARK: - SearchableSinglePicker
// Field-anchored single-select picker: closed it wears the same FormField
// pill silhouette as every other input; open it pops a floating panel
// anchored under the trigger (no callout arrow, no chrome), revealing an
// optional search field and a filtered, scrollable list. Drives Category,
// Account, Account Type, and Currency.
//
// The panel is hoisted out of the trigger's view tree via the shared
// `floatingPickerOverlayHost()` — sibling rows never shift down. Hosts
// must apply the modifier above any clipping ancestor (FormSheet already
// does this for every modal form).
//
// Generic over the item shape and the id type — pass a key-path to the id
// rather than relying on `Identifiable` so plain enums and `String` lists
// (currency codes) work without wrapping. `searchable: false` collapses the
// picker to expansion + chevron only for tiny fixed lists.

struct SearchableSinglePicker<Item, ID: Hashable>: View {
    let items: [Item]
    @Binding var selectedId: ID?
    let id: KeyPath<Item, ID>
    let label: String
    let placeholder: String
    let name: (Item) -> String
    /// Optional muted second column, shown in the list only — the closed
    /// field keeps `name` alone. A search query matches either column.
    var secondary: (Item) -> String? = { _ in nil }
    var icon: (Item) -> (systemName: String, color: Color)? = { _ in nil }
    var includeNone: Bool = false
    var noneLabel: String = "None"
    var searchable: Bool = true

    @State private var isOpen = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var selected: Item? {
        items.first { $0[keyPath: id] == selectedId }
    }

    private var matches: [Item] {
        guard searchable, !query.isEmpty else { return items }
        return items.filter { item in
            name(item).localizedCaseInsensitiveContains(query)
                || secondary(item)?.localizedCaseInsensitiveContains(query) == true
        }
    }

    var body: some View {
        trigger
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.lg)
                    .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
            .anchorPreference(
                key: FloatingPickerPresentationKey.self,
                value: .bounds
            ) { anchor in
                guard isOpen else { return nil }
                return FloatingPickerPresentation(
                    anchor: anchor,
                    layout: .matchTrigger,
                    panel: { AnyView(floatingPanel(maxHeight: $0)) },
                    dismiss: close
                )
            }
    }

    // MARK: Floating panel
    // Same vocabulary as the trigger interior — search row + scrollable list
    // — bordered, surface-tinted, and shadowed so it reads as a discrete
    // surface hovering over the form.

    private func floatingPanel(maxHeight budget: CGFloat) -> some View {
        VStack(spacing: 0) {
            if searchable {
                PickerSearchRow(query: $query, focused: $searchFocused) {
                    if let first = matches.first { select(first[keyPath: id]) }
                }
                Divider().overlay(Color.appOutlineVariant.opacity(0.5))
            }
            resultsList(maxHeight: budget)
        }
        .background(Color.appSurfaceContainerLowest)
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.lg)
                .stroke(Color.appOutlineVariant.opacity(0.7), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)
    }

    // MARK: Trigger

    private var trigger: some View {
        Button {
            toggleOpen()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                HStack(spacing: AppSpacing.sm) {
                    if let item = selected {
                        if let ico = icon(item) {
                            Image(systemName: ico.systemName)
                                .imageScale(.small)
                                .foregroundStyle(ico.color)
                        }
                        Text(name(item))
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                            .lineLimit(1)
                    } else {
                        Text(placeholder)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.55))
                    }
                    Spacer(minLength: 0)
                    PickerChevron(isOpen: isOpen)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Results

    private func resultsList(maxHeight budget: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                if includeNone, query.isEmpty {
                    PickerRow(isSelected: selectedId == nil, action: { select(nil) }) {
                        Text(noneLabel)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                }
                if matches.isEmpty {
                    PickerEmptyState(text: "No matches")
                } else {
                    ForEach(matches, id: id) { item in
                        PickerRow(
                            isSelected: selectedId == item[keyPath: id],
                            action: { select(item[keyPath: id]) }
                        ) {
                            if let ico = icon(item) {
                                Image(systemName: ico.systemName)
                                    .imageScale(.small)
                                    .foregroundStyle(ico.color)
                                    .frame(width: 18)
                            }
                            Text(name(item))
                                .font(.appBody)
                                .foregroundStyle(Color.appOnSurface)
                                .frame(
                                    minWidth: secondary(item) == nil ? nil : 34,
                                    alignment: .leading
                                )
                            if let detail = secondary(item) {
                                Text(detail)
                                    .font(.appBody)
                                    .foregroundStyle(Color.appOnSurfaceVariant)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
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
            preferred: 240
        ))
    }

    // MARK: Actions

    private func toggleOpen() {
        if isOpen { close() } else { open() }
    }

    private func open() {
        isOpen = true
        if searchable {
            // Slight delay so the panel mounts before focus arrives —
            // FocusState set on an unmounted view is silently dropped.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                searchFocused = true
            }
        }
    }

    private func close() {
        isOpen = false
        query = ""
        searchFocused = false
    }

    private func select(_ value: ID?) {
        selectedId = value
        close()
    }
}

// MARK: - Required-selection convenience init
// For VMs that hold a non-optional selection (e.g. `selectedType: AccountType`
// — there's always a value), this overload bridges a `Binding<ID>` into the
// optional storage and forbids deselection.

extension SearchableSinglePicker {
    init(
        items: [Item],
        selection: Binding<ID>,
        id: KeyPath<Item, ID>,
        label: String,
        placeholder: String,
        name: @escaping (Item) -> String,
        secondary: @escaping (Item) -> String? = { _ in nil },
        icon: @escaping (Item) -> (systemName: String, color: Color)? = { _ in nil },
        searchable: Bool = true
    ) {
        self.init(
            items: items,
            selectedId: Binding(
                get: { Optional(selection.wrappedValue) },
                set: { if let v = $0 { selection.wrappedValue = v } }
            ),
            id: id,
            label: label,
            placeholder: placeholder,
            name: name,
            secondary: secondary,
            icon: icon,
            includeNone: false,
            searchable: searchable
        )
    }
}

// MARK: - Preview

#Preview("Category — with icon & None") {
    struct Demo: View {
        @State private var id: UUID? = nil
        let cats: [Category] = [
            .init(id: UUID(), createdAt: .now, name: "Housing", color: "#7C8FA6",
                  icon: "house.fill", parentCategoryId: nil, isSystem: true, kind: .expense),
            .init(id: UUID(), createdAt: .now, name: "Groceries", color: "#6FA37C",
                  icon: "cart.fill", parentCategoryId: nil, isSystem: true, kind: .expense),
            .init(id: UUID(), createdAt: .now, name: "Dining Out", color: "#C97A5B",
                  icon: "fork.knife", parentCategoryId: nil, isSystem: true, kind: .expense),
        ]
        var body: some View {
            SearchableSinglePicker(
                items: cats,
                selectedId: $id,
                id: \.id,
                label: "Category",
                placeholder: "Select Category",
                name: \.name,
                icon: { (systemName: $0.icon, color: Color(hex: $0.color)) },
                includeNone: true
            )
            .padding(AppSpacing.xl)
            .frame(width: 520, height: 480, alignment: .topLeading)
            .background(Color.appSurfaceContainerLowest)
        }
    }
    return Demo()
}
