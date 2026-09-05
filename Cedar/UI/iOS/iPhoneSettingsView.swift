#if os(iOS)
import SwiftUI

// MARK: - iPhoneSettingsView
// Settings, pushed from the Dashboard gear. Wraps the shared SettingsView,
// which lays its rows out for the phone under `#if os(iOS)`.

struct iPhoneSettingsView: View {
    var viewModel: SettingsViewModel

    var body: some View {
        SettingsView(viewModel: viewModel)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .iPhoneSoftEdge()
    }
}
#endif
