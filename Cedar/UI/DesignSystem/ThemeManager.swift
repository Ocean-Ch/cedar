import Foundation
import Observation

// MARK: - ThemeManager
// Owns the active theme. Persists the user's choice in UserDefaults under
// `cedar.theme` and writes the corresponding palette into `Theme.current`
// so the `Color.app*` extensions resolve to the right values.
//
// `current` is `@Observable` so settings UI binds to it directly; consumers
// that read `Color.app*` are kept in sync by attaching `.id(themeManager.current.id)`
// at the app shell — a single rebuild on theme change, infrequent enough that
// the cost is invisible.

@Observable
final class ThemeManager {

    private static let storageKey = "cedar.theme"

    var current: Theme {
        didSet {
            guard oldValue.id != current.id else { return }
            Theme.current = current
            UserDefaults.standard.set(current.id, forKey: Self.storageKey)
        }
    }

    init() {
        let storedID = UserDefaults.standard.string(forKey: Self.storageKey)
        let resolved = storedID.flatMap(Theme.theme(forID:)) ?? .forestFloor
        self.current = resolved
        Theme.current = resolved
    }

    func select(_ theme: Theme) {
        current = theme
    }
}
