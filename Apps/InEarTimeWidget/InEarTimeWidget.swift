import SwiftUI
import WidgetKit

/// A widget extension is a separate little program that iOS runs to draw the
/// Home and Lock Screen tiles. It cannot talk to the app directly, so it calls
/// the `widget_summary` RPC itself with the build-time token.
struct SummaryEntry: TimelineEntry {
    let date: Date
    let summary: WidgetSummary
    /// Shown instead of the totals when even the first fetch failed.
    let problem: String?
}

struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: .now, summary: .placeholder, problem: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (SummaryEntry) -> Void) {
        // isPreview is read out here, not inside the Task. Context is not
        // Sendable, so capturing it in the task body is a data race under
        // Swift 6; a Bool crosses safely.
        let isPreview = context.isPreview
        Task {
            completion(isPreview
                ? SummaryEntry(date: .now, summary: .placeholder, problem: nil)
                : await load())
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<SummaryEntry>) -> Void) {
        Task {
            // CLAUDE.md: refresh every 15 minutes. While the buds are in, the
            // number on screen keeps counting by itself between refreshes
            // because it is a timer, not a static string; the iOS app also
            // forces a reload whenever the state changes.
            completion(Timeline(entries: [await load()],
                                policy: .after(.now.addingTimeInterval(15 * 60))))
        }
    }

    private func load() async -> SummaryEntry {
        do {
            return SummaryEntry(date: .now, summary: try await WidgetSummaryClient.fetch(), problem: nil)
        } catch {
            return SummaryEntry(date: .now, summary: .empty,
                                problem: error.localizedDescription)
        }
    }
}

// MARK: - Views

/// Today's in-ear total. Ticks live while the buds are in and the tracker is
/// reporting; otherwise it is a settled number with a note saying so.
private struct InEarTotal: View {
    let entry: SummaryEntry
    var font: Font = .title2.bold()

    var body: some View {
        if entry.summary.isInEar, entry.summary.trackerLive {
            Text(timerInterval: entry.summary.tickingStart...Date.distantFuture,
                 countsDown: false)
                .font(font.monospacedDigit())
                .foregroundStyle(.primary)
        } else {
            Text(entry.summary.inEarSeconds.asHoursAndMinutes)
                .font(font)
        }
    }
}

private struct LiveDot: View {
    let live: Bool
    var body: some View {
        Circle()
            .fill(live ? Color.green : Color.secondary.opacity(0.5))
            .frame(width: 7, height: 7)
    }
}

private struct PausedNote: View {
    let entry: SummaryEntry

    var body: some View {
        if let problem = entry.problem {
            Text(problem).font(.caption2).foregroundStyle(.secondary)
        } else if !entry.summary.trackerLive {
            if let last = entry.summary.lastHeartbeat {
                Text("paused, last seen \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("paused").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct InEarTimeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SummaryEntry

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("In ear \(entry.summary.inEarSeconds.asHoursAndMinutes)")

        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "airpods.pro")
                    .font(.caption2)
                InEarTotal(entry: entry, font: .caption.bold())
            }

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("In ear", systemImage: "airpods.pro")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                InEarTotal(entry: entry, font: .title3.bold())
            }

        case .systemMedium:
            HStack(alignment: .top) {
                small
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Out of case")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(entry.summary.outOfCaseSeconds.asHoursAndMinutes)
                        .font(.title3)
                    if entry.summary.estimatedInEarSeconds > 0 {
                        // Marked subtly: this part was inferred, not observed.
                        Text("~\(entry.summary.estimatedInEarSeconds.asHoursAndMinutes) estimated")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

        default:
            small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                LiveDot(live: entry.summary.trackerLive)
                Text("In ear")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            InEarTotal(entry: entry)
            if family != .systemMedium {
                Text("out \(entry.summary.outOfCaseSeconds.asHoursAndMinutes)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            PausedNote(entry: entry)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InEarTimeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InEarTimeWidget", provider: SummaryProvider()) { entry in
            InEarTimeWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("InEarTime")
        .description("Today's in-ear time.")
        .supportedFamilies([.systemSmall, .systemMedium,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct InEarTimeWidgetBundle: WidgetBundle {
    var body: some Widget {
        InEarTimeWidget()
    }
}
