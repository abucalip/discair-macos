import Foundation
import Testing
import DiscairCore
import DiscairLibrarian
@testable import DiscairUI

/// A fake Librarian holding rule sets, so the model's sync can be driven without a network.
private final class FakeServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var store: [String: [String: Any]] = [:]
    private var log: [String] = []
    private var exports: [[String: Any]] = []
    var online = true
    var calls: [String] { lock.withLock { log } }
    var ids: Set<String> { lock.withLock { Set(store.keys) } }
    func seed(_ w: ServerSmartPlaylist) { lock.withLock { store[w.ruleID] = Self.object(w) } }

    static func object(_ w: ServerSmartPlaylist) -> [String: Any] {
        var o: [String: Any] = ["rule_id": w.ruleID, "name": w.name, "match": w.match, "order": w.order,
                                "rules": w.rules.map { ["field": $0.field, "op": $0.op, "value": $0.value] }]
        if let l = w.limit { o["limit"] = l }
        return o
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if !online { throw URLError(.notConnectedToInternet) }
        let (status, body) = try handle(request)
        return ((try? JSONSerialization.data(withJSONObject: body)) ?? Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private func handle(_ request: URLRequest) throws -> (Int, Any) {
        lock.lock(); defer { lock.unlock() }
        let method = request.httpMethod ?? "GET", path = request.url!.path
        log.append("\(method) \(path)")
        if path == "/api/playlists" {
            if method == "GET" {
                return (200, ["items": exports.map { $0.filter { $0.key != "tracks" } }])
            }
            let body = try #require(request.httpBody)
            let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let ids = try #require(payload["track_ids"] as? [String])
            let name = try #require(payload["name"] as? String)
            let playlist: [String: Any] = [
                "id": "p\(exports.count)", "name": name, "owner": "owner", "comment": "", "public": false,
                "track_count": ids.count, "tracks": ids.map { ["navidrome_id": $0, "title": $0] },
            ]
            if name == "Mix 2" { #expect(ids == ["s2", "s1", "s2"]) }
            exports.append(playlist)
            return (201, playlist)
        }
        let id = path.split(separator: "/").last.map(String.init) ?? ""
        switch method {
        case "GET": return (200, ["playlists": store.keys.sorted().map { store[$0]! }, "total": store.count])
        case "PUT":
            var o = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            o["rule_id"] = id; store[id] = o
            return (200, ["status": "created"])
        default:
            return store.removeValue(forKey: id) == nil ? (404, ["detail": "not found"]) : (200, ["deleted": true])
        }
    }
}

@MainActor
struct SmartPlaylistSyncTests {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "sync-\(UUID().uuidString)")! }
    private func librarian(_ s: FakeServer) throws -> LibrarianClient {
        try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!, credential: Credential(username: "owner", password: "s3cret-pw-1234"), transport: s)
    }
    private func model(_ d: UserDefaults) -> SmartPlaylistModel { SmartPlaylistModel(defaults: d, debounce: .milliseconds(1)) }
    private func list(_ name: String) -> SmartPlaylist { SmartPlaylist(name: name, rules: [SmartRule(field: .playedDaysAgo, op: .atLeast, value: "30")], order: .mostPlayed, limit: 25) }

    @Test func exportsOrderedSongOccurrencesThroughLibrarian() async throws {
        let server = FakeServer()
        let client = try librarian(server)
        _ = try await client.createLibraryPlaylist(name: "Mix")
        let m = model(defaults())
        await m.loadRemote(librarian: client)

        var first = SongRow(id: 1, album: 0, title: "First", artist: "A", genre: "", format: "", bitrate: "",
                            lastPlayed: "", added: "", year: 1990, plays: 0)
        first.remoteID = "s1"
        var second = first
        second.remoteID = "s2"
        await m.save(list("Mix"), songs: [second, first, second], librarian: client)
        #expect(server.calls == ["POST /api/playlists", "GET /api/playlists", "POST /api/playlists", "GET /api/playlists"])
        #expect(m.remote.map(\.name) == ["Mix", "Mix 2"])
        #expect(m.remote.last?.songCount == 3)
    }

    @Test func wireFormRoundTripsAndRejectsUnknownFields() {
        let p = list("A")
        let w = p.wire
        #expect(w.ruleID == p.id.uuidString.lowercased() && w.order == "most_played" && w.rules[0].field == "played_days_ago" && w.rules[0].op == "at_least")
        #expect(SmartPlaylist(wire: w)?.sameContent(as: p) == true)
        var unknown = w
        unknown = ServerSmartPlaylist(ruleID: w.ruleID, name: "x", match: "all", rules: [ServerSmartRule(field: "bpm", op: "equals", value: "120")], order: "random", limit: nil)
        #expect(SmartPlaylist(wire: unknown) == nil)
        #expect(SmartPlaylist(name: "n", rules: [], limit: 0).wire.limit == nil)
    }

    @Test func firstSyncUploadsLocalListsAndReplayIsQuiet() async throws {
        let server = FakeServer(), d = defaults()
        let m = model(d)
        m.update(SmartPlaylist(name: "Mine", rules: [], limit: 50).with(id: m.lists[0].id))
        await m.sync(librarian: try librarian(server))
        #expect(server.ids == [m.lists[0].id.uuidString.lowercased()])
        let puts = server.calls.filter { $0.hasPrefix("PUT") }.count
        await m.sync(librarian: try librarian(server))
        #expect(server.calls.filter { $0.hasPrefix("PUT") }.count == puts)
    }

    @Test func serverCopiesWinAndAnUntouchedExampleListIsDropped() async throws {
        let server = FakeServer(), d = defaults()
        let theirs = list("From the other Mac")
        server.seed(theirs.wire)
        let m = model(d)
        await m.sync(librarian: try librarian(server))
        #expect(m.lists.map(\.name) == ["From the other Mac"])
        #expect(!server.calls.contains { $0.hasPrefix("PUT") })
    }

    @Test func anUnsentLocalEditBeatsTheServerCopy() async throws {
        let server = FakeServer(), d = defaults()
        let m = model(d)
        await m.sync(librarian: try librarian(server))
        server.online = false
        var edited = m.lists[0]; edited.name = "Edited offline"
        m.update(edited)
        server.online = true
        await m.sync(librarian: try librarian(server))
        #expect(m.lists[0].name == "Edited offline")
        let m2 = model(d)
        #expect(m2.lists[0].name == "Edited offline")   // the cache survives a restart
    }

    @Test func aListDeletedElsewhereIsDroppedAndALocalDeleteReachesTheServer() async throws {
        let server = FakeServer(), d = defaults()
        let m = model(d)
        let keep = list("Keep"); m.update(keep)   // not present yet: ignored
        m.add(); m.update({ var p = m.lists.last!; p.name = "Second"; return p }())
        await m.sync(librarian: try librarian(server))
        #expect(server.ids.count == 2)
        let gone = m.lists[1]
        m.remove(gone.id)
        await m.sync(librarian: try librarian(server))
        #expect(server.ids == [m.lists[0].id.uuidString.lowercased()])
        // another Mac deletes the remaining one
        let other = server.ids.first!
        _ = try await librarian(server).deleteSmartPlaylist(id: other)
        await m.sync(librarian: try librarian(server))
        #expect(m.lists.isEmpty)
    }

    @Test func offlineSyncChangesNothing() async throws {
        let server = FakeServer(), d = defaults()
        server.online = false
        let m = model(d)
        let before = m.lists
        await m.sync(librarian: try librarian(server))
        #expect(m.lists == before && m.status != nil)
    }

    @Test func insightRuleSetsRoundTripAndAreEditableHere() async throws {
        let server = FakeServer(), d = defaults()
        server.seed(ServerSmartPlaylist(ruleID: "00000001-0000-4000-8000-00000005ba17", name: "Deep cuts", match: "all",
                                        rules: [ServerSmartRule(field: "obscurity_band", op: "not_equals", value: "deep_cut"),
                                                ServerSmartRule(field: "in_lens", op: "equals", value: "forgotten_gems")], order: "random", limit: nil))
        let m = model(d)
        await m.sync(librarian: try librarian(server))
        #expect(m.unsupportedOnServer == 0 && m.lists.map(\.name) == ["Deep cuts"])
        #expect(m.lists[0].rules.map(\.field) == [.obscurityBand, .inLens] && m.lists[0].rules[0].op == .notEquals)
        #expect(m.lists[0].wire.rules[0] == ServerSmartRule(field: "obscurity_band", op: "not_equals", value: "deep_cut"))
        #expect(!server.calls.contains { $0.hasPrefix("PUT") })
    }

    @Test func insightRulesMatchEverythingUntilTheirDataExists() {
        var s = SongRow(id: 1, album: 0, title: "T", artist: "A", genre: "", format: "", bitrate: "", lastPlayed: "", added: "", year: 1990, plays: 0)
        s.remoteID = "s1"
        let p = SmartPlaylist(name: "x", rules: [SmartRule(field: .obscurityBand, op: .equals, value: "deep_cut")], order: .title)
        #expect(SmartEngine.run(p, over: [s]).count == 1)
        #expect(SmartField.inLens.operators == [.equals, .notEquals] && SmartField.inLens.isInsight && !SmartField.year.isInsight)
    }

    @Test func insightFieldsOfferTheServersChoices() {
        #expect(SmartField.obscurityBand.choices?.map(\.value) == ["mainstream", "known", "niche", "obscure"])
        #expect(SmartField.inLens.choices?.map(\.value) == ["forgotten_gems"])
        #expect(SmartField.artist.choices == nil)
        // A value set elsewhere stays visible and selectable.
        #expect(SmartField.inLens.choices(including: "future_lens").map(\.value) == ["forgotten_gems", "future_lens"])
        #expect(SmartField.inLens.choices(including: "forgotten_gems").count == 1 && SmartField.inLens.choices(including: "").count == 1)
    }

    @Test func serverSetsThisClientCannotReadAreCountedAndNeverOverwritten() async throws {
        let server = FakeServer(), d = defaults()
        server.seed(ServerSmartPlaylist(ruleID: "00000001-0000-4000-8000-00000005ba18", name: "Future", match: "all",
                                        rules: [ServerSmartRule(field: "bpm", op: "equals", value: "120")], order: "random", limit: nil))
        let m = model(d)
        await m.sync(librarian: try librarian(server))
        #expect(m.unsupportedOnServer == 1)
        #expect(server.ids.contains("00000001-0000-4000-8000-00000005ba18"))
        #expect(!server.calls.contains { $0.hasPrefix("DELETE") })
    }
}
