import SwiftUI

/// The Phase 4 verification screen. Big obvious live readings at the top, a
/// timestamped log below, and buttons to mark what you were doing so the log
/// can be read back against the real actions.
struct DebugView: View {
    @State private var probe = DebugProbe()
    @State private var ticker: Timer?

    private let marks = ["Both buds in ears",
                         "Took LEFT bud out",
                         "Took RIGHT bud out",
                         "Both buds out, not in case",
                         "Both in case, lid open",
                         "Closed the lid",
                         "Switched audio to the Mac",
                         "Playing a video"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !probe.isReadyToTest { notReadyBanner }
                readings
                Divider()
                markButtons
                Divider()
                log
            }
            .navigationTitle("Motion probe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: probe.exportText) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") { probe.clear() }
                }
            }
        }
        .onAppear {
            probe.start()
            // There is no "motion stopped" callback, so poll for the gap.
            ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                Task { @MainActor in probe.checkForMotionGap() }
            }
        }
        .onDisappear {
            ticker?.invalidate()
            ticker = nil
        }
    }

    /// The first run recorded nothing at all and still looked fine, because the
    /// AirPods were connected to the Mac rather than this phone. This banner
    /// makes that impossible to miss.
    private var notReadyBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Not ready to test", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.bold())
            if !probe.airPodsRoutePresent {
                Text("Your AirPods are not connected to this iPhone (output: \(probe.currentOutputs.first ?? "none")). Open Control Centre, press and hold the audio card, and pick your AirPods. Headphone motion only works on the device they are connected to.")
            } else if probe.authorization != "authorized" {
                Text("Motion & Fitness permission is \(probe.authorization). Allow it when iOS asks, or in Settings > Privacy & Security > Motion & Fitness > InEarTime.")
            } else {
                Text("Waiting for the AirPods motion sensors to connect. Put a bud in your ear.")
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.orange.opacity(0.18))
    }

    // MARK: - Live readings

    private var readings: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                pill("Motion", on: probe.motionIsStreaming,
                     onText: "streaming", offText: "stopped")
                pill("Connected", on: probe.motionIsConnected,
                     onText: "yes", offText: "no")
                pill("AirPods route", on: probe.airPodsRoutePresent,
                     onText: "present", offText: "absent")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Output: \(probe.currentOutputs.isEmpty ? "none" : probe.currentOutputs.joined(separator: ", "))")
                Text("Motion packets: \(probe.motionUpdateCount)   Permission: \(probe.authorization)")
                Text(probe.secondsSinceMotion.map { "Last motion packet: \($0)s ago" } ?? "No motion packet yet")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
    }

    private func pill(_ title: String, on: Bool, onText: String, offText: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(on ? onText : offText)
                .font(.caption.bold())
                .foregroundStyle(on ? .green : .secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(on ? Color.green.opacity(0.12) : Color.secondary.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Marks

    private var markButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(marks, id: \.self) { mark in
                    Button(mark) { probe.mark(mark) }
                        .font(.caption2)
                        .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Log

    private var log: some View {
        List(probe.entries) { entry in
            HStack(alignment: .top, spacing: 8) {
                Text(entry.clock)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 66, alignment: .leading)
                Text(entry.text)
                    .font(.caption2)
                    .foregroundStyle(colour(for: entry.kind))
            }
            .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
        }
        .listStyle(.plain)
    }

    private func colour(for kind: DebugProbe.Entry.Kind) -> Color {
        switch kind {
        case .motion:  .blue
        case .route:   .purple
        case .session: .orange
        case .note:    .primary
        }
    }
}
