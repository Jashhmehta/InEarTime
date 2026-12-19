import Foundation

/// One `report_state` call waiting to be sent.
///
/// `eventID` is the idempotency key: the server does `on conflict do nothing`,
/// so replaying the same event twice is harmless.
public struct PendingReport: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var device: DeviceKind
    public var source: SourceKind
    public var state: EarState
    public var budsInEar: Int?
    public var budsInCase: Int?
    public var observedAt: Date
    public var meta: [String: String]

    public init(id: UUID = UUID(), device: DeviceKind, source: SourceKind, state: EarState,
                budsInEar: Int? = nil, budsInCase: Int? = nil,
                observedAt: Date = .now, meta: [String: String] = [:]) {
        self.id = id
        self.device = device
        self.source = source
        self.state = state
        self.budsInEar = budsInEar
        self.budsInCase = budsInCase
        self.observedAt = observedAt
        self.meta = meta
    }
}

/// Holds state changes that could not be sent, in a JSON file, and replays them
/// in order once the network is back.
///
/// Only real state changes are queued. A heartbeat is "I am alive right now",
/// which is worthless an hour later, so heartbeats are dropped when offline.
/// Known v1 limitation (CLAUDE.md): events replayed more than 3 minutes late are
/// kept as history but no longer create sessions.
public actor OfflineQueue {
    private let fileURL: URL
    private let maxItems: Int
    private var items: [PendingReport] = []
    private var loaded = false

    public init(fileURL: URL, maxItems: Int = 2000) {
        self.fileURL = fileURL
        self.maxItems = maxItems
    }

    /// The queue file lives in Application Support, which survives restarts and
    /// is not wiped like a cache folder.
    public static func defaultFileURL(appName: String = "InEarTime",
                                      device: DeviceKind) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL.temporaryDirectory
        let folder = base.appendingPathComponent(appName, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("queue-\(device.rawValue).json")
    }

    public var count: Int {
        get { load(); return items.count }
    }

    public func pending() -> [PendingReport] {
        load()
        return items
    }

    public func enqueue(_ report: PendingReport) {
        load()
        items.append(report)
        // Oldest first: if the queue overflows, drop the stalest entries.
        if items.count > maxItems {
            items.removeFirst(items.count - maxItems)
        }
        save()
    }

    /// Replay everything in order. Stops at the first failure and keeps that
    /// entry plus everything after it, so ordering is never broken.
    /// Returns how many were sent.
    @discardableResult
    public func flush(using send: @Sendable (PendingReport) async throws -> Void) async -> Int {
        load()
        var sent = 0
        while let next = items.first {
            do {
                try await send(next)
            } catch {
                break
            }
            items.removeFirst()
            sent += 1
            save()
        }
        if sent > 0 { save() }
        return sent
    }

    public func removeAll() {
        items = []
        loaded = true
        save()
    }

    // MARK: - Disk

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        items = (try? decoder.decode([PendingReport].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
