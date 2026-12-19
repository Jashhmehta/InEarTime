import SwiftUI
import EarCore

@main
struct InEarTimeiOSApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("InEarTime")
                .font(.largeTitle.bold())
            Text("Skeleton build, EarCore \(EarCore.version)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}
