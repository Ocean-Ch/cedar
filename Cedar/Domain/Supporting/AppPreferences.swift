import Foundation
import Observation

// MARK: - AppPreferences
// User-facing knobs that don't belong on any single domain object:
//   • display currency for aggregate formatters
//   • week-start (Sun / Mon) for budget weekly windows
//   • default budget period for the New Budget sheet
//
// Persisted to UserDefaults — one key per field, no Codable blob, so a single
// field change doesn't risk corrupting the rest. `@Observable` so VMs and
// Views that hold a reference re-render on change without manual notification.

@Observable
final class AppPreferences {

    // MARK: Storage keys

    private enum Key {
        static let displayCurrency      = "cedar.preferences.displayCurrency"
        static let weekStartsOn         = "cedar.preferences.weekStartsOn"
        static let defaultBudgetPeriod  = "cedar.preferences.defaultBudgetPeriod"
        static let grainIntensity       = "cedar.preferences.grainIntensity"
        static let includeTransfersInFlows = "cedar.preferences.includeTransfersInFlows"
        static let currencyAggregation  = "cedar.preferences.currencyAggregation"
    }

    // MARK: Stored values

    var displayCurrency: String {
        didSet {
            guard oldValue != displayCurrency else { return }
            UserDefaults.standard.set(displayCurrency, forKey: Key.displayCurrency)
            AppPreferences.displayCurrencyCode = displayCurrency
        }
    }

    /// Mirrors `displayCurrency` as a process-wide value so plain structs
    /// (e.g. `TopCategorySpend`, `BudgetUtilizationRow`) can format amounts
    /// without an injected reference. Same pattern as `Theme.current`.
    /// Mutated only from the main actor via AppPreferences's didSet.
    nonisolated(unsafe) static var displayCurrencyCode: String = "USD"

    var weekStartsOn: WeekStart {
        didSet {
            guard oldValue != weekStartsOn else { return }
            UserDefaults.standard.set(weekStartsOn.rawValue, forKey: Key.weekStartsOn)
            AppPreferences.weekStartFirstWeekday = weekStartsOn.calendarFirstWeekday
        }
    }

    /// Process-wide mirror of `weekStartsOn` so plain helpers
    /// (`BudgetSummaryCalculator`) can derive a calendar without an injected
    /// reference. Same pattern as `displayCurrencyCode` / `Theme.current`.
    nonisolated(unsafe) static var weekStartFirstWeekday: Int = 1

    /// Calendar honouring the user's week-start choice. Static so helpers can
    /// use it without dependency injection.
    static var preferredCalendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = weekStartFirstWeekday
        return cal
    }

    /// Pre-selected period for the New Budget sheet. `.custom` is excluded
    /// from the picker — only the two "common" cadences make sense as a
    /// default.
    var defaultBudgetPeriod: BudgetPeriod {
        didSet {
            guard oldValue != defaultBudgetPeriod else { return }
            UserDefaults.standard.set(defaultBudgetPeriod.rawValue, forKey: Key.defaultBudgetPeriod)
        }
    }

    /// Whether internal transfers between the user's own accounts count toward
    /// inflow / outflow totals. Off by default: a transfer moves money you
    /// already have, so counting it inflates both sides. Only *matched*
    /// transfers (`transferPairId != nil`) are excluded — external transfers
    /// stay unpaired and always count.
    var includeTransfersInFlows: Bool {
        didSet {
            guard oldValue != includeTransfersInFlows else { return }
            UserDefaults.standard.set(includeTransfersInFlows, forKey: Key.includeTransfersInFlows)
            AppPreferences.transfersIncludedInFlows = includeTransfersInFlows
        }
    }

    /// Process-wide mirror of `includeTransfersInFlows` so plain aggregate
    /// helpers and view models can read it without an injected reference.
    /// Same pattern as `displayCurrencyCode`.
    nonisolated(unsafe) static var transfersIncludedInFlows: Bool = false

    /// How multi-currency aggregates are rendered — convert to the display
    /// currency, or break out inline per currency. Only affects rollups; per
    /// item figures always show their own currency. Defaults to `.convert`.
    var currencyAggregationMode: CurrencyAggregationMode {
        didSet {
            guard oldValue != currencyAggregationMode else { return }
            UserDefaults.standard.set(currencyAggregationMode.rawValue, forKey: Key.currencyAggregation)
            AppPreferences.currencyAggregation = currencyAggregationMode
        }
    }

    /// Process-wide mirror of `currencyAggregationMode` so plain formatters
    /// (`MoneyFormat`) can read it without an injected reference. Same pattern
    /// as `displayCurrencyCode`.
    nonisolated(unsafe) static var currencyAggregation: CurrencyAggregationMode = .convert

    /// How strongly the canvas grain overlay is rendered, as an opacity
    /// multiplier in `[GrainIntensity.min, GrainIntensity.max]`. A value of
    /// `0` skips the overlay entirely.
    var grainIntensity: Double {
        didSet {
            let clamped = GrainIntensity.clamp(grainIntensity)
            if clamped != grainIntensity {
                grainIntensity = clamped
                return
            }
            guard oldValue != grainIntensity else { return }
            UserDefaults.standard.set(grainIntensity, forKey: Key.grainIntensity)
        }
    }

    // MARK: Init

    init(defaults: UserDefaults = .standard) {
        let currency = defaults.string(forKey: Key.displayCurrency) ?? "USD"
        let week = (defaults.string(forKey: Key.weekStartsOn).flatMap(WeekStart.init(rawValue:))) ?? .sunday
        let period = (defaults.string(forKey: Key.defaultBudgetPeriod).flatMap(BudgetPeriod.init(rawValue:))) ?? .monthly
        let storedGrain = defaults.object(forKey: Key.grainIntensity) as? Double
        let grain = GrainIntensity.clamp(storedGrain ?? GrainIntensity.default)
        let includeTransfers = defaults.bool(forKey: Key.includeTransfersInFlows)
        let aggregation = (defaults.string(forKey: Key.currencyAggregation)
            .flatMap(CurrencyAggregationMode.init(rawValue:))) ?? .convert
        self.displayCurrency = currency
        self.weekStartsOn = week
        self.defaultBudgetPeriod = period
        self.grainIntensity = grain
        self.includeTransfersInFlows = includeTransfers
        self.currencyAggregationMode = aggregation
        AppPreferences.displayCurrencyCode = currency
        AppPreferences.weekStartFirstWeekday = week.calendarFirstWeekday
        AppPreferences.transfersIncludedInFlows = includeTransfers
        AppPreferences.currencyAggregation = aggregation
    }

    // MARK: Derived

    /// A `Calendar` honouring the user's week-start choice. Use this anywhere
    /// week-of-year math is involved in budget windows.
    var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = weekStartsOn.calendarFirstWeekday
        return cal
    }

    /// Single source of truth for every currency picker (Settings, account
    /// modals, etc.). Sourced from Apple's curated "common" ISO 4217 set so
    /// the list is broad without dragging in defunct codes, and names use
    /// the runtime's localized currency vocabulary.
    static var supportedCurrencies: [(code: String, name: String)] {
        let locale = Locale.current
        return Locale.commonISOCurrencyCodes
            .map { code in
                (code: code, name: locale.localizedString(forCurrencyCode: code) ?? code)
            }
            .sorted { $0.code < $1.code }
    }

    /// Localized name for a currency code, or nil for a code outside the
    /// common set. Backed by a one-shot cache because `supportedCurrencies`
    /// rebuilds and re-sorts the full ~150-entry list on every access —
    /// acceptable to populate a picker once, wasteful as a per-row lookup
    /// while scrolling one.
    static func currencyName(for code: String) -> String? {
        currencyNamesByCode[code]
    }

    private static let currencyNamesByCode: [String: String] = Dictionary(
        supportedCurrencies.map { ($0.code, $0.name) },
        uniquingKeysWith: { first, _ in first }
    )
}
