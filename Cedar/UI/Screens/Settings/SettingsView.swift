import SwiftUI
import AppKit

// MARK: - SettingsView
// Content-area only. Sidebar + global "New Transaction" toolbar live in
// ContentView. Four stacked surface cards:
//   1. Appearance — theme swatches
//   2. Display    — currency, week-start, default budget period
//   3. Data       — export / import / restore + destructive Reset All
//   4. About      — version + tagline
//
// All UI tokens via AppColors/AppFonts/AppSpacing — no literals.

struct SettingsView: View {

    @State private var viewModel: SettingsViewModel
    @Bindable private var preferences: AppPreferences
    private let themeManager: ThemeManager

    @State private var showResetConfirm = false
    @State private var showRestartNotice = false
    @State private var currencyPickerSelection: String = ""

    init(viewModel: SettingsViewModel) {
        _viewModel = State(initialValue: viewModel)
        self.preferences = viewModel.preferences
        self.themeManager = viewModel.themeManager
        _currencyPickerSelection = State(initialValue: viewModel.preferences.displayCurrency)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                headerSection
                appearanceSection
                displaySection
                dataSection
                aboutSection
            }
            .frame(maxWidth: 880, alignment: .leading)
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.lg)
        }
        .background(Color.appSurface)
        .alert("Reset all data?", isPresented: $showResetConfirm) {
            Button("Delete Everything", role: .destructive) {
                viewModel.resetAllData()
                if viewModel.resetCompleted {
                    showRestartNotice = true
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every account, transaction, category, and budget will be permanently removed. This cannot be undone.")
        }
        .alert("Restart Cedar to finish", isPresented: $showRestartNotice) {
            Button("OK") { NSApp.terminate(nil) }
        } message: {
            Text("Your data has been cleared. Cedar will quit so the next launch starts from a clean ledger.")
        }
    }
}

// MARK: - Header

private extension SettingsView {
    var headerSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("Settings")
                .font(.appHeadline)
                .foregroundStyle(Color.appOnSurface)
            Text("Tune the app to your taste.")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
        }
    }
}

// MARK: - Card chrome

private extension SettingsView {
    func sectionCard<Content: View>(
        eyebrow: String,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(eyebrow)
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                Text(title)
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimary)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        .background(Color.appSurfaceContainerLowest)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.xl))
    }

    func settingsRow<Trailing: View>(
        label: String,
        caption: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                if let caption {
                    Text(caption)
                        .appLabelStyle()
                        .foregroundStyle(Color.appOnSurfaceVariant)
                }
            }
            Spacer(minLength: AppSpacing.md)
            trailing()
        }
    }
}

// MARK: - Appearance

private extension SettingsView {
    var appearanceSection: some View {
        sectionCard(eyebrow: "Look & Feel", title: "Appearance") {
            // 3-column grid keeps the light row above the dark row at the
            // canonical 3-up layout — same silhouette as a single-row picker
            // but doubled. `Theme.all`'s ordering puts light themes first.
            let columns = [GridItem(.flexible(), spacing: AppSpacing.md),
                           GridItem(.flexible(), spacing: AppSpacing.md),
                           GridItem(.flexible(), spacing: AppSpacing.md)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: AppSpacing.md) {
                ForEach(Theme.all) { theme in
                    ThemeSwatch(
                        theme: theme,
                        isSelected: themeManager.current.id == theme.id,
                        action: { viewModel.selectTheme(theme) }
                    )
                }
            }
        }
    }
}

// MARK: - Display

private extension SettingsView {
    var displaySection: some View {
        sectionCard(eyebrow: "Display", title: "Formats & Periods") {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                settingsRow(
                    label: "Display currency",
                    caption: "Used for dashboard aggregates and totals."
                ) {
                    currencyMenu
                }
                settingsRow(
                    label: "Week starts on",
                    caption: "Anchors weekly budget windows."
                ) {
                    SegmentedPillPicker<WeekStart>(
                        segments: WeekStart.allCases.map { .init(label: $0.label, value: $0) },
                        selection: Binding(
                            get: { preferences.weekStartsOn },
                            set: { viewModel.setWeekStart($0) }
                        )
                    )
                }
                settingsRow(
                    label: "Default budget period",
                    caption: "Pre-selected when adding a new budget."
                ) {
                    SegmentedPillPicker<BudgetPeriod>(
                        segments: [
                            .init(label: "Weekly",  value: .weekly),
                            .init(label: "Monthly", value: .monthly),
                        ],
                        selection: Binding(
                            get: { preferences.defaultBudgetPeriod == .custom ? .monthly : preferences.defaultBudgetPeriod },
                            set: { viewModel.setDefaultBudgetPeriod($0) }
                        )
                    )
                }
            }
        }
    }

    var currencyMenu: some View {
        Menu {
            ForEach(AppPreferences.supportedCurrencies, id: \.code) { entry in
                Button {
                    viewModel.setDisplayCurrency(entry.code)
                } label: {
                    if preferences.displayCurrency == entry.code {
                        Label("\(entry.code) — \(entry.name)", systemImage: "checkmark")
                    } else {
                        Text("\(entry.code) — \(entry.name)")
                    }
                }
            }
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Text(currencyMenuLabel)
                    .font(.appBody)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.thin)
            }
            .foregroundStyle(Color.appOnSurfaceVariant)
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs + 1)
            .background(Capsule().fill(Color.appSurfaceContainerLow))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    var currencyMenuLabel: String {
        let code = preferences.displayCurrency
        let name = AppPreferences.supportedCurrencies.first(where: { $0.code == code })?.name ?? code
        return "\(code) — \(name)"
    }
}

// MARK: - Data

private extension SettingsView {
    var dataSection: some View {
        sectionCard(eyebrow: "Ledger", title: "Data") {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                HStack(spacing: AppSpacing.md) {
                    PillButton(
                        icon: "arrow.down.doc",
                        label: "Export CSV",
                        style: .secondary,
                        action: { viewModel.exportTransactionsCSV() }
                    )
                    PillButton(
                        icon: "arrow.up.doc",
                        label: "Import CSV",
                        style: .secondary,
                        action: { viewModel.importTransactionsCSV() }
                    )
                    PillButton(
                        icon: "arrow.counterclockwise",
                        label: "Restore Defaults",
                        style: .secondary,
                        action: { viewModel.restoreSystemCategories() }
                    )
                }

                if let message = viewModel.dataActionMessage {
                    HStack(spacing: AppSpacing.xs) {
                        Image(systemName: message.isError ? "exclamationmark.circle.fill" : "checkmark.circle")
                            .imageScale(.small)
                            .foregroundStyle(message.isError ? Color.appError : Color.appPrimary)
                        Text(message.text)
                            .font(.appBody)
                            .foregroundStyle(message.isError ? Color.appError : Color.appOnSurfaceVariant)
                    }
                }

                HStack {
                    Spacer()
                    Button("Reset all data") {
                        showResetConfirm = true
                    }
                    .font(.appBody)
                    .foregroundStyle(Color.appError)
                    .buttonStyle(.plain)
                }
                .padding(.top, AppSpacing.sm)
            }
        }
    }
}

// MARK: - About

private extension SettingsView {
    var aboutSection: some View {
        sectionCard(eyebrow: "About", title: "Cedar") {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("\(appVersionLine) · the living ledger")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Text("A quiet place for serious money. Local-first.")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
        }
    }

    var appVersionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "v\(version) (build \(build))"
    }
}

// MARK: - Preview

#Preview("SettingsView") {
    let db = try! AppDatabase.makeInMemory()
    let container = DependencyContainer(db: db)
    SettingsView(viewModel: SettingsViewModel(container: container))
        .frame(width: 900, height: 800)
}
