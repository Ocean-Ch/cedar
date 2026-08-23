import SwiftUI

// MARK: - SearchableMultiPicker
// Multi-select sibling of SearchableSinglePicker. Same field-anchored
// expansion, same search bar, same row vocabulary — but tapping a row
// toggles membership without closing the picker so the user can pick
// several items in one open.

struct SearchableMultiPicker<Item: Identifiable>: View where Item.ID == UUID {
    let items: [Item]
    @Binding var selectedIds: [UUID]
    let label: String
    let placeholder: String
    let name: (Item) -> String
    var emptyItemsMessage: String = "No items yet."

    @State private var isOpen = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var selectedSet: Set<UUID> { Set(selectedIds) }

    private var selectedOrdered: [Item] {
        selectedIds.compactMap { id in items.first { $0.id == id } }
    }

    private var matches: [Item] {
        guard !query.isEmpty else { return items }
        return items.filter { name($0).localizedCaseInsensitiveContains(query) }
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

    private func floatingPanel(maxHeight budget: CGFloat) -> some View {
        VStack(spacing: 0) {
            PickerSearchRow(query: $query, focused: $searchFocused) {
                if let first = matches.first { toggle(first.id) }
            }
            Divider().overlay(Color.appOutlineVariant.opacity(0.5))
            resultsList(maxHeight: budget)
                .fixedSize(horizontal: false, vertical: true)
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
                    if selectedOrdered.isEmpty {
                        Text(placeholder)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.55))
                    } else {
                        Text(selectedOrdered.map(name).joined(separator: ", "))
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                            .lineLimit(1)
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
                if items.isEmpty {
                    PickerEmptyState(text: emptyItemsMessage)
                } else if matches.isEmpty {
                    PickerEmptyState(text: "No matches")
                } else {
                    ForEach(matches) { item in
                        PickerRow(
                            isSelected: selectedSet.contains(item.id),
                            action: { toggle(item.id) }
                        ) {
                            Text(name(item))
                                .font(.appBody)
                                .foregroundStyle(Color.appOnSurface)
                        }
                    }
                }
            }
            .padding(AppSpacing.xs)
        }
        .frame(maxHeight: FloatingPickerMetrics.listHeight(
            budget: budget,
            searchable: true,
            preferred: 240
        ))
    }

    // MARK: Actions

    private func toggleOpen() {
        if isOpen { close() } else { open() }
    }

    private func open() {
        isOpen = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            searchFocused = true
        }
    }

    private func close() {
        isOpen = false
        query = ""
        searchFocused = false
    }

    private func toggle(_ id: UUID) {
        if let idx = selectedIds.firstIndex(of: id) {
            selectedIds.remove(at: idx)
        } else {
            selectedIds.append(id)
        }
    }
}
