import SwiftUI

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
    @State private var showDuplicateReview = false
    @State private var expandedConnections: Set<UUID> = []

    init(viewModel: SettingsViewModel) {
        _viewModel = State(initialValue: viewModel)
        self.preferences = viewModel.preferences
        self.themeManager = viewModel.themeManager
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                // On iPhone the navigation bar carries the "Settings" title.
                #if os(macOS)
                headerSection
                #endif
                appearanceSection
                displaySection
                bankSyncSection
                dataSection
                versionFooter
            }
            .frame(maxWidth: 880, alignment: .leading)
            #if os(iOS)
            .padding(.horizontal, AppSpacing.md + AppSpacing.xs)
            .padding(.vertical, AppSpacing.sm)
            #else
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.lg)
            #endif
        }
        .background(Color.appSurface)
        // The floating-picker host must wrap the ScrollView as a *fixed-frame
        // ancestor*, not sit on the ScrollView itself. Hosted on the ScrollView
        // directly, a trigger's `.bounds` anchor resolves in the scrolling
        // *content* space, so the panel lands at the content-Y and detaches
        // vertically by the scroll offset (the currency-dropdown bug). Reading
        // the anchor from a pane-filling ancestor resolves it in viewport space
        // — the same structure FormSheet uses for its modal pickers.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .floatingPickerOverlayHost()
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
        // macOS quits so the next launch starts clean; iOS apps can't quit
        // themselves, and don't need to — every screen reloads on appear, so
        // the cleared ledger shows the moment the user leaves Settings.
        #if os(macOS)
        .alert("Restart Cedar to finish", isPresented: $showRestartNotice) {
            Button("OK") { Platform.quit() }
        } message: {
            Text("Your data has been cleared. Cedar will quit so the next launch starts from a clean ledger.")
        }
        #else
        .alert("Data cleared", isPresented: $showRestartNotice) {
            Button("OK") {}
        } message: {
            Text("Every account, transaction, category, and budget has been removed. Cedar now starts from a clean ledger.")
        }
        #endif
        // Credentials/Link/mapping sheets + disconnect/unlink alerts, hosted
        // by the shared modifier so Accounts can drive the same coordinator.
        .bankSyncFlow(coordinator: viewModel.bankSync)
        .onAppear { viewModel.loadDuplicateImports() }
        .sheet(isPresented: $showDuplicateReview) { duplicateReviewSheet }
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
        #if os(iOS)
        .padding(AppSpacing.md)
        #else
        .padding(AppSpacing.lg)
        #endif
        // Background painted as a rounded rect rather than via .clipShape so
        // floating dropdowns hosted inside the card (e.g. the currency
        // picker) can extend below the card edge.
        .background(RoundedRectangle(cornerRadius: AppRadius.xl).fill(Color.appSurfaceContainerLowest))
    }

    func settingsRow<Trailing: View>(
        label: String,
        caption: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        // Desktop: label leading, control trailing on one line. Phone: the
        // control sits under the label at full width — beside it, a segmented
        // pill wraps its words letter by letter.
        #if os(iOS)
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                if let caption {
                    Text(caption)
                        .font(.appLabel)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            trailing()
        }
        #else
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
        #endif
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
                #if os(iOS)
                let columns = [GridItem(.flexible(), spacing: AppSpacing.md),
                               GridItem(.flexible(), spacing: AppSpacing.md)]
                #else
                let columns = [GridItem(.flexible(), spacing: AppSpacing.md),
                               GridItem(.flexible(), spacing: AppSpacing.md),
                               GridItem(.flexible(), spacing: AppSpacing.md)]
                #endif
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
                    caption: "The currency other currencies are converted into for rollups."
                ) {
                    currencyMenu
                }
                settingsRow(
                    label: "Currency totals",
                    caption: "Convert mixed-currency totals into one figure, or break them out per currency."
                ) {
                    SegmentedPillPicker<CurrencyAggregationMode>(
                        segments: CurrencyAggregationMode.allCases.map { .init(label: $0.label, value: $0) },
                        selection: Binding(
                            get: { preferences.currencyAggregationMode },
                            set: { viewModel.setCurrencyAggregationMode($0) }
                        )
                    )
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
                settingsRow(
                    label: "Internal transfers",
                    caption: "Count transfers between your own accounts in inflow and outflow totals."
                ) {
                    SegmentedPillPicker<Bool>(
                        segments: [
                            .init(label: "Exclude", value: false),
                            .init(label: "Include", value: true),
                        ],
                        selection: Binding(
                            get: { preferences.includeTransfersInFlows },
                            set: { viewModel.setIncludeTransfersInFlows($0) }
                        )
                    )
                }
            }
        }
    }

    // Bespoke dropdown — same panel vocabulary as the SearchableSinglePicker
    // used by the account modals, just hung off a compact capsule pill
    // appropriate for a row-aligned settings control.
    var currencyMenu: some View {
        InlineDropdownPicker(
            items: AppPreferences.supportedCurrencies.map(\.code),
            selection: Binding(
                get: { preferences.displayCurrency },
                set: { viewModel.setDisplayCurrency($0) }
            ),
            id: \.self,
            display: { $0 }
        )
    }
}

// MARK: - Bank Sync

private extension SettingsView {
    var bankSyncSection: some View {
        sectionCard(title: "Bank Sync") {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                if viewModel.bankSync.connections.isEmpty {
                    bankSyncEmptyState
                } else {
                    ForEach(viewModel.bankSync.connections) { connection in
                        bankSyncRow(connection)
                            .padding(.vertical, AppSpacing.xs)
                        if connection.id != viewModel.bankSync.connections.last?.id {
                            Divider().overlay(Color.appOutlineVariant.opacity(0.3))
                        }
                    }
                    HStack {
                        Spacer()
                        PillButton(
                            label: "Connect Another Institution",
                            style: .secondary,
                            action: { viewModel.bankSync.startConnectAnother() }
                        )
                    }
                    .padding(.top, AppSpacing.sm)
                }

                oauthSetupHint

                if !viewModel.bankSync.orphanedTokenTags.isEmpty {
                    recoverableConnectionsSection
                }

                if let error = viewModel.bankSync.errorMessage,
                   !error.isEmpty,
                   viewModel.bankSync.phase == .idle
                {
                    HStack(alignment: .top, spacing: AppSpacing.xs) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .imageScale(.small)
                            .foregroundStyle(Color.appError)
                        VStack(alignment: .leading, spacing: AppSpacing.sm) {
                            Text(error)
                                .font(.appBody)
                                .foregroundStyle(Color.appError)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    /// Quiet, always-present pointer to the Plaid setup guide so first-time users
    /// find the account + API-key steps before they hit a connect error.
    var oauthSetupHint: some View {
        Button(action: { viewModel.bankSync.showPlaidSetup() }) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "info.circle")
                    .imageScale(.small)
                Text("New to Plaid? See setup guide")
                    .font(.appBody)
            }
            .foregroundStyle(Color.appOnSurfaceVariant)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var bankSyncEmptyState: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Set up automatic transaction import using your own Plaid developer account. No subscription required.")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                PillButton(
                    icon: nil,
                    label: "Set Up Bank Sync",
                    style: .secondary,
                    size: .large,
                    action: { viewModel.bankSync.startFirstTimeSetup() }
                )
                Spacer()
                if viewModel.bankSync.phase == .requestingLinkToken {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    /// Surfaces Keychain access tokens that lost their `plaid_connection` row.
    /// Restore rebuilds the row from the surviving token (no new Plaid Link,
    /// no extra slot); Forget removes a dead / wrong-environment token.
    var recoverableConnectionsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Divider().overlay(Color.appOutlineVariant.opacity(0.3))
            Text("Recover a previous connection")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
            Text("These banks still have a saved access token but lost their sync record. Restore reuses the existing Plaid connection — no new login, no extra Plaid slot.")
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(viewModel.bankSync.orphanedTokenTags, id: \.self) { tag in
                HStack(spacing: AppSpacing.sm) {
                    Image(systemName: "clock.arrow.circlepath")
                        .imageScale(.small)
                        .foregroundStyle(Color.appOnSurfaceVariant)
                    Text("Previous connection \(shortConnectionLabel(tag))")
                        .font(.appBody)
                        .foregroundStyle(Color.appOnSurface)
                    Spacer(minLength: AppSpacing.md)
                    if viewModel.bankSync.recoveringTokenTags.contains(tag) {
                        ProgressView().controlSize(.small)
                    } else {
                        PillButton(icon: "arrow.clockwise", label: "Restore", style: .secondary) {
                            viewModel.bankSync.recoverConnection(keychainTag: tag)
                        }
                        PillButton(icon: nil, label: "Forget", style: .destructive) {
                            viewModel.bankSync.forgetOrphanedToken(keychainTag: tag)
                        }
                        .fixedSize()
                    }
                }
                .padding(.vertical, AppSpacing.xs)
            }
        }
        .padding(.top, AppSpacing.sm)
    }

    func shortConnectionLabel(_ tag: String) -> String {
        guard let id = PlaidKeychainService.connectionID(fromTag: tag) else { return "" }
        return "••\(id.uuidString.prefix(4))"
    }

    func bankSyncRow(_ connection: PlaidConnection) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.sm) {
                statusDot(for: connection.syncStatus)
                Text(connection.institutionName)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Spacer()
                if isSyncing(connection) {
                    ProgressView().controlSize(.small)
                }
            }
            Text(secondaryLine(for: connection))
                .appLabelStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
            HStack(spacing: AppSpacing.sm) {
                PillButton(icon: nil, label: "Sync Now", style: .secondary) {
                    viewModel.bankSync.syncNow(connection: connection)
                }
                .disabled(isSyncing(connection))

                PillButton(icon: nil, label: "Reconcile Balances", style: .secondary) {
                    viewModel.bankSync.reconcileBalances(connection: connection)
                }
                .disabled(isSyncing(connection))

                // Always available — even a connection whose accounts are all
                // unlinked needs a way in to "Check for new accounts" and relink.
                PillButton(
                    icon: expandedConnections.contains(connection.id) ? "chevron.up" : "chevron.down",
                    label: "Manage Accounts",
                    style: .secondary
                ) {
                    toggleExpanded(connection.id)
                }

                // Destructive action sits apart from the safe ones.
                Spacer(minLength: AppSpacing.md)

                PillButton(icon: nil, label: "Disconnect", style: .destructive) {
                    viewModel.bankSync.requestDisconnect(connection)
                }
            }
            .padding(.top, AppSpacing.xs)

            if expandedConnections.contains(connection.id) {
                manageAccountsSection(connection)
            }
        }
    }

    /// One band of actions on the desktop; on the phone the pills wrap
    /// onto as many lines as they need rather than crushing each other.
    @ViewBuilder
    func bankActionRow(_ connection: PlaidConnection) -> some View {
        #if os(iOS)
        WrapLayout(spacing: AppSpacing.sm) {
            bankActionPills(connection)
        }
        #else
        HStack(spacing: AppSpacing.sm) {
            bankActionPills(connection)
        }
        #endif
    }

    @ViewBuilder
    func bankActionPills(_ connection: PlaidConnection) -> some View {
        PillButton(icon: nil, label: "Sync Now", style: .secondary) {
            viewModel.bankSync.syncNow(connection: connection)
        }
        .disabled(isSyncing(connection))
        PillButton(icon: nil, label: "Reconcile Balances", style: .secondary) {
            viewModel.bankSync.reconcileBalances(connection: connection)
        }
        .disabled(isSyncing(connection))
        // Always available — even a connection whose accounts are all
        // unlinked needs a way in to "Check for new accounts" and relink.
        PillButton(
            icon: expandedConnections.contains(connection.id) ? "chevron.up" : "chevron.down",
            label: "Manage Accounts",
            style: .secondary
        ) {
            toggleExpanded(connection.id)
        }
        // Destructive action sits apart from the safe ones.
        #if os(macOS)
        Spacer(minLength: AppSpacing.md)
        #endif
        PillButton(icon: nil, label: "Disconnect", style: .destructive) {
            viewModel.bankSync.requestDisconnect(connection)
        }
    }

    /// Manage Accounts disclosure: Linked accounts (Unlink) above, Available
    /// accounts (Link) below, with an on-demand "Check for new accounts"
    /// fetch in between. Available rows are institution accounts with no
    /// current link — newly opened, or previously unlinked.
    func manageAccountsSection(_ connection: PlaidConnection) -> some View {
        let linked = viewModel.bankSync.linkedAccountsByConnection[connection.id] ?? []
        let available = viewModel.bankSync.availableAccountsByConnection[connection.id]
        let isChecking = viewModel.bankSync.checkingForNewAccounts.contains(connection.id)
        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            if !linked.isEmpty {
                manageSubheading("Linked")
                linkedAccountsList(linked)
            }

            manageSubheading("Available")
            if let available, !available.isEmpty {
                availableAccountsList(connection, available)
            } else {
                Text(availablePlaceholder(checked: available != nil, isChecking: isChecking))
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(.leading, AppSpacing.md)
            }

            HStack(spacing: AppSpacing.sm) {
                PillButton(icon: "arrow.triangle.2.circlepath", label: "Check for new accounts", style: .secondary) {
                    viewModel.bankSync.checkForNewAccounts(connection: connection)
                }
                .disabled(isChecking)
                if isChecking { ProgressView().controlSize(.small) }
                Spacer()
            }
            .padding(.leading, AppSpacing.md)
            .padding(.top, AppSpacing.xs)
        }
        .padding(.top, AppSpacing.xs)
    }

    func manageSubheading(_ text: String) -> some View {
        Text(text)
            .appLabelStyle()
            .foregroundStyle(Color.appPrimary.opacity(0.8))
            .padding(.leading, AppSpacing.md)
            .padding(.top, AppSpacing.xs)
    }

    func availablePlaceholder(checked: Bool, isChecking: Bool) -> String {
        if isChecking { return "Checking…" }
        if checked { return "No unlinked accounts at this institution." }
        return "Tap below to look for accounts not yet linked to Cedar."
    }

    func availableAccountsList(_ connection: PlaidConnection, _ accounts: [PlaidAccount]) -> some View {
        VStack(spacing: 0) {
            ForEach(accounts, id: \.account_id) { acct in
                HStack(spacing: AppSpacing.md) {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Text(acct.name)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                        Text(availableDetail(acct))
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                    Spacer(minLength: AppSpacing.md)
                    PillButton(icon: "link", label: "Link", style: .secondary) {
                        viewModel.bankSync.linkAvailableAccount(connection: connection, plaidAccount: acct)
                    }
                    .fixedSize()
                }
                .padding(.vertical, AppSpacing.sm)

                if acct.account_id != accounts.last?.account_id {
                    Divider().overlay(Color.appOutlineVariant.opacity(0.25))
                }
            }
        }
        .padding(.leading, AppSpacing.md)
    }

    func availableDetail(_ acct: PlaidAccount) -> String {
        let subtype = (acct.subtype ?? acct.type).replacingOccurrences(of: "_", with: " ")
        let pieces = [subtype.isEmpty ? nil : subtype.capitalized,
                      acct.mask.map { "•••• \($0)" }]
            .compactMap { $0 }
        return pieces.joined(separator: " · ")
    }

    func linkedAccountsList(_ rows: [BankSyncCoordinator.LinkedAccountRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                HStack(spacing: AppSpacing.md) {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Text(row.plaidAccountName)
                            .font(.appBody)
                            .foregroundStyle(Color.appOnSurface)
                        Text("\(row.detail) → \(row.cedarAccountName)")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                    }
                    Spacer(minLength: AppSpacing.md)
                    PillButton(icon: nil, label: "Unlink", style: .destructive) {
                        viewModel.bankSync.requestUnlink(row)
                    }
                    .fixedSize()
                }
                .padding(.vertical, AppSpacing.sm)

                if row.id != rows.last?.id {
                    Divider().overlay(Color.appOutlineVariant.opacity(0.25))
                }
            }
        }
        .padding(.leading, AppSpacing.md)
        .padding(.top, AppSpacing.xs)
    }

    func toggleExpanded(_ id: UUID) {
        if expandedConnections.contains(id) {
            expandedConnections.remove(id)
        } else {
            expandedConnections.insert(id)
        }
    }

    func statusDot(for status: PlaidSyncStatus) -> some View {
        let color: Color = {
            switch status {
            case .idle: return Color.appPrimary
            case .syncing: return Color.appPrimary.opacity(0.6)
            case .error: return Color.appError
            }
        }()
        return Circle()
            .fill(color)
            .frame(width: 8, height: 8)
    }

    func isSyncing(_ connection: PlaidConnection) -> Bool {
        if connection.syncStatus == .syncing { return true }
        if case .syncing(let id) = viewModel.bankSync.phase, id == connection.id { return true }
        return false
    }

    func secondaryLine(for connection: PlaidConnection) -> String {
        if connection.syncStatus == .error, let message = connection.lastErrorMessage {
            return message
        }
        if let last = connection.lastSyncedAt {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            return "Last synced \(formatter.localizedString(for: last, relativeTo: Date()))"
        }
        return "Not synced yet"
    }
}

// MARK: - Data

private extension SettingsView {
    var dataSection: some View {
        sectionCard(title: "Data") {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                WrapLayout(spacing: AppSpacing.md) {
                    // CSV round-trips ride on NSSave/NSOpenPanel today, so the
                    // buttons are macOS-only rather than shipping controls that
                    // can only fail. iOS follow-up: .fileExporter/.fileImporter
                    // (see docs/ios-migration.md).
                    #if os(macOS)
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
                    #endif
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

                if !viewModel.duplicateRows.isEmpty {
                    duplicateImportsRow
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

// MARK: - Duplicate imports review

private extension SettingsView {
    /// Inline notice in the Data section when cross-sync duplicate imports exist.
    var duplicateImportsRow: some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "doc.on.doc")
                .imageScale(.small)
                .foregroundStyle(Color.appOnSurfaceVariant)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(viewModel.duplicateRows.count) duplicate import\(viewModel.duplicateRows.count == 1 ? "" : "s") found")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurface)
                Text("Re-syncs re-imported the same bank transactions.")
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }
            Spacer(minLength: AppSpacing.sm)
            PillButton(icon: "checklist", label: "Review & Remove", style: .secondary) {
                showDuplicateReview = true
            }
        }
        .padding(AppSpacing.md)
        .background(Color.appSurfaceContainerLow)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.lg))
    }

    /// Modal listing every duplicate row that will be removed, keeping one copy
    /// of each. Deletion is destructive and irreversible.
    var duplicateReviewSheet: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("Remove duplicate imports")
                    .font(.appHeadlineSm)
                    .foregroundStyle(Color.appPrimary)
                Text("These rows were imported more than once across syncs. Removing them keeps one copy of each and corrects your balances. This can't be undone.")
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
            }

            ScrollView {
                VStack(spacing: AppSpacing.xs) {
                    ForEach(viewModel.duplicateRows) { row in
                        HStack(spacing: AppSpacing.sm) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.merchant)
                                    .font(.appBody)
                                    .foregroundStyle(Color.appOnSurface)
                                    .lineLimit(1)
                                Text("\(row.accountName) · \(row.date.formatted(.dateTime.month(.abbreviated).day()))")
                                    .appLabelStyle()
                                    .foregroundStyle(Color.appOnSurfaceVariant)
                            }
                            Spacer(minLength: AppSpacing.sm)
                            Text(formattedRowAmount(row))
                                .font(.appBody)
                                .monospacedDigit()
                                .foregroundStyle(Color.appOnSurface)
                        }
                        .padding(.vertical, AppSpacing.xs)
                    }
                }
            }
            .frame(maxHeight: 260)

            HStack(spacing: AppSpacing.sm) {
                Spacer()
                PillButton(icon: nil, label: "Cancel", style: .secondary) {
                    showDuplicateReview = false
                }
                PillButton(icon: "trash", label: "Remove \(viewModel.duplicateRows.count)", style: .destructive) {
                    viewModel.removeDuplicateImports()
                    showDuplicateReview = false
                }
            }
        }
        .padding(AppSpacing.xl)
        .frame(width: 460)
        .background(Color.appSurface)
    }

    func formattedRowAmount(_ row: FindDuplicateImportsUseCase.DuplicateRow) -> String {
        NSDecimalNumber(decimal: row.amount).doubleValue
            .formatted(.currency(code: row.currency))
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
