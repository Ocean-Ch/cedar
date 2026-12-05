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
    @State private var showSyncActionGuide = false
    @State private var pendingReconcile: PlaidConnection?
    @State private var pendingReimport: PlaidConnection?
    @State private var showAdoptSyncedLedger = false

    init(viewModel: SettingsViewModel) {
        _viewModel = State(initialValue: viewModel)
        self.preferences = viewModel.preferences
        self.themeManager = viewModel.themeManager
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    // On iPhone the navigation bar carries the "Settings" title.
                    #if os(macOS)
                    headerSection
                    #endif
                    appearanceSection.id("appearance")
                    displaySection.id("display")
                    bankSyncSection.id("bankSync")
                    syncSection.id("sync")
                    dataSection.id("data")
                    versionFooter
                }
                .frame(maxWidth: 880, alignment: .leading)
                #if os(macOS)
                // Narrower than other pages (it's a form), but it starts at the
                // same left edge — centring it made the page jump on switching.
                .frame(maxWidth: AppSpacing.pageMaxWidth, alignment: .leading)
                #endif
                #if os(iOS)
                .padding(.horizontal, AppSpacing.md + AppSpacing.xs)
                .padding(.vertical, AppSpacing.sm)
                #else
                .padding(.horizontal, AppSpacing.xl)
                .padding(.vertical, AppSpacing.lg)
                // Fill the scroll view, so it — and its scrollbar — span the
                // window; the capped column above sits centered inside.
                .frame(maxWidth: .infinity)
                #endif
            }
            #if os(iOS) && DEBUG
            // Screenshot runs open a section directly (CEDAR_UI_ANCHOR=bankSync …).
            .onAppear {
                if let anchor = iPhoneDebugRoute.anchor {
                    DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
                }
            }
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
        .alert("Replace this device's ledger?", isPresented: $showAdoptSyncedLedger) {
            Button("Replace", role: .destructive) {
                viewModel.cloudSync.turnOnWithSyncedLedger()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything on this device — accounts, transactions, rules, budgets — is replaced with the synced ledger. Bank connections come back with it.")
        }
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
        // Reconcile rewrites opening balances for every account on the
        // connection, including ones whose opening balance was typed in by
        // hand — so it confirms first, the same way the per-account entry
        // point in AccountDetailView does.
        .alert(
            "Reconcile balances with \(pendingReconcile?.institutionName ?? "this bank")?",
            isPresented: Binding(
                get: { pendingReconcile != nil },
                set: { if !$0 { pendingReconcile = nil } }
            ),
            presenting: pendingReconcile
        ) { connection in
            Button("Reconcile") {
                viewModel.bankSync.reconcileBalances(connection: connection)
                pendingReconcile = nil
            }
            Button("Cancel", role: .cancel) { pendingReconcile = nil }
        } message: { connection in
            Text(reconcileMessage(for: connection))
        }
        // Re-import replays the bank's whole history, so it confirms first —
        // less because it is risky (it only ever adds) than because on a large
        // ledger it is long-running, and the user should know why.
        .alert(
            "Re-import all transactions from \(pendingReimport?.institutionName ?? "this bank")?",
            isPresented: Binding(
                get: { pendingReimport != nil },
                set: { if !$0 { pendingReimport = nil } }
            ),
            presenting: pendingReimport
        ) { connection in
            Button("Re-import") {
                viewModel.bankSync.reimportAllTransactions(connection: connection)
                pendingReimport = nil
            }
            Button("Cancel", role: .cancel) { pendingReimport = nil }
        } message: { _ in
            Text("Asks your bank for its full history again, and adds any transaction Cedar is missing — most often ones that arrived before their account was linked. Transactions you already have keep their categories, tags, and notes; nothing is duplicated or overwritten. Link the accounts you want first, then run this.")
        }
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
        #if os(iOS)
        // Phone: the same silhouette as every other tab — serif title on the
        // page, then one tonal group. Putting the title inside the card
        // stacked a third inset onto the page margin and the card padding.
        VStack(alignment: .leading, spacing: AppSpacing.sm + 2) {
            iPhoneSectionTitle(title)
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AppSpacing.md)
            .background(RoundedRectangle(cornerRadius: AppRadius.xl).fill(Color.appSurfaceContainerLowest))
        }
        #else
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            Text(title)
                .font(.appHeadlineSm)
                .foregroundStyle(Color.appPrimary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        // Background painted as a rounded rect rather than via .clipShape so
        // floating dropdowns hosted inside the card (e.g. the currency
        // picker) can extend below the card edge.
        .background(RoundedRectangle(cornerRadius: AppRadius.xl).fill(Color.appSurfaceContainerLowest))
        #endif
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
                        .appCaptionStyle()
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
                // The phone keeps the 3-up rows with compact swatches: full
                // desktop swatches two-up filled the first screen with paint chips.
                let columns = [GridItem(.flexible(), spacing: AppSpacing.md),
                               GridItem(.flexible(), spacing: AppSpacing.md),
                               GridItem(.flexible(), spacing: AppSpacing.md)]
                LazyVGrid(columns: columns, alignment: .leading, spacing: AppSpacing.md) {
                    ForEach(Theme.all) { theme in
                        #if os(iOS)
                        let compact = true
                        #else
                        let compact = false
                        #endif
                        ThemeSwatch(
                            theme: theme,
                            isSelected: themeManager.current.id == theme.id,
                            compact: compact,
                            action: { viewModel.selectTheme(theme) }
                        )
                    }
                }

                settingsRow(
                    label: "Grain",
                    caption: "Adds a soft film texture to the canvas."
                ) {
                    let grain = Binding(
                        get: { preferences.grainIntensity },
                        set: { viewModel.setGrainIntensity($0) }
                    )
                    #if os(iOS)
                    // A touch control wants the whole row, not a 160pt strip.
                    Slider(value: grain, in: GrainIntensity.min...GrainIntensity.max)
                        .tint(Color.appPrimary)
                    #else
                    GrainSlider(value: grain)
                    #endif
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
            display: { $0 },
            secondary: { AppPreferences.currencyName(for: $0) },
            panelWidth: 240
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
                            .padding(.vertical, AppSpacing.sm)
                    }
                    #if os(iOS)
                    // Two long labels side by side overflow a phone; let them wrap.
                    WrapLayout(spacing: AppSpacing.sm) {
                        connectMorePills
                    }
                    .padding(.top, AppSpacing.sm)
                    #else
                    HStack(spacing: AppSpacing.sm) {
                        Spacer()
                        connectMorePills
                    }
                    .padding(.top, AppSpacing.sm)
                    #endif
                }

                bankSyncHintBar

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

    /// Quiet footer strip for the card: the always-present pointer to the Plaid
    /// setup guide (so first-time users find the account + API-key steps before
    /// they hit a connect error), plus — once there is a connection to act on —
    /// a toggle for the per-action guide. Low-contrast links rather than pills,
    /// so they read as annotation instead of two more things to press.
    @ViewBuilder
    var connectMorePills: some View {
        PillButton(
            label: "Link a Brokerage",
            style: .secondary,
            action: { viewModel.bankSync.startConnectBrokerage() }
        )
        PillButton(
            label: "Connect Another Institution",
            style: .secondary,
            action: { viewModel.bankSync.startConnectAnother() }
        )
    }

    var bankSyncHintBar: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            // Side by side on the desktop; stacked on the phone, where the two
            // sentences don't fit on one line.
            #if os(iOS)
            VStack(alignment: .leading, spacing: AppSpacing.sm) { hintLinks }
            #else
            HStack(spacing: AppSpacing.md) {
                hintLinks
                Spacer(minLength: AppSpacing.md)
            }
            #endif
            if showSyncActionGuide {
                syncActionGuide
            }
        }
    }

    @ViewBuilder
    var hintLinks: some View {
        hintLink(icon: "info.circle", label: "New to Plaid? See setup guide") {
            viewModel.bankSync.showPlaidSetup()
        }
        if !viewModel.bankSync.connections.isEmpty {
            hintLink(
                icon: showSyncActionGuide ? "chevron.up" : "questionmark.circle",
                label: "What do these buttons do?"
            ) {
                showSyncActionGuide.toggle()
            }
        }
    }

    func hintLink(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: icon)
                    .imageScale(.small)
                Text(label)
                    .font(.appBody)
            }
            .foregroundStyle(Color.appOnSurfaceVariant)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Plain-language reference for the three per-connection actions. It lives
    /// in the card rather than in each button's tooltip because the pair people
    /// actually confuse — Sync vs. Reconcile — only separates when you can read
    /// the two descriptions next to each other. Titles use the same uppercase
    /// label type as the pills so each entry points at its button.
    var syncActionGuide: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            syncActionGuideEntry(
                "Sync Now",
                "Pulls new and changed transactions from the bank. Cedar already does this at launch and whenever it returns to the foreground — this just asks it to check again immediately."
            )
            syncActionGuideEntry(
                "Manage Accounts",
                "Picks which of the bank's accounts flow into Cedar, and grants access to an account or card you opened after connecting."
            )
            syncActionGuideEntry(
                "Reconcile Balances",
                "Leaves transactions untouched and re-derives each linked account's opening balance so its running balance matches what the bank reports today. For when a balance has drifted — it overwrites an opening balance you set by hand."
            )
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: AppRadius.xl).fill(Color.appSurfaceContainerLow))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.xl)
                .stroke(Color.appOutlineVariant.opacity(0.3), lineWidth: 1)
        )
    }

    func syncActionGuideEntry(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .appLabelStyle()
                .foregroundStyle(Color.appSecondary)
            Text(detail)
                .font(.appBody)
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func reconcileMessage(for connection: PlaidConnection) -> String {
        let name = connection.institutionName
        let subject: String
        switch viewModel.bankSync.linkedAccountsByConnection[connection.id]?.count ?? 0 {
        case 1:      subject = "the balance of the account linked to \(name)"
        case let n where n > 1:
                     subject = "the balances of all \(n) accounts linked to \(name)"
        default:     subject = "balances for \(name)"
        }
        return "Cedar will recalculate \(subject) to match what the bank reports now. Opening balances you set by hand will be overwritten — your transactions are not changed."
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
            TaperedBranchDivider()
            Text("Recover a previous connection")
                .font(.appBody)
                .foregroundStyle(Color.appOnSurface)
            Text("These banks still have a saved access token but lost their sync record. Restore reuses the existing Plaid connection — no new login, no extra Plaid slot.")
                .appCaptionStyle()
                .foregroundStyle(Color.appOnSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(viewModel.bankSync.orphanedTokenTags, id: \.self) { tag in
                #if os(iOS)
                // Phone: the label keeps its line and the two pills sit under
                // it — in one row the label was squeezed to a few letters.
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    HStack(spacing: AppSpacing.sm) {
                        recoverableLabel(tag)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: AppSpacing.sm) {
                        recoverableActions(tag)
                    }
                }
                .padding(.vertical, AppSpacing.xs)
                #else
                HStack(spacing: AppSpacing.sm) {
                    recoverableLabel(tag)
                    Spacer(minLength: AppSpacing.md)
                    recoverableActions(tag)
                }
                .padding(.vertical, AppSpacing.xs)
                #endif
            }
        }
        .padding(.top, AppSpacing.sm)
    }

    @ViewBuilder
    func recoverableLabel(_ tag: String) -> some View {
        Image(systemName: "clock.arrow.circlepath")
            .imageScale(.small)
            .foregroundStyle(Color.appOnSurfaceVariant)
        Text("Previous connection \(shortConnectionLabel(tag))")
            .font(.appBody)
            .foregroundStyle(Color.appOnSurface)
    }

    @ViewBuilder
    func recoverableActions(_ tag: String) -> some View {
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
            // What the last Reconcile did — a sentence, so caption case, not
            // the caps status label above it. Gone after the next sync.
            if let note = reconcileNote(for: connection) {
                Text(note)
                    .appCaptionStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            bankActionRow(connection)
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
        // One band when it fits; in a narrow window Disconnect drops to its
        // own line, still apart from the safe actions and on the far edge.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AppSpacing.sm) {
                bankActionPills(connection)
            }
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                HStack(spacing: AppSpacing.sm) { safeBankActionPills(connection) }
                HStack {
                    Spacer(minLength: 0)
                    disconnectPill(connection)
                }
            }
        }
        #endif
    }

    @ViewBuilder
    func bankActionPills(_ connection: PlaidConnection) -> some View {
        safeBankActionPills(connection)

        // Destructive action sits apart from the safe ones.
        #if os(macOS)
        Spacer(minLength: AppSpacing.md)
        #endif

        disconnectPill(connection)
    }

    @ViewBuilder
    func safeBankActionPills(_ connection: PlaidConnection) -> some View {
        PillButton(icon: nil, label: "Sync Now", style: .secondary) {
            viewModel.bankSync.syncNow(connection: connection)
        }
        .disabled(isSyncing(connection))
        .help("Pull new and updated transactions from this bank. Runs automatically on launch and when Cedar returns to the foreground.")

        // Always available — even a connection whose accounts are all
        // unlinked needs a way in to manage accounts and relink.
        PillButton(
            icon: expandedConnections.contains(connection.id) ? "chevron.up" : "chevron.down",
            label: "Manage Accounts",
            style: .secondary
        ) {
            toggleExpanded(connection)
        }
        .help("Link or unlink which of this bank's accounts sync to Cedar, or add a newly-opened one.")

        // Reconcile is a rare maintenance fix, but it was the only
        // thing in the overflow menu that used to sit here — a "•••"
        // guarding a single action costs a click and a guess without
        // hiding anything. Plain pill, last in the safe-action group;
        // what it actually does is spelled out in the card's action
        // guide rather than in the label.
        // Not on a brokerage: its balances are the brokerage's own figures,
        // so there is nothing to reconcile.
        if !viewModel.bankSync.marketValuedConnections.contains(connection.id) {
            PillButton(icon: nil, label: "Reconcile Balances", style: .secondary) {
                pendingReconcile = connection
            }
            .disabled(isSyncing(connection))
            .help("Re-derive opening balances so Cedar matches the balances this bank reports right now. Rarely needed.")
        }
    }

    func disconnectPill(_ connection: PlaidConnection) -> some View {
        PillButton(icon: nil, label: "Disconnect", style: .destructive) {
            viewModel.bankSync.requestDisconnect(connection)
        }
        .help("Stop syncing this bank. Your existing transactions are kept.")
    }

    /// Manage Accounts disclosure: Linked accounts (Unlink) above, Available
    /// accounts (Link) below. Available is refreshed automatically on open (and
    /// after a sync / relink) — institution accounts with no current link,
    /// whether newly opened or previously unlinked.
    func manageAccountsSection(_ connection: PlaidConnection) -> some View {
        let linked = viewModel.bankSync.linkedAccountsByConnection[connection.id] ?? []
        let available = viewModel.bankSync.availableAccountsByConnection[connection.id]
        let isChecking = viewModel.bankSync.checkingForNewAccounts.contains(connection.id)
        let isRelinking = viewModel.bankSync.relinkingConnectionId == connection.id
        let isReimporting = viewModel.bankSync.reimportingConnectionIds.contains(connection.id)
        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            if !linked.isEmpty {
                manageSubheading("Linked")
                linkedAccountsList(linked)
            }

            HStack(spacing: AppSpacing.sm) {
                manageSubheading("Available")
                if isChecking { ProgressView().controlSize(.small) }
                Spacer()
            }
            if let available, !available.isEmpty {
                availableAccountsList(connection, available)
            } else {
                Text(availablePlaceholder(checked: available != nil, isChecking: isChecking))
                    .appLabelStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .padding(.leading, AppSpacing.md)
            }

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                HStack(spacing: AppSpacing.sm) {
                    PillButton(icon: "plus", label: "Add a new account…", style: .secondary) {
                        viewModel.bankSync.startRelink(connection: connection)
                    }
                    .disabled(isChecking || isRelinking)
                    // A card opened after the original link (common with OAuth
                    // banks like Chase) isn't in the current grant, so it never
                    // shows above until the user re-authorizes here — which
                    // reuses this connection's Plaid Item (no extra slot).
                    .help("Reopens your bank login to grant Cedar a newly-opened account or card. Reuses this connection — no extra Plaid slot is used.")
                    if isRelinking { ProgressView().controlSize(.small) }
                    Spacer()
                }
                Text("Opened a new account or card your bank hasn't shared yet? Add it here.")
                    .appCaptionStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)

                HStack(spacing: AppSpacing.sm) {
                    PillButton(
                        icon: "arrow.down.doc",
                        label: "Re-import all transactions…",
                        style: .secondary
                    ) {
                        pendingReimport = connection
                    }
                    .disabled(isReimporting)
                    .help("Replays this bank's full history and adds anything Cedar is missing. Existing transactions keep their categories and tags — nothing is duplicated.")
                    if isReimporting { ProgressView().controlSize(.small) }
                    Spacer()
                }
                .padding(.top, AppSpacing.xs)
                Text("Missing older transactions? This asks your bank for everything again.")
                    .appCaptionStyle()
                    .foregroundStyle(Color.appOnSurfaceVariant)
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
        // Expanding the section kicks off a refresh (isChecking flips true), so
        // this unchecked-and-idle state is only ever momentary.
        return "Checking…"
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
            }
        }
        .padding(.leading, AppSpacing.md)
        .padding(.top, AppSpacing.xs)
    }

    func toggleExpanded(_ connection: PlaidConnection) {
        if expandedConnections.contains(connection.id) {
            expandedConnections.remove(connection.id)
        } else {
            expandedConnections.insert(connection.id)
            // Refresh the Available list on open — this replaces the old manual
            // "Check for new accounts" button. Silent: a transient fetch blip
            // shouldn't flash an error the user never asked for.
            viewModel.bankSync.refreshAvailableAccounts(connection: connection, silent: true)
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

    /// The last Reconcile's result, while no sync has happened since.
    func reconcileNote(for connection: PlaidConnection) -> String? {
        guard connection.syncStatus != .syncing,
              let note = viewModel.bankSync.reconcileNotes[connection.id]
        else { return nil }
        if let last = connection.lastSyncedAt, last > note.at.addingTimeInterval(1) { return nil }
        return note.summary(institutionName: connection.institutionName)
    }

    func secondaryLine(for connection: PlaidConnection) -> String {
        if connection.syncStatus == .error, let message = connection.lastErrorMessage {
            return message
        }
        if let last = connection.lastSyncedAt {
            return "Last synced \(RelativeTimeFormat.ago(last))"
        }
        return "Not synced yet"
    }
}

// MARK: - Sync

private extension SettingsView {
    var syncSection: some View {
        @Bindable var sync = viewModel.cloudSync
        return sectionCard(title: "Sync") {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Text(syncSummary)
                    .font(.appBody)
                    .foregroundStyle(Color.appOnSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)

                if !sync.isEnabled {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Server")
                            .appLabelStyle()
                            .foregroundStyle(Color.appOnSurfaceVariant)
                        AppTextField(placeholder: "https://cedar-sync.you.workers.dev", text: $sync.serverAddress)
                    }
                }

                if let error = sync.errorMessage {
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .imageScale(.small)
                            .foregroundStyle(Color.appError)
                        Text(error)
                            .font(.appBody)
                            .foregroundStyle(Color.appError)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                WrapLayout(spacing: AppSpacing.md) {
                    if sync.isEnabled {
                        PillButton(icon: "arrow.triangle.2.circlepath", label: "Sync Now", style: .secondary) {
                            sync.syncNow()
                        }
                        if sync.needsRejoin {
                            PillButton(icon: "arrow.down.circle", label: "Use the Synced Ledger", style: .secondary) {
                                showAdoptSyncedLedger = true
                            }
                        }
                        PillButton(icon: nil, label: "Turn Off", style: .destructive) {
                            sync.turnOff()
                        }
                    } else {
                        PillButton(icon: "arrow.up.circle", label: "Start with This Device", style: .secondary) {
                            sync.turnOnWithThisDevice()
                        }
                        .disabled(sync.isWorking || !sync.hasServerAddress)
                        PillButton(icon: "arrow.down.circle", label: "Use the Synced Ledger", style: .secondary) {
                            showAdoptSyncedLedger = true
                        }
                        .disabled(sync.isWorking)
                    }
                }
            }
        }
    }

    var syncSummary: String {
        let sync = viewModel.cloudSync
        guard sync.isEnabled else {
            if sync.isWorking { return "Turning on…" }
            return "Keep this ledger the same on your Mac and iPhone through your own sync server. Everything is encrypted on this device first, with a key only your devices have (it travels in your iCloud Keychain). Start with the device whose ledger you want to keep; on the others, use the synced ledger. Each device still fetches from your banks itself."
        }
        if sync.isWorking { return "On. Syncing…" }
        if let last = sync.lastSyncedAt { return "On. Last synced \(RelativeTimeFormat.ago(last))." }
        return "On."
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
                    .appCaptionStyle()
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
        #if os(iOS)
        // A fixed 460pt sheet is wider than the phone.
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.medium, .large])
        #else
        .frame(width: 460)
        #endif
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

    /// "Cedar 0.1", plus the build only when the bundle carries one — the
    /// project sets no build number, and "(build —)" read as broken.
    var appVersionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1"
        if let build = info?["CFBundleVersion"] as? String, !build.isEmpty, build != version {
            return "Cedar \(version) (\(build))"
        }
        return "Cedar \(version)"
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
