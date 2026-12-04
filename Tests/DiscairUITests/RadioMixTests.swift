import DiscairAudio
import DiscairCore
import DiscairLibrarian
import DiscairNavidrome
import Foundation
import Testing
@testable import DiscairUI

private func mixFixture() throws -> [String: Any] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/radio_mix_discovery.json").standardized
    return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

private actor MixTransport: HTTPTransport {
    private(set) var requests: [String] = []
    private(set) var bodies: [Data?] = []
    private var payload: [String: Any]
    private var status = 200
    private var downloadResult = #"{"ok":true,"status":"requested","artist":"Band","job_album":"Two (song on Resolved)"}"#
    private var hold = false
    private var held: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?
    private var waiting = false
    private var requireLogin: Bool

    init(requireLogin: Bool = false) throws { payload = try mixFixture(); self.requireLogin = requireLogin }
    func setState(_ state: String, owned: Int? = 2, kind: String = "discovery") {
        payload["state"] = state; payload["owned_count"] = owned.map { $0 as Any } ?? NSNull(); payload["kind"] = kind
    }
    func fail(_ status: Int) { self.status = status }
    func outcome(_ body: String) { downloadResult = body }
    func holdNext() { hold = true }
    func waitUntilHeld() async { if !waiting { await withCheckedContinuation { started = $0 } } }
    func release() { held?.resume(); held = nil; waiting = false }
    func confirmOwned() {
        var tracks = payload["tracks"] as! [[String: Any]]
        tracks[1]["match_state"] = "owned"; tracks[1]["song_id"] = "two"
        payload["tracks"] = tracks; payload["owned_count"] = 3
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        requests.append("\(request.httpMethod ?? "") \(url.path)")
        bodies.append(request.httpBody)
        let body: Data
        let code: Int
        if requireLogin {
            requireLogin = false; code = 401; body = Data()
        } else if url.path == "/api/auth/login" {
            code = 200; body = Data()
        } else {
            code = status
            if status != 200 { body = Data(#"{"detail":"Mix temporarily unavailable."}"#.utf8) }
            else if url.path.hasSuffix("/download") { body = Data(downloadResult.utf8) }
            else if url.path == "/api/radio-mixes" && request.httpMethod == "GET" {
                let item: [String: Any] = [
                    "preview_id": payload["preview_id"] ?? "0123456789abcdef0123456789abcdef",
                    "kind": payload["kind"] ?? "discovery",
                    "title": payload["title"] ?? "Saved Mix",
                    "pinned": true, "auto_export": true, "saved": false,
                    "status": "collecting", "total_count": 3, "owned_count": 2, "missing_count": 1,
                ]
                body = try JSONSerialization.data(withJSONObject: ["items": [item], "index_state": "fresh"])
            } else if url.path.hasSuffix("/pin") {
                payload["pinned"] = true; payload["auto_export"] = true; payload["status"] = "collecting"
                let item: [String: Any] = [
                    "preview_id": payload["preview_id"] ?? "0123456789abcdef0123456789abcdef",
                    "kind": payload["kind"] ?? "discovery",
                    "title": payload["title"] ?? "Saved Mix",
                    "pinned": true, "auto_export": true, "saved": false,
                    "status": "collecting", "total_count": 3, "owned_count": 2, "missing_count": 1,
                ]
                body = try JSONSerialization.data(withJSONObject: item)
            } else if url.path.hasSuffix("/save") {
                payload["saved"] = true; payload["playlist_id"] = "pl-9"; payload["status"] = "exported"
                body = Data(#"{"state":"saved","playlist_id":"pl-9","saved_count":2}"#.utf8)
            } else if request.httpMethod == "DELETE" {
                payload["pinned"] = false; payload["auto_export"] = false
                let id = payload["preview_id"] as? String ?? "0123456789abcdef0123456789abcdef"
                body = Data(#"{"deleted":true,"preview_id":""#.utf8 + Data(id.utf8) + Data(#""}"#.utf8))
            } else { body = try JSONSerialization.data(withJSONObject: payload) }
            if hold {
                hold = false; waiting = true
                await withCheckedContinuation { continuation in
                    held = continuation; started?.resume(); started = nil
                }
            }
        }
        return (body, try #require(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)))
    }

    nonisolated func client() throws -> LibrarianClient {
        try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!,
                            credential: Credential(username: "owner", password: "fixture"), transport: self)
    }
}

@MainActor struct RadioMixTests {
    private let request = RadioMixRequest(kind: .discovery, tag: "jazz", mode: "hard")

    private func loaded(_ transport: MixTransport) async throws -> RadioMixModel {
        let model = RadioMixModel()
        model.configure(librarian: try transport.client())
        model.open(request)
        await model.generate(request)
        return model
    }

    @Test func authenticatedPreviewAndStoredDownloadNeverSendEditableMetadata() async throws {
        let transport = try MixTransport(requireLogin: true)
        let model = try await loaded(transport)
        let mix = try #require(model.mix)
        #expect(mix.tracks.map(\.position) == [0, 1, 2, 3, 4])
        #expect(RadioMixModel.playbackItems(mix).map(\.songID) == ["one", "one"])
        #expect(RadioMixModel.playbackItems(mix).first?.duration == 180)
        await model.download(position: 1, jobs: [])
        let paths = await transport.requests
        #expect(paths == ["POST /api/radio-mixes/preview", "POST /api/auth/login", "POST /api/radio-mixes/preview",
                          "POST /api/radio-mixes/\(String(repeating: "a", count: 32))/tracks/1/download",
                          "GET /api/radio-mixes/\(String(repeating: "a", count: 32))"])
        let bodies = await transport.bodies
        let encoded = try #require(bodies[0])
        let body = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(body["kind"] as? String == "discovery")
        #expect(body["tag"] as? String == "jazz")
        #expect(body["mode"] as? String == "hard")
        #expect(body["artist_mbid"] == nil)
        #expect(bodies[3] == nil)
        await model.download(position: 1, jobs: [])
        #expect(await transport.requests == paths)
    }

    @Test(arguments: ["empty", "unconfigured", "index_unavailable", "ready"])
    func unavailableOwnershipAndEmptyResultsPreserveQueue(_ state: String) async throws {
        let transport = try MixTransport()
        await transport.setState(state, owned: state == "ready" ? nil : 0, kind: "artist")
        let model = RadioMixModel()
        model.configure(librarian: try transport.client())
        let request = RadioMixRequest(kind: .artist, artistMBID: "51fba9f6-40b4-4be9-8ea1-251b6db085a4")
        model.open(request)
        let player = PlayerModel(output: FakeOutput(), defaults: UserDefaults(suiteName: "discair-lb21-\(UUID().uuidString)")!)
        player.playInOrder([QueueItem(songID: "existing", title: "Existing", artist: "Band")])
        player.toggleShuffle()
        await model.generate(request, player: player)
        #expect(player.queue.items.map(\.songID) == ["existing"])
        #expect(player.queue.shuffle)
        #expect(model.notice != nil)
    }

    @Test func artistSuccessStartsOrderedQueueAndHTTPFailurePreservesIt() async throws {
        let transport = try MixTransport()
        await transport.setState("ready", kind: "artist")
        let model = RadioMixModel()
        model.configure(librarian: try transport.client())
        let request = RadioMixRequest(kind: .artist, artistMBID: "51fba9f6-40b4-4be9-8ea1-251b6db085a4", familiarity: "deep_cuts")
        model.open(request)
        let player = PlayerModel(output: FakeOutput(), defaults: UserDefaults(suiteName: "discair-lb21-\(UUID().uuidString)")!)
        await model.generate(request, player: player)
        #expect(player.queue.items.map(\.songID) == ["one", "one"])
        #expect(!player.queue.shuffle)
        await transport.fail(503)
        await model.generate(request, player: player)
        #expect(player.queue.items.map(\.songID) == ["one", "one"])
        #expect(model.notice != nil)
        #expect(!model.loading)
    }

    @Test func onlyMissingRowsDownloadAndImportedWaitsForIndex() async throws {
        let transport = try MixTransport()
        let model = try await loaded(transport)
        let baseline = await transport.requests.count
        for position in [0, 2, 3, 4, 99] { await model.download(position: position, jobs: []) }
        #expect(await transport.requests.count == baseline)
        await transport.outcome(#"{"ok":false,"status":"imported","artist":"Band","job_album":"Two (song on Resolved)"}"#)
        await model.download(position: 1, jobs: [])
        let row = try #require(model.mix?.tracks[1])
        #expect(model.downloadState(row, jobs: []) == .requested("Imported · waiting for library scan"))
        let beforeScan = try #require(model.mix)
        #expect(RadioMixModel.playbackItems(beforeScan).map(\.songID) == ["one", "one"])
        await transport.confirmOwned()
        await model.refresh()
        let afterScan = try #require(model.mix)
        #expect(RadioMixModel.playbackItems(afterScan).map(\.songID) == ["one", "two", "one"])
    }

    @Test func serverRefusalCanRetryAndRefreshFailureRetainsRows() async throws {
        let transport = try MixTransport()
        let model = try await loaded(transport)
        await transport.fail(409)
        await model.download(position: 1, jobs: [])
        let row = try #require(model.mix?.tracks[1])
        guard case .failed = model.downloadState(row, jobs: []) else { Issue.record("Refusal hidden"); return }
        await model.refresh()
        #expect(model.mix?.tracks.count == 5)
        #expect(model.notice != nil)
        await transport.fail(200)
        await model.download(position: 1, jobs: [])
        guard case .requested = model.downloadState(row, jobs: []) else { Issue.record("Retry did not succeed"); return }
    }

    @Test func profileChangeDropsLatePreviewWithoutPlaying() async throws {
        let transport = try MixTransport()
        let model = RadioMixModel()
        let request = RadioMixRequest(kind: .artist, artistMBID: "51fba9f6-40b4-4be9-8ea1-251b6db085a4")
        model.configure(librarian: try transport.client()); model.open(request)
        let player = PlayerModel(output: FakeOutput(), defaults: UserDefaults(suiteName: "discair-lb21-\(UUID().uuidString)")!)
        await transport.holdNext()
        let pending = Task { await model.generate(request, player: player) }
        await transport.waitUntilHeld()
        model.configure(librarian: nil)
        await transport.release(); await pending.value
        #expect(model.mix == nil)
        #expect(!model.isPresented)
        #expect(!model.loading)
        #expect(player.queue.items.isEmpty)
    }

    @Test func duplicateDownloadsCoalesceAndCloseDropsLateResult() async throws {
        let transport = try MixTransport()
        let model = try await loaded(transport)
        await transport.holdNext()
        let pending = Task { await model.download(position: 1, jobs: []) }
        await transport.waitUntilHeld()
        let count = await transport.requests.count
        await model.download(position: 1, jobs: [])
        #expect(await transport.requests.count == count)
        model.close()
        await transport.release(); await pending.value
        #expect(model.downloads.isEmpty)
        #expect(model.mix == nil)
    }

    @Test func artistSeedRetainsNavidromeMusicBrainzIdentity() {
        let library = LibraryModel()
        let mbid = "51fba9f6-40b4-4be9-8ea1-251b6db085a4"
        library.apply(newest: [], first: [], artists: [
            NavidromeArtist(id: "artist-1", name: "Band", albumCount: 1, coverArt: nil, musicBrainzId: mbid),
        ], picks: [])
        #expect(library.artist(named: "Band")?.musicBrainzID == mbid)
    }

    @Test func malformedSongIDsNeverEnterPlayback() throws {
        var payload = try mixFixture()
        var rows = try #require(payload["tracks"] as? [[String: Any]])
        rows[0]["song_id"] = "../unsafe"
        rows[2]["song_id"] = ""
        payload["tracks"] = rows
        let mix = try JSONDecoder().decode(RadioMix.self, from: JSONSerialization.data(withJSONObject: payload))
        #expect(RadioMixModel.playbackItems(mix).isEmpty)
    }

    @Test func regenerationDiscardsAnOlderSuccessfulResponse() async throws {
        let transport = try MixTransport()
        let model = RadioMixModel()
        model.configure(librarian: try transport.client()); model.open(request)
        await transport.holdNext()
        let old = Task { await model.generate(request) }
        await transport.waitUntilHeld()
        await transport.setState("empty", owned: 0)
        await model.generate(.init(kind: .discovery, tag: "ambient"))
        await transport.release(); await old.value
        #expect(model.mix?.state == "empty")
        #expect(model.request?.tag == "ambient")
    }

    @Test func sharedProgressUsesServerJobIdentityAndAllowsFailedJobRetry() async throws {
        let transport = try MixTransport()
        let model = try await loaded(transport)
        await model.download(position: 1, jobs: [])
        let row = try #require(model.mix?.tracks[1])
        func job(_ status: String, album: String = "Two (song on Resolved)") throws -> Acquisition {
            let data = try JSONSerialization.data(withJSONObject: [
                "artist": "Band", "album": album, "status": status,
                "details": ["live_progress": ["available": true, "percent": 42]],
            ])
            return try JSONDecoder().decode(Acquisition.self, from: data)
        }
        #expect(model.downloadState(row, jobs: [try job("downloading")]) == .requested("Downloading 42%"))
        #expect(model.downloadState(row, jobs: [try job("imported")]) == .requested("Imported · waiting for library scan"))
        #expect(model.downloadState(row, jobs: [try job("downloading", album: "Unrelated")]) == .requested("Requested"))
        let failed = try job("no_matches")
        guard case .failed = model.downloadState(row, jobs: [failed]) else { Issue.record("Failure hidden"); return }
        let before = await transport.requests.count
        await model.download(position: 1, jobs: [failed])
        #expect(await transport.requests.count == before + 2)
    }

    @Test func rendersDiscoveryMixAndDiscoverShelf() async throws {
        let transport = try MixTransport()
        let state = AppState(screen: .discover, output: FakeOutput())
        state.radioMix.configure(librarian: try transport.client())
        state.radioMix.open(request)
        await state.radioMix.generate(request)
        let renderer = CupertinoPagesRenderTests()
        try renderer.render("radio-mix", width: 700, height: 600, CupertinoRadioMix(state: state)) { _ in }
        try renderer.render("radio-mix-shelf", width: 700, height: 300, CupertinoMixShelf(state: state)) { _ in }
    }

    @Test func fallsBackToLegacyRoutesWhenPreviewEndpointReturns404() async throws {
        actor FallbackTransport: HTTPTransport {
            private(set) var paths: [String] = []
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                let url = try #require(request.url)
                paths.append("\(request.httpMethod ?? "") \(url.path)?\(url.query ?? "")")
                let code: Int
                let body: Data
                switch url.path {
                case "/api/radio-mixes/preview":
                    code = 404
                    body = Data(#"{"detail":"Not Found"}"#.utf8)
                case "/api/artist-radio":
                    code = 200
                    body = Data(#"{"state":"ready","tracks":[{"song_id":"s1","title":"Song One","artist":"Band","album":"Album","duration":180.5,"recording_mbid":"11111111-1111-1111-1111-111111111111","owned":true}]}"#.utf8)
                case "/api/discovery/lb-radio":
                    code = 200
                    body = Data(#"{"state":"ready","total_count":2,"owned_count":1,"tracks":[{"position":0,"recording_mbid":null,"title":"Owned","artist":"Band","album":"Album","duration_ms":120000,"match_state":"owned","song_id":"s2"},{"position":1,"recording_mbid":null,"title":"Missing","artist":"Band","album":null,"duration_ms":90000,"match_state":"missing","song_id":null}]}"#.utf8)
                default:
                    code = 500
                    body = Data()
                }
                return (body, try #require(HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)))
            }
        }

        let transport = FallbackTransport()
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!,
                                         credential: Credential(username: "owner", password: "fixture"),
                                         transport: transport)
        let model = RadioMixModel()
        model.configure(librarian: client)

        let artistReq = RadioMixRequest(kind: .artist, artistMBID: "22222222-2222-2222-2222-222222222222")
        model.open(artistReq)
        await model.generate(artistReq)
        #expect(model.notice == nil)
        #expect(model.mix?.previewID == nil)
        #expect(model.mix?.ownedCount == 1)
        #expect(RadioMixModel.playbackItems(try #require(model.mix)).map(\.songID) == ["s1"])
        #expect(model.mix?.tracks.first?.durationMs == 180500)

        let discoveryReq = RadioMixRequest(kind: .discovery, artistMBID: "22222222-2222-2222-2222-222222222222")
        model.open(discoveryReq)
        await model.generate(discoveryReq)
        #expect(model.notice == nil)
        #expect(model.mix?.previewID == nil)
        #expect(model.mix?.ownedCount == 1)
        #expect(model.mix?.totalCount == 2)
        #expect(RadioMixModel.playbackItems(try #require(model.mix)).map(\.songID) == ["s2"])
        let recorded = await transport.paths
        #expect(recorded.contains(where: { $0.hasPrefix("GET /api/artist-radio?") }))
        #expect(recorded.contains(where: { $0.hasPrefix("GET /api/discovery/lb-radio?") }))
    }

    @Test func playbackItemsPopulateArtworkAndMatchedAlbumID() throws {
        let mix = RadioMix(
            state: "ready",
            kind: "artist",
            totalCount: 3,
            ownedCount: 3,
            tracks: [
                PlaylistInboxTrack(position: 0, title: "Song A", artist: "Talk Talk", album: "Spirit of Eden",
                                   durationMs: 240_000, matchState: "owned", songID: "song-a"),
                PlaylistInboxTrack(position: 1, title: "Song B", artist: "Portishead", album: "Dummy",
                                   durationMs: 210_000, matchState: "owned", songID: "song-b"),
                PlaylistInboxTrack(position: 2, title: "Song C", artist: "Unmatched", album: "Other",
                                   durationMs: 180_000, matchState: "owned", songID: "song-c"),
            ]
        )
        let albums = try JSONDecoder().decode([NavidromeAlbum].self, from: Data(#"""
        [
          {"id":"alb-1","name":"Spirit of Eden","artist":"Talk Talk","artistId":"ar-1","coverArt":"al-alb-1_hash","songCount":6,"duration":2400,"year":1988},
          {"id":"alb-2","name":"Dummy","artist":"Portishead","artistId":"ar-2","songCount":11,"duration":2900,"year":1994}
        ]
        """#.utf8))

        let items = RadioMixModel.playbackItems(mix, albums: albums)
        #expect(items.count == 3)
        // Matched album with coverArt: uses albumID + album coverArt.
        #expect(items[0].albumID == "alb-1")
        #expect(items[0].coverArt == "al-alb-1_hash")
        // Matched album without coverArt: keeps albumID and falls back to song `mf-<songID>`.
        #expect(items[1].albumID == "alb-2")
        #expect(items[1].coverArt == "mf-song-b")
        // Unmatched track (or empty album list): still gets `mf-<songID>` so Navidrome serves cover art.
        #expect(items[2].albumID == nil)
        #expect(items[2].coverArt == "mf-song-c")

        let withoutLibrary = RadioMixModel.playbackItems(mix)
        #expect(withoutLibrary.map(\.coverArt) == ["mf-song-a", "mf-song-b", "mf-song-c"])
    }

    @Test func savedMixesPinExportAndUnpin() async throws {
        let transport = try MixTransport()
        let model = try await loaded(transport)
        await model.pinCurrent(autoExport: true)
        #expect(model.mix?.pinned == true)
        #expect(model.savedMixes.count == 1)
        #expect(model.savedMixes[0].status == "collecting")

        await model.exportCurrentToNavidrome()
        #expect(model.mix?.saved == true)
        #expect(model.mix?.playlistID == "pl-9")
        #expect(model.actionMessage?.contains("Exported 2") == true)

        let id = try #require(model.mix?.previewID)
        await model.unpin(id: id)
        #expect(model.savedMixes.isEmpty)
        #expect(RadioMixModel.statusLabel("collecting", owned: 2, total: 3) == "Collecting · 2 of 3 owned")
        #expect(RadioMixModel.statusLabel("ready", owned: 3, total: 3) == "Ready · 3 of 3 owned")
        #expect(RadioMixModel.statusLabel("exported", owned: 3, total: 3) == "Exported to Navidrome")
    }
}
