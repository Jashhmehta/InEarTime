import EarCore
import SwiftUI

/// The panel that drops down from the menu bar.
struct MenuContentView: View {
    let engine: TrackerEngine
    let launchAtLogin: LaunchAtLogin

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if engine.isSignedIn {
                totals
                Divider()
                statusRows
            } else {
                SignInView(engine: engine)
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 290)
    }

    // MARK: - Totals

    private var totals: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: engine.isInEarNow ? "airpods.pro" : "airpods.pro.chargingcase.wireless.fill")
                    .foregroundStyle(engine.isInEarNow ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(engine.displayedInEarSeconds.asClock)
                        .font(.system(.title2, design: .rounded).monospacedDigit().bold())
                    Text("in ear today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 6) {
                Text(engine.displayedOutOfCaseSeconds.asHoursAndMinutes)
                    .font(.callout.monospacedDigit())
                Text("out of the case")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Time the server had to guess, shown quietly rather than hidden.
            if let estimated = engine.summary?.estimatedInEarSeconds, estimated > 0 {
                Text("includes \(estimated.asHoursAndMinutes) estimated")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - Status

    private var statusRows: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let message = engine.scannerStatus.message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            row("Buds", value: budsDescription)
            row("Reported", value: engine.reportedState.rawValue)
            if engine.rawState != engine.reportedState {
                // Visible during the 10 s debounce hold.
                row("Settling to", value: engine.rawState.rawValue)
            }
            if let advert = engine.lastAdvertisement {
                row("Signal", value: "\(advert.rssi) dBm")
            }
            row("Last sent", value: engine.lastSentAt.map(Self.timeOnly) ?? "never")

            if engine.queuedCount > 0 {
                row("Queued", value: "\(engine.queuedCount) waiting to send")
            }
            if let error = engine.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var budsDescription: String {
        guard let advert = engine.lastAdvertisement else { return "no broadcast" }
        return "\(advert.budsInEar) in ear, \(advert.budsInCase) in case"
    }

    private func row(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.monospacedDigit())
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Start at login", isOn: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.set($0) }
            ))
            .font(.caption)
            .toggleStyle(.checkbox)

            if let error = launchAtLogin.error {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if engine.isSignedIn {
                    Button("Sign out") { Task { await engine.signOut() } }
                        .font(.caption)
                }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .font(.caption)
                    .keyboardShortcut("q")
            }
        }
    }

    private static func timeOnly(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .standard)
    }
}
