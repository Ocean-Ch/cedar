import SwiftUI

// MARK: - HoverRevealActions
// Reusable hover-reveal pattern shared by TransactionRow, AccountCard, CategoryCard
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

// MARK: - Inner reveal modifier

private struct HoverActionsModifier: ViewModifier {
    @Environment(\.isHoverActive) private var isHovered

    let alignment: Alignment
    let actionsWidth: CGFloat
    let onEdit: (() -> Void)?
    let onDelete: (() -> Void)?
    let editLabel: String
    let deleteLabel: String

    private var hasActions: Bool { onEdit != nil || onDelete != nil }

    private var scaleAnchor: UnitPoint {
        alignment == .topTrailing ? .topTrailing : .trailing
    }

    func body(content: Content) -> some View {
        content
            .padding(.trailing, hasActions && isHovered ? actionsWidth : 0)
            .overlay(alignment: alignment) {
                if hasActions {
                    RowActionIcons(
                        onEdit: onEdit,
                        onDelete: onDelete,
                        editLabel: editLabel,
                        deleteLabel: deleteLabel
                    )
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
        modifier(HoverActionsModifier(
            alignment: alignment,
            actionsWidth: actionsWidth,
            onEdit: onEdit,
            onDelete: onDelete,
            editLabel: editLabel,
            deleteLabel: deleteLabel
        ))
    }
}

// MARK: - RowActionIcons

/// Pencil + trash cluster used by `.hoverActions(...)`. Each button is omitted
/// when its closure is nil.
struct RowActionIcons: View {
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var editLabel: String = "Edit"
    var deleteLabel: String = "Delete"

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            if let onEdit {
                actionButton(
                    systemImage: "pencil",
                    tint: Color.appOnSurfaceVariant,
                    accessibilityLabel: editLabel,
                    action: onEdit
                )
            }
            if let onDelete {
                actionButton(
                    systemImage: "trash",
                    tint: Color.appError,
                    accessibilityLabel: deleteLabel,
                    action: onDelete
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
