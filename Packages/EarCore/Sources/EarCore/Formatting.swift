import Foundation

public extension Int {
    /// Seconds as "5h 42m", or "42m" under an hour, for the menu bar title.
    var asHoursAndMinutes: String {
        let total = Swift.max(0, self)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    /// Seconds as "5:42:07", for the detail panel.
    var asClock: String {
        let total = Swift.max(0, self)
        return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }
}
