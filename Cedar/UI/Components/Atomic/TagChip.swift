import SwiftUI

// MARK: - TagChip
// Small pill for transaction identifiers/tags.
// Background: surfaceContainerHigh. Text: onSurfaceVariant, label style.
// Optional onRemove shows a "×" dismiss button.

struct TagChip: View {
    let label: String
    var onRemove: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)

            if let onRemove {
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "xmark")
                        .imageScale(.small)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, AppSpacing.sm)
        .padding(.vertical, AppSpacing.xs)
        .background(Color.appSurfaceContainerHigh)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.full))
    }
}

// MARK: - Preview

#Preview("TagChip") {
    HStack(spacing: AppSpacing.sm) {
        TagChip(label: "Groceries")
        TagChip(label: "Recurring", onRemove: {})
        TagChip(label: "Deductible", onRemove: {})
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}
