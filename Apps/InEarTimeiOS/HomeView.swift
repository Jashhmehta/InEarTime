import EarCore
import SwiftUI

/// Today's totals, what the phone currently sees, and a way back to the debug
/// probe. Deliberately plain: the widget is where this is meant to be read.
struct HomeView: View {
    let engine: PhoneTrackerEngine
    @State private var showProbe = false

    var body: some View {
        NavigationStack {
            List {
                Section("Today") {
                    LabeledContent("In ear") {
                        Text(engine.displayedInEarSeconds.asClock)
                            .font(.title3.monospacedDigit().bold())
                            .foregroundStyle(engine.isInEarNow ? .green : .primary)
                    }
                    LabeledContent("Out of case") {
                        Text(engine.displayedOutOfCaseSeconds.asClock)
                            .font(.body.monospacedDigit())
                    }
                    if let summary = engine.summary, summary.estimatedInEarSeconds > 0 {
                        LabeledContent("Estimated") {
                            Text(summary.estimatedInEarSeconds.asHoursAndMinutes)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("This phone") {
                    LabeledContent("Sees", value: engine.rawState.rawValue)
                    LabeledContent("Reporting", value: engine.reportedState.rawValue)
                    LabeledContent("Motion", value: engine.monitor.motionIsStreaming ? "streaming" : "stopped")
                    LabeledContent("AirPods route", value: engine.monitor.airPodsRoutePresent ? "present" : "none")
                    LabeledContent("Keep-alive", value: engine.monitor.isKeepAlivePlaying ? "playing" : "stopped")
                    if engine.queuedCount > 0 {
                        LabeledContent("Queued", value: "\(engine.queuedCount)")
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    if let summary = engine.summary {
                        LabeledContent("Tracker live", value: summary.trackerLive ? "yes" : "no")
                    }
                    if let sent = engine.lastSentAt {
                        LabeledContent("Last sent", value: sent.formatted(date: .omitted, time: .standard))
                    }
                    if let error = engine.lastError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("Server")
                } footer: {
                    Text("The phone reports in_ear from headphone motion. It cannot tell a desk from a pocket from the case, so everything else is unknown and the Mac decides. See docs/PHASE4_FINDINGS.md.")
                }

                Section {
                    NavigationLink {
                        WeeklyView(service: engine.service)
                    } label: {
                        Label("Last 7 days", systemImage: "chart.bar.fill")
                    }
                }

                Section {
                    Button("Open motion probe") { showProbe = true }
                    Button("Sign out", role: .destructive) {
                        Task { await engine.signOut() }
                    }
                }
            }
            .navigationTitle("InEarTime")
            .sheet(isPresented: $showProbe) {
                NavigationStack {
                    DebugView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showProbe = false }
                            }
                        }
                }
            }
        }
    }
}
