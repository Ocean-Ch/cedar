#if os(iOS) && DEBUG
import Foundation

// MARK: - iPhoneDebugRoute
// Launch-time deep link for automated screenshots. `simctl launch` can pass
// environment variables but can't tap, so a screenshot run sets
// `CEDAR_UI_TAB` (dashboard · accounts · activity · budgets · categories)
// and optionally `CEDAR_UI_ROUTE` (settings · account · transfers ·
// category) to open the app straight onto the screen under review.
// Debug builds only; a release build never reads these.

enum iPhoneDebugRoute {
    static var tab: String? { ProcessInfo.processInfo.environment["CEDAR_UI_TAB"] }
    static var route: String? { ProcessInfo.processInfo.environment["CEDAR_UI_ROUTE"] }
}
#endif
