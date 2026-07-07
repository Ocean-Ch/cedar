import SwiftUI

// MARK: - MonthNavigatorOption
// One entry in the month "jump" menu — an anchor date plus its display label.

struct MonthNavigatorOption: Identifiable {
    /// Month-start anchor; doubles as the identity.
    let id: Date
    let label: String
    var date: Date { id }
}

// MARK: - MonthNavigator
// A `‹ July 2026 ›` stepper for browsing a value one month at a time. Chevrons
// step ±1 month (disabled at the ends); the center label opens a menu to jump
// directly to any available month. Dumb + reusable — all clamping/bounds live
// with the caller. Speaks the same capsule/menu vocabulary as the Categories
// sort menu so it sits naturally alongside it.

struct MonthNavigator: View {
    /// Long label for the current month, e.g. "July 2026".
    let monthLabel: String
    /// Menu entries, newest first. When one or fewer, the jump menu is inert.
    var options: [MonthNavigatorOption] = []
    let canGoPrevious: Bool
    let canGoNext: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    var onSelect: (Date) -> Void = { _ in }

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            chevron("chevron.left", enabled: canGoPrevious, action: onPrevious)
            monthMenu
            chevron("chevron.right", enabled: canGoNext, action: onNext)
        }
        .padding(.horizontal, AppSpacing.xs)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.appSurfaceContainerLow))
    }

    private func chevron(_ system: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .imageScale(.small)
                .fontWeight(.regular)
                .foregroundStyle(enabled ? Color.appOnSurface : Color.appOnSurfaceVariant.opacity(0.35))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var monthMenu: some View {
        Menu {
            ForEach(options) { option in
                Button(option.label) { onSelect(option.date) }
            }
        } label: {
            Text(monthLabel)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .monospacedDigit()
                // Fixed width keeps the chevrons from shifting as month names
                // change length (May vs. September).
                .frame(minWidth: 116)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(options.count <= 1)
    }
}

// MARK: - Preview

#Preview("MonthNavigator") {
    VStack(spacing: AppSpacing.lg) {
        MonthNavigator(
            monthLabel: "July 2026",
            options: [
                .init(id: Date(), label: "July 2026"),
                .init(id: Date().addingTimeInterval(-2_600_000), label: "June 2026"),
            ],
            canGoPrevious: true,
            canGoNext: false,
            onPrevious: {},
            onNext: {}
        )
        MonthNavigator(
            monthLabel: "September 2026",
            canGoPrevious: false,
            canGoNext: true,
            onPrevious: {},
            onNext: {}
        )
    }
    .padding()
    .background(Color.appSurface)
}
