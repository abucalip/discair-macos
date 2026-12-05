import DiscairCore
import Foundation

/// `GET /api/diagnostics/runtime`: read-only runtime counters for the web process and background worker,
/// each worker schedule entry's last run timestamp, and owned-prefetch coverage counts.
public struct RuntimeDiagnostics: Decodable, Equatable, Sendable {
    public let web: ProcessMetrics?
    public let worker: WorkerMetrics?
    public let schedule: [String: Double]
    public let prefetch: [String: Int]?

    public init(
        web: ProcessMetrics? = nil,
        worker: WorkerMetrics? = nil,
        schedule: [String: Double] = [:],
        prefetch: [String: Int]? = nil
    ) {
        self.web = web
        self.worker = worker
        self.schedule = schedule
        self.prefetch = prefetch
    }

    enum CodingKeys: String, CodingKey {
        case web, worker, schedule, prefetch
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        web = try? c.decode(ProcessMetrics.self, forKey: .web)
        worker = try? c.decode(WorkerMetrics.self, forKey: .worker)
        if let rawSchedule = try? c.decode([String: Double?].self, forKey: .schedule) {
            var clean: [String: Double] = [:]
            for (k, v) in rawSchedule {
                if let v { clean[k] = v }
            }
            schedule = clean
        } else {
            schedule = [:]
        }
        if let rawPrefetch = try? c.decode([String: Int].self, forKey: .prefetch) {
            prefetch = rawPrefetch
        } else {
            prefetch = nil
        }
    }
}

/// Runtime counters for the web process (`web` in `/api/diagnostics/runtime`).
public struct ProcessMetrics: Decodable, Equatable, Sendable {
    public let since: Double?
    public let requests: [String: ProviderRequestMetrics]
    public let gate: [String: ProviderGateMetrics]
    public let store: [String: StoreOperationMetrics]

    public init(
        since: Double? = nil,
        requests: [String: ProviderRequestMetrics] = [:],
        gate: [String: ProviderGateMetrics] = [:],
        store: [String: StoreOperationMetrics] = [:]
    ) {
        self.since = since
        self.requests = requests
        self.gate = gate
        self.store = store
    }

    enum CodingKeys: String, CodingKey { case since, requests, gate, store }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        since = try? c.decode(Double.self, forKey: .since)
        requests = (try? c.decode([String: ProviderRequestMetrics].self, forKey: .requests)) ?? [:]
        gate = (try? c.decode([String: ProviderGateMetrics].self, forKey: .gate)) ?? [:]
        store = (try? c.decode([String: StoreOperationMetrics].self, forKey: .store)) ?? [:]
    }
}

/// Last saved runtime snapshot from the background worker (`worker` in `/api/diagnostics/runtime`).
public struct WorkerMetrics: Decodable, Equatable, Sendable {
    public let writtenAt: Double?
    public let since: Double?
    public let requests: [String: ProviderRequestMetrics]
    public let gate: [String: ProviderGateMetrics]
    public let store: [String: StoreOperationMetrics]

    public init(
        writtenAt: Double? = nil,
        since: Double? = nil,
        requests: [String: ProviderRequestMetrics] = [:],
        gate: [String: ProviderGateMetrics] = [:],
        store: [String: StoreOperationMetrics] = [:]
    ) {
        self.writtenAt = writtenAt
        self.since = since
        self.requests = requests
        self.gate = gate
        self.store = store
    }

    enum CodingKeys: String, CodingKey {
        case writtenAt = "written_at", since, requests, gate, store
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        writtenAt = try? c.decode(Double.self, forKey: .writtenAt)
        since = try? c.decode(Double.self, forKey: .since)
        requests = (try? c.decode([String: ProviderRequestMetrics].self, forKey: .requests)) ?? [:]
        gate = (try? c.decode([String: ProviderGateMetrics].self, forKey: .gate)) ?? [:]
        store = (try? c.decode([String: StoreOperationMetrics].self, forKey: .store)) ?? [:]
    }
}

/// Request counts, elapsed seconds, and outcome breakdown for a single provider.
public struct ProviderRequestMetrics: Decodable, Equatable, Sendable {
    public let count: Int
    public let seconds: Double
    public let outcomes: [String: Int]

    public init(count: Int = 0, seconds: Double = 0, outcomes: [String: Int] = [:]) {
        self.count = count
        self.seconds = seconds
        self.outcomes = outcomes
    }

    enum CodingKeys: String, CodingKey { case count, seconds, outcomes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        count = (try? c.decode(Int.self, forKey: .count)) ?? 0
        seconds = (try? c.decode(Double.self, forKey: .seconds)) ?? 0
        outcomes = (try? c.decode([String: Int].self, forKey: .outcomes)) ?? [:]
    }
}

/// Rate-limiter gate counters for a single provider.
public struct ProviderGateMetrics: Decodable, Equatable, Sendable {
    public let reservations: Int
    public let refused: Int
    public let waitSeconds: Double

    public init(reservations: Int = 0, refused: Int = 0, waitSeconds: Double = 0) {
        self.reservations = reservations
        self.refused = refused
        self.waitSeconds = waitSeconds
    }

    enum CodingKeys: String, CodingKey {
        case reservations, refused, waitSeconds = "wait_seconds"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reservations = (try? c.decode(Int.self, forKey: .reservations)) ?? 0
        refused = (try? c.decode(Int.self, forKey: .refused)) ?? 0
        waitSeconds = (try? c.decode(Double.self, forKey: .waitSeconds)) ?? 0
    }
}

/// SQLite knowledge-store operation counters.
public struct StoreOperationMetrics: Decodable, Equatable, Sendable {
    public let count: Int
    public let seconds: Double
    public let slow: Int
    public let locked: Int

    public init(count: Int = 0, seconds: Double = 0, slow: Int = 0, locked: Int = 0) {
        self.count = count
        self.seconds = seconds
        self.slow = slow
        self.locked = locked
    }

    enum CodingKeys: String, CodingKey { case count, seconds, slow, locked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        count = (try? c.decode(Int.self, forKey: .count)) ?? 0
        seconds = (try? c.decode(Double.self, forKey: .seconds)) ?? 0
        slow = (try? c.decode(Int.self, forKey: .slow)) ?? 0
        locked = (try? c.decode(Int.self, forKey: .locked)) ?? 0
    }
}

extension LibrarianClient {
    /// `GET /api/diagnostics/runtime`.
    public func runtimeDiagnostics() async throws -> RuntimeDiagnostics {
        let (data, http) = try await authedSendPublic("GET", "api/diagnostics/runtime", body: nil)
        return try decodePublic(RuntimeDiagnostics.self, data, http)
    }
}
