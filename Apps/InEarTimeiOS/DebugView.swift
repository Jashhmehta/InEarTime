import SwiftUI

/// The Phase 4 verification screen. Big obvious live readings at the top, a
/// timestamped log below, and buttons to mark what you were doing so the log
/// can be read back against the real actions.
struct DebugView: View {
    @State private var probe = DebugProbe()
    @State private var test = GuidedTest()
    @State private var tock = Date.now
    @State private var ticker: Timer?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Same reason as the button gate below: once the run is
                // under way a missing route is often the expected result, so
                // the warning would cry wolf through steps 4 to 6.
                if test.index == 0, !probe.isReadyToTest { notReadyBanner }
                readings
                Divider()
                guidedPanel
                Divider()
                stillnessMarks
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
                Task { @MainActor in
                    probe.checkForMotionGap()
                    tock = .now          // drives the dwell countdown
                }
            }
            if let first = test.current {
                probe.mark("STEP 1 BEGINS: \(first.instruction)")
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

    // MARK: - Guided steps

    /// Replaces the free-form mark buttons. Two earlier runs were tapped faster
    /// than the actions could physically happen, so the log could not be lined
    /// up against reality. Each step now has to be held for 15 s.
    private var guidedPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let step = test.current {
                Text("Step \(test.index + 1) of \(GuidedTest.steps.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(step.instruction)
                    .font(.subheadline.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text(step.watching)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if test.startedCurrentStep == nil {
                    Button("I've done this") {
                        test.beginDwell { probe.mark($0) }
                    }
                    .buttonStyle(.borderedProminent)
                    // Only the baseline step needs the AirPods live on the
                    // phone. Later steps deliberately kill the route (buds in
                    // the case, lid shut), so gating every step on readiness
                    // made step 4 impossible to confirm: doing the step
                    // disabled the button that records it.
                    .disabled(test.index == 0 && !probe.isReadyToTest)
                } else if test.remainingDwell(now: tock) > 0 {
                    Label("Hold still, \(test.remainingDwell(now: tock))s…",
                          systemImage: "hourglass")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Button("Next step") {
                        test.advance { probe.mark($0) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                Label("All steps finished. Share the log with the share button.",
                      systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.green)
                Button("Run again") { test.restart { probe.mark($0) } }
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.accentColor.opacity(0.10))
    }

    // MARK: - Option B marks

    /// Labels a stretch of the log so the stillness numbers for a bud in an
    /// ear can be compared against the same bud lying untouched on a desk.
    /// "In hand" is no use here: a hand moves, which is the whole question.
    private var stillnessMarks: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Stillness test")
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Mark IN EAR") { probe.mark("STILLNESS: IN EAR") }
                    .buttonStyle(.bordered)
                Button("Mark ON DESK") { probe.mark("STILLNESS: ON DESK") }
                    .buttonStyle(.bordered)
            }
            .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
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
