import SwiftUI
import EarCore

/// The Mac app is a menu bar app only: `MenuBarExtra` puts a title in the
/// system menu bar, and `LSUIElement` in the Info.plist keeps it out of the
/// Dock and the app switcher. Phase 3 replaces the placeholder title with
/// today's in-ear total.
@main
struct InEarTimeMacApp: App {
    var body: some Scene {
        MenuBarExtra("InEarTime") {
            VStack(alignment: .leading, spacing: 8) {
                Text("InEarTime")
                    .font(.headline)
                Text("Skeleton build, EarCore \(EarCore.version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Divider()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .padding(12)
            .frame(width: 220)
        }
    }
}
