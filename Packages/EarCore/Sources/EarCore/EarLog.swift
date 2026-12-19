import Foundation
import OSLog

/// Shared loggers. Read them back with, for example:
///   log show --last 5m --predicate 'subsystem == "com.jashmehta.ineartime"' --info --debug
///
/// `Logger` writes to the unified log rather than stdout, which is what makes
/// a menu bar app with no terminal attached debuggable after the fact.
public enum EarLog {
    public static let subsystem = "com.jashmehta.ineartime"

    public static let tracker = Logger(subsystem: subsystem, category: "tracker")
    public static let bluetooth = Logger(subsystem: subsystem, category: "bluetooth")
    public static let auth = Logger(subsystem: subsystem, category: "auth")
    public static let network = Logger(subsystem: subsystem, category: "network")
}
