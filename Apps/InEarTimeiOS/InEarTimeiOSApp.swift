import SwiftUI
import EarCore

/// Phase 4 starts with the debug screen only. The tracker itself is written
/// once the real behaviour of headphone motion has been confirmed on device.
@main
struct InEarTimeiOSApp: App {
    var body: some Scene {
        WindowGroup {
            DebugView()
        }
    }
}
