import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - SettingsViewModel
// State + operations for the Settings screen. Owns:
//   • a handle to the shared `ThemeManager` (Appearance section)
//   • a handle to the shared `AppPreferences` (Display section)
//   • thin wrappers around export / import / restore-defaults / reset use cases
//
// Mutations on the theme/preferences flow through the shared objects so the
// rest of the app picks up the change immediately — this VM does not own
// duplicate state for those fields.

@Observable
@MainActor
final class SettingsViewModel {

    // Shared state
    let themeManager: ThemeManager
    let preferences: AppPreferences

    // Transient feedback shown inline in the Data section
    var dataActionMessage: DataActionMessage?

    /// Cross-sync duplicate Plaid imports awaiting review in the Data section.
    /// Empty when there are none; refreshed by `loadDuplicateImports()`.
    var duplicateRows: [FindDuplicateImportsUseCase.DuplicateRow] = []

    // Reset-all-data flow
    var pendingReset: Bool = false
    var resetCompleted: Bool = false

    // Bank Sync coordinator — owns the credentials/Link/mapping flow and
    // the per-connection sync state surfaced in the Bank Sync section.
    let bankSync: BankSyncCoordinator

    // Ledger sync between devices — whether it is on, and its status.
    let cloudSync: CloudSyncCoordinator

    // Use cases
    private let exportTransactionsUseCase: ExportTransactionsUseCase
    private let importTransactionsUseCase: ImportTransactionsUseCase
    private let restoreSystemCategoriesUseCase: RestoreSystemCategoriesUseCase
    private let getAccountsUseCase: GetAccountsUseCase
    private let findDuplicateImportsUseCase: FindDuplicateImportsUseCase
    private let removeDuplicateImportsUseCase: RemoveDuplicateImportsUseCase

    init(container: DependencyContainer) {
        self.themeManager = container.themeManager
        self.preferences = container.preferences
        self.exportTransactionsUseCase = container.exportTransactions
        self.importTransactionsUseCase = container.importTransactions
        self.restoreSystemCategoriesUseCase = container.restoreSystemCategories
        self.getAccountsUseCase = container.getAccounts
        self.findDuplicateImportsUseCase = container.findDuplicateImports
        self.removeDuplicateImportsUseCase = container.removeDuplicateImports
        self.bankSync = container.bankSyncCoordinator
        self.cloudSync = container.cloudSync
    }

    // MARK: - Theme

    func selectTheme(_ theme: Theme) {
        themeManager.select(theme)
    }

    // MARK: - Display currency

    func setDisplayCurrency(_ code: String) {
        preferences.displayCurrency = code
    }

    func setWeekStart(_ value: WeekStart) {
        preferences.weekStartsOn = value
    }

    func setDefaultBudgetPeriod(_ value: BudgetPeriod) {
        guard value != .custom else { return }
        preferences.defaultBudgetPeriod = value
    }

    func setGrainIntensity(_ value: Double) {
        preferences.grainIntensity = value
    }

    func setIncludeTransfersInFlows(_ value: Bool) {
        preferences.includeTransfersInFlows = value
    }

    func setCurrencyAggregationMode(_ value: CurrencyAggregationMode) {
        preferences.currencyAggregationMode = value
    }

    // MARK: - Data ops

    /// Export all transactions to a CSV file at a user-chosen path.
    func exportTransactionsCSV() {
        #if os(macOS)
        let panel = NSSavePanel()
        panel.title = "Export Transactions"
        panel.nameFieldStringValue = "cedar-transactions-\(Self.dateStamp()).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try exportTransactionsUseCase.execute(
                .init(filter: TransactionFilter(), format: .csv)
            )
            try data.write(to: url)
            dataActionMessage = .success("Exported transactions to \(url.lastPathComponent).")
        } catch {
            dataActionMessage = .failure(error.localizedDescription)
        }
        #else
        // iOS follow-up: route through `.fileExporter` / UIDocumentPicker instead
        // of AppKit's NSSavePanel. The export use case itself is portable — only
        // the file-destination chrome differs by platform.
        dataActionMessage = .failure("CSV export isn't available on iPhone yet.")
        #endif
    }

    /// Import transactions from a CSV file. Requires at least one existing
    /// account — rows are attached to the first account because the CSV
    /// format does not name an account; the user can re-categorize after.
    func importTransactionsCSV() {
        #if os(macOS)
        do {
            let accounts = try getAccountsUseCase.execute()
            guard let primary = accounts.first else {
                dataActionMessage = .failure("Add an account before importing.")
                return
            }
            let panel = NSOpenPanel()
            panel.title = "Import Transactions"
            panel.allowedContentTypes = [.commaSeparatedText]
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            guard panel.runModal() == .OK, let url = panel.url else { return }

            let data = try Data(contentsOf: url)
            let result = try importTransactionsUseCase.execute(
                .init(csvData: data, accountId: primary.id)
            )
            let suffix = result.errors.isEmpty ? "" : " (\(result.errors.count) skipped)"
            dataActionMessage = .success("Imported \(result.imported) transactions\(suffix).")
        } catch {
            dataActionMessage = .failure(error.localizedDescription)
        }
        #else
        // iOS follow-up: present `.fileImporter` / UIDocumentPicker to pick the
        // source file, then feed its Data into the same portable import use case.
        dataActionMessage = .failure("CSV import isn't available on iPhone yet.")
        #endif
    }

    func restoreSystemCategories() {
        do {
            let output = try restoreSystemCategoriesUseCase.execute()
            if output.restored.isEmpty {
                dataActionMessage = .success("All default categories are already present.")
            } else {
                dataActionMessage = .success("Restored \(output.restored.count) default categor\(output.restored.count == 1 ? "y" : "ies").")
            }
        } catch {
            dataActionMessage = .failure(error.localizedDescription)
        }
    }

    // MARK: - Duplicate imports

    /// Refreshes the list of cross-sync duplicate imports (surfaced in the Data
    /// section when non-empty). Cheap and read-only; safe to call on appear.
    func loadDuplicateImports() {
        duplicateRows = (try? findDuplicateImportsUseCase.execute()) ?? []
    }

    /// Removes every duplicate row currently listed, keeping one copy of each.
    func removeDuplicateImports() {
        let count = duplicateRows.count
        guard count > 0 else { return }
        do {
            try removeDuplicateImportsUseCase.execute(ids: duplicateRows.map(\.id))
            duplicateRows = []
            dataActionMessage = .success("Removed \(count) duplicate import\(count == 1 ? "" : "s").")
        } catch {
            dataActionMessage = .failure(error.localizedDescription)
        }
    }

    /// Deletes the on-disk SQLite file. The user is asked to restart the app
    /// — re-opening the DB connection from inside a running process is
    /// fragile and would silently lose in-flight state.
    func resetAllData() {
        let dbURL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent(PlaidEnvironment.current.databaseFileName)
        guard let dbURL else {
            dataActionMessage = .failure("Could not locate the Cedar database.")
            return
        }
        do {
            // GRDB also writes -wal and -shm sidecars; remove the trio so the
            // next launch creates a wholly empty database.
            for suffix in ["", "-wal", "-shm"] {
                let url = URL(fileURLWithPath: dbURL.path + suffix)
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
            }
            resetCompleted = true
        } catch {
            dataActionMessage = .failure(error.localizedDescription)
        }
    }

    // MARK: - Helpers

    private static func dateStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}

// MARK: - DataActionMessage

enum DataActionMessage {
    case success(String)
    case failure(String)

    var text: String {
        switch self {
        case .success(let s): return s
        case .failure(let s): return s
        }
    }

    var isError: Bool {
        if case .failure = self { return true }
        return false
    }
}
