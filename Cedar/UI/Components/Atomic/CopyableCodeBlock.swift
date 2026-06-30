import SwiftUI
import AppKit

// MARK: - CopyableCodeBlock
// A monospace value rendered in a bordered surface with a one-tap copy
// affordance. Used wherever the user must transcribe a technical string
// elsewhere verbatim (e.g. the Plaid OAuth redirect URI into their dashboard).
//
// The whole row is the copy target so a misfire on the small icon never costs
// the user; tapping flips the trailing control to a brief "Copied" confirmation
// before settling back.

struct CopyableCodeBlock: View {

    let value: String
    /// Optional caption shown above the block (e.g. "Redirect URI").
    var label: String? = nil

    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            if let label {
                Text(label)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            Button(action: copy) {
                HStack(spacing: AppSpacing.md) {
                    Text(value)
                        .font(.appCode)
                        .foregroundStyle(Color.appOnSurface)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    copyControl
                }
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .fill(Color.appSurfaceContainerHigh)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppRadius.lg)
                        .stroke(Color.appOutlineVariant.opacity(0.5), lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy to clipboard")
        }
    }

    private var copyControl: some View {
        HStack(spacing: AppSpacing.xs) {
            Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                .imageScale(.small)
            Text(didCopy ? "Copied" : "Copy")
                .appLabelStyle()
        }
        .foregroundStyle(didCopy ? Color.appPrimary : Color.appOnSurfaceVariant)
        .animation(.easeInOut(duration: 0.15), value: didCopy)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        didCopy = true
        // Settle back so the control invites a second copy if the user needs it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            didCopy = false
        }
    }
}

// MARK: - Preview

#Preview("CopyableCodeBlock") {
    VStack(alignment: .leading, spacing: AppSpacing.lg) {
        CopyableCodeBlock(
            value: "https://cdn.plaid.com/link/v2/stable/link.html",
            label: "Redirect URI"
        )
        CopyableCodeBlock(value: "ins_109511")
    }
    .padding(AppSpacing.xl)
    .frame(width: 460)
    .background(Color.appSurfaceContainerLowest)
}
