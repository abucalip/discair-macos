import DiscairLibrarian
import DiscairUI
import Foundation
import Testing

private struct FakeWorkerDiagnosticsSource: WorkerDiagnosticsSource {
    let result: Result<RuntimeDiagnostics, Error>
    func runtimeDiagnostics() async throws -> RuntimeDiagnostics {
        try result.get()
    }
}

private struct DummyError: LocalizedError {
    var errorDescription: String? { "Server offline" }
}

@Suite("WorkerDiagnosticsModel")
@MainActor
struct WorkerDiagnosticsModelTests {
    @Test("loads snapshot and classifies online health, lanes, providers, and store")
    func loadsOnlineSnapshot() async {
        let now = Date(timeIntervalSince1970: 1_700_003_700)
        let model = WorkerDiagnosticsModel(clock: { now })
        let payload = RuntimeDiagnostics(
            worker: WorkerMetrics(
                writtenAt: 1_700_003_600,
                since: 1_700_000_000,
                requests: [
                    "musicbrainz": ProviderRequestMetrics(count: 100, seconds: 12.0, outcomes: ["ok": 98, "rate_limited": 2]),
                    "deezer": ProviderRequestMetrics(count: 25, seconds: 2.0, outcomes: ["ok": 25])
                ],
                gate: [
                    "musicbrainz": ProviderGateMetrics(reservations: 100, refused: 0, waitSeconds: 15.5)
                ],
                store: [
                    "write": StoreOperationMetrics(count: 20, seconds: 0.1, slow: 1, locked: 0)
                ]
            ),
            schedule: [
                "discovery_lists": 1_700_003_100,
                "similar_precompute": 1_700_001_000
            ],
            prefetch: ["albums": 500]
        )
        model.configure(source: FakeWorkerDiagnosticsSource(result: .success(payload)))
        await model.load()

        #expect(model.phase == .loaded)
        #expect(model.health == .online)
        #expect(model.uptimeText == "1h 1m")
        #expect(model.totalProviderCalls == 125)
        #expect(model.totalGateWaitSeconds == 15.5)
        #expect(model.scheduleRows.map(\.id) == ["similar_precompute", "discovery_lists"])
        #expect(model.scheduleRows.map(\.lane) == ["Main", "Discovery"])
        #expect(model.providerRows.map(\.id) == ["musicbrainz", "deezer"])
        #expect(model.storeSummary.totalOps == 20)
        #expect(model.storeSummary.slowOps == 1)
        #expect(model.prefetchRows.count == 1)
    }

    @Test("marks snapshot stale when older than threshold")
    func marksStaleSnapshot() async {
        let now = Date(timeIntervalSince1970: 1_700_005_000)
        let model = WorkerDiagnosticsModel(clock: { now })
        let payload = RuntimeDiagnostics(worker: WorkerMetrics(writtenAt: 1_700_003_000))
        model.configure(source: FakeWorkerDiagnosticsSource(result: .success(payload)))
        await model.load()

        #expect(model.health == .stale)
    }

    @Test("surfaces load errors")
    func handlesError() async {
        let model = WorkerDiagnosticsModel()
        model.configure(source: FakeWorkerDiagnosticsSource(result: .failure(DummyError())))
        await model.load()

        #expect(model.phase == .failed("Server offline"))
        #expect(model.health == .unavailable)
    }
}
