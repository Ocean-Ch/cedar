import SwiftUI

// MARK: - RulesView
// Management sheet for categorization rules, presented from the Categories
// screen. Rules run top-to-bottom on every new transaction (drag to reorder);
// the editor opens as a nested sheet. Deliberately a sheet rather than a
// sidebar destination — rules are part of the categorization taxonomy, not a
// sixth core surface.

struct RulesView: View {
    @State private var viewModel: RulesViewModel
    @State private var editorViewModel: RuleEditorViewModel?

    @Environment(\.dismiss) private var dismiss

    init(viewModel: RulesViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
            footer
        }
        .frame(minWidth: 680, idealWidth: 720, minHeight: 520, idealHeight: 600)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        .onAppear { viewModel.load() }
        .sheet(item: $editorViewModel, onDismiss: { viewModel.editorDidClose() }) { editor in
            RuleEditorView(viewModel: editor)
        }
    }
}

// MARK: - Header

private extension RulesView {
    var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Rules")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appOnSurface)
                Text("Run in order on every new transaction. A rule's category is trusted — it skips review.")
                    .appCaptionStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            Spacer()

            PillButton(label: "New Rule", style: .secondary) {
                editorViewModel = viewModel.makeCreateEditor()
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .imageScale(.medium)
                    .fontWeight(.thin)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, AppSpacing.xl)
        .padding(.top, AppSpacing.lg)
        .padding(.bottom, AppSpacing.md)
    }
}

// MARK: - Content

private extension RulesView {
    @ViewBuilder
    var content: some View {
        if viewModel.rules.isEmpty {
            emptyState
        } else {
            List {
                ForEach(viewModel.rules) { rule in
                    ruleRow(rule)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(
                            top: AppSpacing.xs, leading: AppSpacing.xl,
                            bottom: AppSpacing.xs, trailing: AppSpacing.xl))
                }
                .onMove { source, destination in
                    viewModel.move(fromOffsets: source, toOffset: destination)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    var emptyState: some View {
        VStack(spacing: AppSpacing.sm) {
            Text("No rules yet.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
            Text("Create one here, or right-click any transaction and choose “Always categorize like this…”.")
                .appCaptionStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.xl)
    }

    func ruleRow(_ rule: Rule) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "line.3.horizontal")
                .imageScale(.small)
                .fontWeight(.thin)
                .foregroundStyle(Color.appOnSurfaceVariant.opacity(0.6))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: AppSpacing.sm) {
                    Text(rule.name)
                        .font(.appBody)
                        .foregroundStyle(rule.isActive ? Color.appOnSurface : Color.appOnSurfaceVariant)
                        .lineLimit(1)
                    if viewModel.isBroken(rule) {
                        brokenBadge
                    }
                }
                Text(viewModel.summary(for: rule))
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .lineLimit(1)
            }

            Spacer(minLength: AppSpacing.sm)

            Toggle("", isOn: Binding(
                get: { rule.isActive },
                set: { viewModel.setActive(rule.id, $0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .help(rule.isActive ? "Rule is active" : "Rule is off")
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.md)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
        .contentShape(Rectangle())
        .onTapGesture {
            editorViewModel = viewModel.makeEditEditor(for: rule)
        }
        .contextMenu {
            Button {
                editorViewModel = viewModel.makeEditEditor(for: rule)
            } label: {
                Label("Edit Rule…", systemImage: "pencil")
            }
            Button(role: .destructive) {
                viewModel.deleteRule(rule.id)
            } label: {
                Label("Delete Rule", systemImage: "trash")
            }
        }
    }

    /// The action targets a category or tag that has been deleted. The rule
    /// was deactivated when that happened; the user retargets it in the
    /// editor or deletes it here.
    var brokenBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 9, weight: .regular))
            Text("Target deleted")
                .appLabelStyle()
        }
        .foregroundStyle(Color.appError)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .overlay {
            Capsule()
                .stroke(Color.appError.opacity(0.5), lineWidth: 1)
        }
    }
}

// MARK: - Footer

private extension RulesView {
    @ViewBuilder
    var footer: some View {
        if viewModel.lastApplyMessage != nil || viewModel.errorMessage != nil {
            HStack(spacing: AppSpacing.xs) {
                if let error = viewModel.errorMessage {
                    Image(systemName: "exclamationmark.circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(Color.appError)
                    Text(error)
                        .font(.appBody)
                        .foregroundStyle(Color.appError)
                } else if let message = viewModel.lastApplyMessage {
                    Image(systemName: "checkmark.circle")
                        .imageScale(.small)
                        .foregroundStyle(Color.appPrimary)
                    Text(message)
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
                Spacer()
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.md)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.appOutlineVariant.opacity(0.3))
                    .frame(height: 1)
            }
        }
    }
}

// MARK: - Preview

#Preview("RulesView") {
    RulesView(viewModel: .preview)
        .frame(width: 720, height: 600)
}
