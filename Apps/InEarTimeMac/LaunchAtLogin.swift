import Foundation
import Observation
import ServiceManagement

/// Starts InEarTime when Jash logs in.
///
/// `SMAppService.mainApp` asks macOS to add the app itself to Login Items; the
/// user can always turn it off again in System Settings > General >
/// Login Items. Registration only sticks for an app in a stable location, so
/// running a fresh build straight out of DerivedData can fail here. That is
/// not fatal, so the error is shown rather than thrown.
@MainActor
@Observable
final class LaunchAtLogin {
    private(set) var isEnabled: Bool
    private(set) var error: String?

    init() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    func set(_ enabled: Bool) {
        error = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            self.error = "Could not change Login Items: \(error.localizedDescription). Move InEarTime.app to /Applications and try again."
        }
        refresh()
    }
}
