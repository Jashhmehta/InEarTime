import EarCore
import SwiftUI

@main
struct InEarTimeiOSApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            switch model.state {
            case .ready(let engine):
                if engine.isSignedIn {
                    HomeView(engine: engine)
                } else {
                    PhoneSignInView(engine: engine)
                }
            case .misconfigured(let problem):
                ConfigurationProblemView(problem: problem)
            }
        }
    }
}

/// Builds the service once. If Secrets.xcconfig was not filled in, the app says
/// so plainly instead of crashing on launch.
@MainActor
@Observable
final class AppModel {
    enum State {
        case ready(PhoneTrackerEngine)
        case misconfigured(String)
    }

    let state: State

    init() {
        do {
            let engine = PhoneTrackerEngine(service: try EarService())
            engine.start()
            state = .ready(engine)
        } catch {
            state = .misconfigured(error.localizedDescription)
        }
    }
}

struct ConfigurationProblemView: View {
    let problem: String

    var body: some View {
        ContentUnavailableView {
            Label("Not configured", systemImage: "exclamationmark.triangle")
        } description: {
            Text(problem)
        }
    }
}
