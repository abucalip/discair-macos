import DiscairLibrarian
import Foundation
import Testing

@Suite("RuntimeDiagnostics decoding")
struct RuntimeDiagnosticsTests {
    @Test("decodes full /api/diagnostics/runtime payload")
    func decodesFullPayload() throws {
        let json = """
        {
          "web": {
            "since": 1700000000.0,
            "requests": { "navidrome": { "count": 5, "seconds": 0.4, "outcomes": { "ok": 5 } } },
            "gate": {},
            "store": { "read": { "count": 10, "seconds": 0.05, "slow": 0, "locked": 0 } }
          },
          "worker": {
            "written_at": 1700003600.0,
            "since": 1700000000.0,
            "requests": {
              "musicbrainz": {
                "count": 120,
                "seconds": 18.5,
                "outcomes": { "ok": 118, "rate_limited": 2 }
              }
            },
            "gate": {
              "musicbrainz": { "reservations": 120, "refused": 1, "wait_seconds": 41.2 }
            },
            "store": {
              "write": { "count": 40, "seconds": 0.2, "slow": 1, "locked": 0 }
            }
          },
          "schedule": {
            "daily_maintenance": 1700001000.0,
            "discovery_lists": 1700003000.0,
            "null_entry": null
          },
          "prefetch": {
            "artists": 240,
            "albums": 1200
          }
        }
        """
        let decoded = try JSONDecoder().decode(RuntimeDiagnostics.self, from: Data(json.utf8))
        #expect(decoded.worker?.writtenAt == 1700003600.0)
        #expect(decoded.worker?.requests["musicbrainz"]?.count == 120)
        #expect(decoded.worker?.requests["musicbrainz"]?.outcomes["rate_limited"] == 2)
        #expect(decoded.worker?.gate["musicbrainz"]?.waitSeconds == 41.2)
        #expect(decoded.worker?.store["write"]?.slow == 1)
        #expect(decoded.schedule["daily_maintenance"] == 1700001000.0)
        #expect(decoded.schedule["null_entry"] == nil)
        #expect(decoded.prefetch?["albums"] == 1200)
    }

    @Test("decodes empty/null worker and prefetch safely")
    func decodesMinimalPayload() throws {
        let json = """
        { "web": {}, "worker": null, "schedule": {}, "prefetch": null }
        """
        let decoded = try JSONDecoder().decode(RuntimeDiagnostics.self, from: Data(json.utf8))
        #expect(decoded.worker == nil)
        #expect(decoded.schedule.isEmpty)
        #expect(decoded.prefetch == nil)
    }
}
