import SwiftUI

// MARK: - FormField
// A softly filled field with the label sitting *inside* it, on top of the
// value — tone, not a border, marks the field. The single field vocabulary across every modal form sheet — text
// inputs, dropdown triggers, and date/popover triggers all wear this same
// silhouette so a form reads as one coherent surface.
//
// `isInteractive` switches the inner content alignment so menu / popover
// triggers expand to fill the pill (making the whole row clickable when
// wrapped in a Button).

struct FormField<Content: View>: View {
    let label: String
    var isInteractive: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: AppRadius.xl).fill(Color.appSurfaceContainerLow))
    }
}

// MARK: - Preview

#Preview("FormField") {
    @Previewable @State var name: String = ""
    VStack(spacing: AppSpacing.md) {
        FormField(label: "Account Name") {
            TextField("e.g. Personal Checking", text: $name)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
                .textFieldStyle(.plain)
        }
        FormField(label: "Currency", isInteractive: true) {
            HStack(spacing: AppSpacing.sm) {
                Text("USD — Dollar")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        }
    }
    .padding(AppSpacing.xl)
    .frame(width: 420)
    .background(Color.appSurfaceContainerLowest)
}
