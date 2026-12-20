import Charts
import EarCore
import SwiftUI

/// Loads the last N days from the server's `daily_totals` RPC.
///
/// The server already splits sessions at local midnight, so a night that runs
/// past twelve is counted against both days in the right proportion. Nothing
/// here needs to repeat that arithmetic.
@MainActor
@Observable
final class WeekModel {
    enum Metric: String, CaseIterable, Identifiable {
        case inEar = "In ear"
        case outOfCase = "Out of case"
        var id: String { rawValue }
    }

    struct Day: Identifiable, Equatable {
        let date: Date
        let inEarSeconds: Int
        let outOfCaseSeconds: Int

        var id: Date { date }

        func seconds(_ metric: Metric) -> Int {
            metric == .inEar ? inEarSeconds : outOfCaseSeconds
        }
    }

    private(set) var days: [Day] = []
    private(set) var isLoading = false
    private(set) var errorText: String?

    private let service: EarService

    init(service: EarService) { self.service = service }

    /// Dates come back as plain `yyyy-MM-dd` strings keyed to the tracking
    /// time zone, so they are read back in that zone rather than the device's.
    private static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: EarService.defaultTimeZone)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    func load(days count: Int = 7) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let totals = try await service.dailyTotals(days: count)
            days = totals.compactMap { total in
                guard let date = Self.dayParser.date(from: total.day) else { return nil }
                return Day(date: date,
                           inEarSeconds: total.inEarSeconds,
                           outOfCaseSeconds: total.outOfCaseSeconds)
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - Derived figures

    func total(_ metric: Metric) -> Int {
        days.reduce(0) { $0 + $1.seconds(metric) }
    }

    /// Days that actually recorded something.
    ///
    /// Averaging across all seven would understate things badly while the
    /// history is still filling up: one tracked day out of seven would read as
    /// a seventh of its real figure. Averaging over days with data says
    /// something true, and the caption reports how many that is.
    func daysWithData(_ metric: Metric) -> Int {
        days.filter { $0.seconds(metric) > 0 }.count
    }

    func dailyAverage(_ metric: Metric) -> Int {
        let counted = daysWithData(metric)
        guard counted > 0 else { return 0 }
        return total(metric) / counted
    }

    func best(_ metric: Metric) -> Day? {
        days.max { $0.seconds(metric) < $1.seconds(metric) }
    }
}

struct WeeklyView: View {
    @State private var model: WeekModel
    @State private var metric: WeekModel.Metric = .inEar
    @State private var selectedDate: Date?

    init(service: EarService) {
        _model = State(initialValue: WeekModel(service: service))
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: EarService.defaultTimeZone) ?? .current
        return c
    }

    private var selectedDay: WeekModel.Day? {
        guard let selectedDate else { return nil }
        return model.days.first { calendar.isDate($0.date, inSameDayAs: selectedDate) }
    }

    var body: some View {
        List {
            Section {
                header
                chart
            }

            Section("Each day") {
                ForEach(model.days.reversed()) { day in
                    dayRow(day)
                }
            }

            if let errorText = model.errorText {
                Section {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                }
            }

            Section {
                Text("Totals reset at midnight. A session running through midnight is split between the two days, so nothing is lost or counted twice.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Last 7 days")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Picker("Metric", selection: $metric) {
                    ForEach(WeekModel.Metric.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let day = selectedDay {
                Text(day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(day.seconds(metric).asHoursAndMinutes)
                    .font(.system(.largeTitle, design: .rounded).bold())
                    .contentTransition(.numericText())
            } else {
                Text("Daily average")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(model.dailyAverage(metric).asHoursAndMinutes)
                    .font(.system(.largeTitle, design: .rounded).bold())
                    .contentTransition(.numericText())
                Text(averageCaption)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowSeparator(.hidden)
    }

    private var averageCaption: String {
        let counted = model.daysWithData(metric)
        switch counted {
        case 0: return "No data yet"
        case 1: return "Across 1 day with data · \(model.total(metric).asHoursAndMinutes) total"
        default: return "Across \(counted) days with data · \(model.total(metric).asHoursAndMinutes) total"
        }
    }

    // MARK: - Chart

    private var maxHours: Double {
        let peak = model.days.map { Double($0.seconds(metric)) / 3600 }.max() ?? 0
        return max(peak * 1.25, 1)
    }

    private var chart: some View {
        Chart(model.days) { day in
            BarMark(
                x: .value("Day", day.date, unit: .day),
                y: .value("Hours", Double(day.seconds(metric)) / 3600),
                width: .ratio(0.55)
            )
            .cornerRadius(6)
            .foregroundStyle(barColour(for: day))

            if model.dailyAverage(metric) > 0 {
                RuleMark(y: .value("Average", Double(model.dailyAverage(metric)) / 3600))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(.secondary.opacity(0.6))
            }
        }
        .chartYScale(domain: 0...maxHours)
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: model.days.map(\.date)) { value in
                AxisValueLabel(centered: true) {
                    if let date = value.as(Date.self) {
                        Text(date.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2)
                            .foregroundStyle(isToday(date) ? Color.accentColor : .secondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let hours = value.as(Double.self) {
                        Text("\(Int(hours))h").font(.caption2)
                    }
                }
            }
        }
        .frame(height: 190)
        .padding(.vertical, 6)
        .listRowSeparator(.hidden)
    }

    /// Today and the day you tapped stand out; the rest recede.
    private func barColour(for day: WeekModel.Day) -> Color {
        if let selectedDay { return day == selectedDay ? .accentColor : .accentColor.opacity(0.25) }
        return isToday(day.date) ? .accentColor : .accentColor.opacity(0.55)
    }

    private func isToday(_ date: Date) -> Bool {
        calendar.isDate(date, inSameDayAs: .now)
    }

    // MARK: - Rows

    @ViewBuilder
    private func dayRow(_ day: WeekModel.Day) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(isToday(day.date) ? "Today" : day.date.formatted(.dateTime.weekday(.wide)))
                    .font(.body)
                Text(day.date.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if day.seconds(metric) == 0 {
                Text("—").foregroundStyle(.tertiary)
            } else {
                Text(day.seconds(metric).asHoursAndMinutes)
                    .font(.body.monospacedDigit())
            }
        }
    }
}
