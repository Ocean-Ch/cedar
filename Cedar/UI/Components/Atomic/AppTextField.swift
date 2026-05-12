import SwiftUI

// MARK: - AppTextField
// Ledger-style input: no background fill, bottom-only border.
// Unfocused: 1pt outline-variant. Focused: 2pt primary.

struct AppTextField: View {
    let placeholder: String
    @Binding var text: String
    var isMultiline: Bool = false

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isMultiline {
                TextEditor(text: $text)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                    .focused($isFocused)
                    .frame(minHeight: 80)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty && !isFocused {
                            Text(placeholder)
                                .font(.appBody)
                                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.5))
                                .allowsHitTesting(false)
                                .padding(.leading, 5)
                                .padding(.top, 8)
                        }
                    }
            } else {
                TextField(placeholder, text: $text)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
            }

            // Bottom-only border
            Rectangle()
                .fill(isFocused ? Color.appPrimary : Color.appOutlineVariant)
                .frame(height: isFocused ? 2 : 1)
                .animation(.easeInOut(duration: 0.2), value: isFocused)
        }
        .padding(.vertical, AppSpacing.md)
    }
}

// MARK: - Preview

#Preview("AppTextField") {
    VStack(spacing: 0) {
        AppTextField(placeholder: "e.g. Hudson Coffee Roasters", text: .constant(""))
        AppTextField(placeholder: "Payee", text: .constant("Artisan Botany Supplies"))
        AppTextField(
            placeholder: "Add a personal note about this allocation...",
            text: .constant(""),
            isMultiline: true
        )
    }
    .padding(AppSpacing.xl)
    .background(Color.appSurface)
}
