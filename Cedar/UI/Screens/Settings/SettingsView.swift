import SwiftUI
import AppKit

// MARK: - SettingsView
// Content-area only. Sidebar + global "New Transaction" toolbar live in
// ContentView. Three stacked surface cards plus a quiet version footer:
//   1. Appearance — theme swatches
//   2. Display    — currency, week-start, default budget period
//   3. Data       — export / import / restore + destructive Reset All
//   • Footer     — single muted build line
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
                versionFooter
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
        Text("Settings")
            .font(.appHeadline)
            .foregroundStyle(Color.appOnSurface)
    }
}

// MARK: - Card chrome

private extension SettingsView {
    func sectionCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            Text(title)
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)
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
        sectionCard(title: "Appearance") {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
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

                settingsRow(
                    label: "Grain",
                    caption: "Adds a soft film texture to the canvas."
                ) {
                    GrainSlider(
                        value: Binding(
                            get: { preferences.grainIntensity },
                            set: { viewModel.setGrainIntensity($0) }
                        )
                    )
                }
            }
        }
    }
}

// MARK: - Display

private extension SettingsView {
    var displaySection: some View {
        sectionCard(title: "Formats & Periods") {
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

    // Visually one selected pill sitting in the same bright capsule track as
    // the SegmentedPillPicker rows below — the currencies list is too long
    // to fan out as segments, so the chevron carries the disclosure while
    // typography + tokens carry the family resemblance.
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
                Text(preferences.displayCurrency)
                    .appLabelStyle()
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .fontWeight(.thin)
            }
            .foregroundStyle(Color.appPrimary)
            .padding(.horizontal, AppSpacing.sm + AppSpacing.xs)
            .padding(.vertical, AppSpacing.xs + AppSpacing.xs)
            .background(Color.appSurfaceBright.opacity(0.8))
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - Data

private extension SettingsView {
    var dataSection: some View {
        sectionCard(title: "Data") {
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
                    PillButton(
                        icon: "trash",
                        label: "Reset All Data",
                        style: .destructive,
                        action: { showResetConfirm = true }
                    )
                }
                .padding(.top, AppSpacing.sm)
            }
        }
    }
}

// MARK: - Version footer

private extension SettingsView {
    var versionFooter: some View {
        HStack {
            Spacer()
            Text(appVersionLine)
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            Spacer()
        }
        .padding(.top, AppSpacing.sm)
    }

    var appVersionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "v\(version) (build \(build))"
    }
}

// MARK: - GrainSlider
// Continuous strength selector for the canvas grain. Capsule track + thumb
// to fit the same vocabulary as the SegmentedPillPicker sitting one row up
// — same bright-track silhouette, same primary-on-bright thumb.

private struct GrainSlider: View {
    @Binding var value: Double

    private let trackWidth: CGFloat = 160
    private let trackHeight: CGFloat = 20
    private let thumbDiameter: CGFloat = 14

    var body: some View {
        let range = GrainIntensity.max - GrainIntensity.min
        let normalized = range > 0 ? (value - GrainIntensity.min) / range : 0
        let usable = trackWidth - thumbDiameter
        let thumbX = usable * normalized

        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.appSurfaceBright.opacity(0.8))
                .frame(width: trackWidth, height: trackHeight)
            Circle()
                .fill(Color.appPrimary)
                .frame(width: thumbDiameter, height: thumbDiameter)
                .offset(x: thumbX)
        }
        .frame(width: trackWidth, height: trackHeight)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { gesture in
                    let raw = (gesture.location.x - thumbDiameter / 2) / usable
                    let clamped = min(max(raw, 0), 1)
                    value = GrainIntensity.min + Double(clamped) * range
                }
        )
    }
}

// MARK: - Preview

#Preview("SettingsView") {
    let db = try! AppDatabase.makeInMemory()
    let container = DependencyContainer(db: db)
    SettingsView(viewModel: SettingsViewModel(container: container))
        .frame(width: 900, height: 800)
}
