import SwiftUI

// MARK: - HoverRevealActions
// Reusable hover-reveal pattern shared by TransactionRow, AccountCard, BudgetCard
// (and any future card that wants the same affordance).
//
// Usage:
//
//   SomeCard {
//       innerHeader
//           .hoverActions(alignment: .topTrailing, onEdit: ..., onDelete: ...)
//       ...
//   }
//   .hoverActionContext()
//
// `.hoverActionContext()` is applied once on the outer view that should respond
// to hover (typically the whole card). It tracks hover internally and broadcasts
// state to children via an environment value.
//
// `.hoverActions(...)` is applied to the specific sub-region that should make
// room for the icons. That sub-region nudges left when hover begins, and the
// edit/delete icons fade + scale in at the chosen alignment.
//
// Either button is omitted when its closure is nil — pass nil for `onDelete` on
// protected items (e.g. system categories).

// MARK: - Environment plumbing

private struct IsHoverActiveKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var isHoverActive: Bool {
        get { self[IsHoverActiveKey.self] }
        set { self[IsHoverActiveKey.self] = newValue }
    }
}

// MARK: - Host modifier

private struct HoverActionContextModifier: ViewModifier {
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .environment(\.isHoverActive, isHovered)
            .contentShape(Rectangle())
            .animation(.snappy(duration: 0.18, extraBounce: 0), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

extension View {
    /// Establishes a hover region. Children using `.hoverActions(...)` reveal
    /// their icons in sync. Apply once per card/row.
    func hoverActionContext() -> some View {
        modifier(HoverActionContextModifier())
    }
}

// MARK: - HoverActionItem

/// One hover-revealed icon button. Rows with bespoke actions (beyond
/// edit/delete) build these directly and pass them to `hoverActions(items:)`.
struct HoverActionItem: Identifiable {
    var id: String { systemImage }
    let systemImage: String
    var tint: Color = Color.appOnSurfaceVariant
    let label: String
    let action: () -> Void
}

// MARK: - Inner reveal modifier

private struct HoverActionsModifier: ViewModifier {
    @Environment(\.isHoverActive) private var isHovered

    let alignment: Alignment
    let actionsWidth: CGFloat
    let items: [HoverActionItem]

    private var scaleAnchor: UnitPoint {
        alignment == .topTrailing ? .topTrailing : .trailing
    }

    func body(content: Content) -> some View {
        content
            .padding(.trailing, !items.isEmpty && isHovered ? actionsWidth : 0)
            .overlay(alignment: alignment) {
                if !items.isEmpty {
                    RowActionIcons(items: items)
                        .opacity(isHovered ? 1 : 0)
                        .scaleEffect(isHovered ? 1 : 0.92, anchor: scaleAnchor)
                        .offset(x: isHovered ? 0 : 6)
                        .allowsHitTesting(isHovered)
                }
            }
    }
}

extension View {
    /// Declares edit/delete icons that fade in when an ancestor
    /// `.hoverActionContext()` becomes hovered. The modified view receives
    /// trailing padding so its content shifts left to make room.
    func hoverActions(
        alignment: Alignment = .trailing,
        actionsWidth: CGFloat = 72,
        onEdit: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        editLabel: String = "Edit",
        deleteLabel: String = "Delete"
    ) -> some View {
        var items: [HoverActionItem] = []
        if let onEdit {
            items.append(HoverActionItem(systemImage: "pencil", label: editLabel, action: onEdit))
        }
        if let onDelete {
            items.append(HoverActionItem(
                systemImage: "trash", tint: Color.appError, label: deleteLabel, action: onDelete
            ))
        }
        return hoverActions(alignment: alignment, actionsWidth: actionsWidth, items: items)
    }

    /// Fully custom variant: any set of icon actions, revealed on hover.
    func hoverActions(
        alignment: Alignment = .trailing,
        actionsWidth: CGFloat = 72,
        items: [HoverActionItem]
    ) -> some View {
        modifier(HoverActionsModifier(
            alignment: alignment,
            actionsWidth: actionsWidth,
            items: items
        ))
    }
}

// MARK: - RowActionIcons

/// Icon-button cluster used by `.hoverActions(...)`.
struct RowActionIcons: View {
    let items: [HoverActionItem]

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            ForEach(items) { item in
                actionButton(
                    systemImage: item.systemImage,
                    tint: item.tint,
                    accessibilityLabel: item.label,
                    action: item.action
                )
            }
        }
    }

    private func actionButton(
        systemImage: String,
        tint: Color,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .imageScale(.small)
                .fontWeight(.regular)
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Color.appSurfaceContainerHigh.opacity(0.7))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
