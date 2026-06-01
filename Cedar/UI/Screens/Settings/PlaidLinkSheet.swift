import SwiftUI

// MARK: - PlaidLinkSheet
// Hosts the PlaidLinkWebView inside the same modal vocabulary the rest of
// the Settings flow uses. The web view is the primary content and grows
// to fill the available area; we only add a thin header so the user can
// abort the flow if their bank's OAuth redirect stalls.

struct PlaidLinkSheet: View {

    let linkToken: String
    let onSuccess: (PlaidLinkResult) -> Void
    let onExit: (PlaidLinkExitInfo) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            PlaidLinkWebView(
                linkToken: linkToken,
                onSuccess: { result in
                    onSuccess(result)
                    dismiss()
                },
                onExit: { info in
                    onExit(info)
                    dismiss()
                }
            )
            .frame(minWidth: 480, minHeight: 600)
        }
        .frame(minWidth: 480, idealWidth: 520, minHeight: 640, idealHeight: 720)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Connect Bank")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)
            Spacer()
            Button {
                onExit(PlaidLinkExitInfo(errorCode: nil, errorMessage: nil))
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .imageScale(.medium)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .overlay(
            Rectangle()
                .fill(Color.appOutlineVariant.opacity(0.4))
                .frame(height: 1),
            alignment: .bottom
        )
    }
}
