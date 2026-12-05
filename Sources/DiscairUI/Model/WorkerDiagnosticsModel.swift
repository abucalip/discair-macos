import DiscairCore
import DiscairLibrarian
import Foundation
import Observation

/// What the Worker diagnostics tab asks of the Librarian. `LibrarianClient` is the real one; tests pass a fake.
public protocol WorkerDiagnosticsSource: Sendable {
    func runtimeDiagnostics() async throws -> RuntimeDiagnostics
}
extension LibrarianClient: WorkerDiagnosticsSource {}

/// Settings › Worker: read-only diagnostics from `/api/diagnostics/runtime` (worker snapshot, scheduled jobs,
/// provider traffic & gate waits, SQLite store health, and owned-prefetch coverage). Loaded when the tab opens
/// and on manual Refresh; nothing polls.
@MainActor
@Observable
public final class WorkerDiagnosticsModel {
    public enum Phase: Equatable { case idle, loading, loaded, failed(String) }

    public enum WorkerHealth: Equatable, Sendable {
        case online
        case stale
        case unavailable

        public var label: String {
            switch self {
            case .online: "Online"
            case .stale: "Stale snapshot"
            case .unavailable: "No worker snapshot"
            }
        }
    }

    public struct ScheduleRow: Equatable, Identifiable, Sendable {
        public let id: String
        public let lane: String
        public let lastRun: Date?

        public init(id: String, lane: String, lastRun: Date?) {
            self.id = id
            self.lane = lane
            self.lastRun = lastRun
        }
    }

    public struct ProviderRow: Equatable, Identifiable, Sendable {
        public let id: String
        public let count: Int
        public let okCount: Int
        public let errorCount: Int
        public let rateLimitedCount: Int
        public let timeoutCount: Int
        public let notFoundCount: Int
        public let seconds: Double
        public let gateWaitSeconds: Double
        public let gateRefused: Int
    }

    public struct StoreSummary: Equatable, Sendable {
        public let totalOps: Int
        public let averageMs: Double
        public let slowOps: Int
        public let lockedOps: Int
        public let operations: [(name: String, metrics: StoreOperationMetrics)]

        public static func == (lhs: StoreSummary, rhs: StoreSummary) -> Bool {
            lhs.totalOps == rhs.totalOps
                && lhs.averageMs == rhs.averageMs
                && lhs.slowOps == rhs.slowOps
                && lhs.lockedOps == rhs.lockedOps
                && lhs.operations.count == rhs.operations.count
                && zip(lhs.operations, rhs.operations).allSatisfy { $0.name == $1.name && $0.metrics == $1.metrics }
        }
    }

    /// Worker saves its runtime snapshot every 300 s; treat anything older than 660 s as stale.
    public static let staleThresholdSeconds: TimeInterval = 660

    private static let mainLaneJobs: Set<String> = [
        "daily_maintenance", "insights_refresh", "owned_prefetch", "similar_precompute"
    ]
    private static let knownMainOrder = [
        "daily_maintenance", "insights_refresh", "owned_prefetch", "similar_precompute"
    ]
    private static let knownDiscoveryOrder = [
        "playlist_inbox_refresh", "discovery_lists", "lens_lists", "local_mix_refresh",
        "playlist_reconcile", "radio_mix_finalize", "artist_crosswalk_refresh", "edition_identity_refresh"
    ]

    public private(set) var phase: Phase = .idle
    public private(set) var diagnostics: RuntimeDiagnostics?

    @ObservationIgnored private var source: (any WorkerDiagnosticsSource)?
    @ObservationIgnored private let clock: () -> Date

    public init(clock: @escaping () -> Date = Date.init) {
        self.clock = clock
    }

    public func configure(source: (any WorkerDiagnosticsSource)?) {
        self.source = source
        if source == nil {
            phase = .idle
            diagnostics = nil
        }
    }

    public func load() async {
        guard let source else { return }
        phase = .loading
        do {
            diagnostics = try await source.runtimeDiagnostics()
            phase = .loaded
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: Derived presentation

    public var health: WorkerHealth {
        guard let writtenAt = diagnostics?.worker?.writtenAt else { return .unavailable }
        let age = clock().timeIntervalSince1970 - writtenAt
        return (age >= 0 && age <= Self.staleThresholdSeconds) ? .online : .stale
    }

    public var snapshotAgeText: String {
        guard let writtenAt = diagnostics?.worker?.writtenAt else { return "Never" }
        let age = max(0, clock().timeIntervalSince1970 - writtenAt)
        return Self.formatDuration(age) + " ago"
    }

    public var uptimeText: String {
        guard let since = diagnostics?.worker?.since else { return "—" }
        let up = max(0, clock().timeIntervalSince1970 - since)
        return Self.formatDuration(up)
    }

    public var totalProviderCalls: Int {
        diagnostics?.worker?.requests.values.reduce(0) { $0 + $1.count } ?? 0
    }

    public var okRateText: String {
        let total = totalProviderCalls
        guard total > 0 else { return "—" }
        let ok = diagnostics?.worker?.requests.values.reduce(0) { $0 + ($1.outcomes["ok"] ?? 0) } ?? 0
        let pct = (Double(ok) / Double(total)) * 100.0
        return String(format: "%.1f%% ok", pct)
    }

    public var totalGateWaitSeconds: Double {
        diagnostics?.worker?.gate.values.reduce(0.0) { $0 + $1.waitSeconds } ?? 0.0
    }

    public var scheduleRows: [ScheduleRow] {
        guard let schedule = diagnostics?.schedule else { return [] }
        var seen = Set<String>()
        var rows: [ScheduleRow] = []
        for name in Self.knownMainOrder where schedule[name] != nil {
            rows.append(ScheduleRow(id: name, lane: "Main", lastRun: schedule[name].map(Date.init(timeIntervalSince1970:))))
            seen.insert(name)
        }
        for name in Self.knownDiscoveryOrder where schedule[name] != nil {
            rows.append(ScheduleRow(id: name, lane: "Discovery", lastRun: schedule[name].map(Date.init(timeIntervalSince1970:))))
            seen.insert(name)
        }
        for name in schedule.keys.sorted() where !seen.contains(name) {
            let lane = Self.mainLaneJobs.contains(name) ? "Main" : "Discovery"
            rows.append(ScheduleRow(id: name, lane: lane, lastRun: schedule[name].map(Date.init(timeIntervalSince1970:))))
        }
        return rows
    }

    public var providerRows: [ProviderRow] {
        guard let worker = diagnostics?.worker else { return [] }
        let names = Set(worker.requests.keys).union(worker.gate.keys)
        return names.map { name in
            let req = worker.requests[name] ?? ProviderRequestMetrics()
            let gate = worker.gate[name] ?? ProviderGateMetrics()
            return ProviderRow(
                id: name,
                count: req.count,
                okCount: req.outcomes["ok"] ?? 0,
                errorCount: req.outcomes["error"] ?? 0,
                rateLimitedCount: req.outcomes["rate_limited"] ?? 0,
                timeoutCount: req.outcomes["timeout"] ?? 0,
                notFoundCount: req.outcomes["not_found"] ?? 0,
                seconds: req.seconds,
                gateWaitSeconds: gate.waitSeconds,
                gateRefused: gate.refused
            )
        }
        .sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.id < rhs.id
        }
    }

    public var storeSummary: StoreSummary {
        guard let store = diagnostics?.worker?.store, !store.isEmpty else {
            return StoreSummary(totalOps: 0, averageMs: 0, slowOps: 0, lockedOps: 0, operations: [])
        }
        let sorted = store.keys.sorted().compactMap { key in
            store[key].map { (name: key, metrics: $0) }
        }
        let totalOps = sorted.reduce(0) { $0 + $1.metrics.count }
        let totalSeconds = sorted.reduce(0.0) { $0 + $1.metrics.seconds }
        let slowOps = sorted.reduce(0) { $0 + $1.metrics.slow }
        let lockedOps = sorted.reduce(0) { $0 + $1.metrics.locked }
        let avgMs = totalOps > 0 ? (totalSeconds / Double(totalOps)) * 1000.0 : 0.0
        return StoreSummary(totalOps: totalOps, averageMs: avgMs, slowOps: slowOps, lockedOps: lockedOps, operations: sorted)
    }

    public var prefetchRows: [(key: String, value: Int)] {
        guard let prefetch = diagnostics?.prefetch, !prefetch.isEmpty else { return [] }
        return prefetch.keys.sorted().compactMap { key in
            prefetch[key].map { (key: key, value: $0) }
        }
    }

    public func relativeTimeText(for date: Date?) -> String {
        guard let date else { return "Never" }
        let delta = max(0, clock().timeIntervalSince(date))
        return Self.formatDuration(delta) + " ago"
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        if total < 60 { return "\(total)s" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        let remMin = minutes % 60
        if hours < 24 { return remMin > 0 ? "\(hours)h \(remMin)m" : "\(hours)h" }
        let days = hours / 24
        let remHours = hours % 24
        return remHours > 0 ? "\(days)d \(remHours)h" : "\(days)d"
    }
}
