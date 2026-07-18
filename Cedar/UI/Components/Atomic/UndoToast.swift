import SwiftUI

// MARK: - UndoToast
// Transient bottom-anchored capsule confirming a just-taken action, with a
// single undo affordance. Quiet by design: it floats over content without
// blocking it and dismisses itself after a few seconds. Present it inside an
// `overlay(alignment: .bottom)` behind an `if let`, and re-`.id(...)` it per
// event so the auto-dismiss timer restarts when a new action replaces the
// notice.

struct UndoToast: View {
    let message: String
    var actionLabel: String = "Undo"
    let onAction: () -> Void
    /// Called when the auto-dismiss window lapses — the owner clears the state
    /// that presents the toast (undoing is no longer offered).
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Text(message)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .lineLimit(1)

            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.5))
                .frame(width: 1, height: 14)

            Button(action: onAction) {
                Text(actionLabel)
                    .appLabelStyle()
                    .foregroundStyle(Color.appPrimary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm)
        .background(Color.appSurfaceContainerHigh, in: Capsule())
        .overlay {
            Capsule()
                .stroke(Color.appOutlineVariant.opacity(0.5), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)
        .task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            onDismiss()
        }
    }
}

// MARK: - Preview

#Preview("UndoToast") {
    ZStack(alignment: .bottom) {
        Color.appSurfaceContainerLowest
        UndoToast(message: "Removed from Housing", onAction: {}, onDismiss: {})
            .padding(.bottom, AppSpacing.lg)
    }
    .frame(width: 480, height: 160)
}
