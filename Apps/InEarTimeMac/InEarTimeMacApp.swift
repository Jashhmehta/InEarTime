import EarCore
import SwiftUI

/// Menu bar only: `MenuBarExtra` puts the title in the system menu bar and
/// `LSUIElement` in Info.plist keeps the app out of the Dock and the app
/// switcher. `.window` style gives a real SwiftUI panel rather than a plain
/// menu, which is what lets the sign-in text fields work.
@main
struct InEarTimeMacApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            if let engine = model.engine {
                MenuContentView(engine: engine, launchAtLogin: model.launchAtLogin)
            } else {
                ConfigurationProblemView(message: model.configurationError ?? "Unknown problem")
            }
        } label: {
            Text(model.engine?.menuBarTitle ?? "InEarTime")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Builds the service from Info.plist once, and keeps the engine alive for the
/// lifetime of the app.
@MainActor
@Observable
final class AppModel {
    private(set) var engine: TrackerEngine?
    private(set) var configurationError: String?
    let launchAtLogin = LaunchAtLogin()

    init() {
        do {
            let service = try EarService()
            let engine = TrackerEngine(service: service)
            self.engine = engine
            engine.start()
        } catch {
            configurationError = error.localizedDescription
        }
    }
}

struct ConfigurationProblemView: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("InEarTime is not configured", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .font(.caption)
        }
        .padding(14)
        .frame(width: 290)
    }
}
