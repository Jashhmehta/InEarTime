import WidgetKit
import SwiftUI

/// A widget extension is a separate little program that iOS runs to draw the
/// Home and Lock Screen tiles. It cannot talk to the app directly, so from
/// Phase 5 it calls the `widget_summary` RPC itself using the build-time token.
struct SummaryEntry: TimelineEntry {
    let date: Date
}

struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        completion(SummaryEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        completion(Timeline(entries: [SummaryEntry(date: .now)],
                            policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

struct InEarTimeWidgetView: View {
    var entry: SummaryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("In ear")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("--")
                .font(.title2.bold())
        }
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
