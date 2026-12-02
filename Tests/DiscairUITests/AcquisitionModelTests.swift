import DiscairCore
import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

private final class RouteTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var sentRequests: [(path: String, body: [String: Any])] = []
    var routes: [String: (Int, String)]
    init(_ routes: [String: (Int, String)]) { self.routes = routes }
    var sent: [(path: String, body: [String: Any])] { lock.withLock { sentRequests } }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url!.path
        let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
        lock.withLock { sentRequests.append((path, body)) }
        let (status, json) = routes[path] ?? (404, #"{"detail":"no route"}"#)
        return (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
struct FreshReleasesTests {
    private func release(owned: Bool?, upcoming: Bool, available: Bool) throws -> FreshRelease {
        let json = """
        {
            "release_group_mbid": "00000000-0000-4000-8000-000000000003",
            "artist": "Fixture Artist", "album": "Fixture Release", "release_date": "2027", "primary_type": "Single",
            "upcoming": \(upcoming), "owned": \(owned.map { String($0) } ?? "null"),
            "album_id": \(owned == true ? #""nav-album""# : "null"),
            "label": "\(owned == true ? "Owned" : upcoming ? "Upcoming" : "Out now")",
            "acquisition_available": \(available)
        }
        """
        return try JSONDecoder().decode(FreshRelease.self, from: Data(json.utf8))
    }

    @Test func ownedReleaseOpensTheExactLibraryAlbum() throws {
        let release = try release(owned: true, upcoming: false, available: false)
        let state = AppState(screen: .discover, output: FakeOutput())
        state.open(album: DiscoveryModel.album(for: release))
        #expect(state.screen == .album && state.albumBack == .discover)
        #expect(state.selectedAlbum.owned)
        #expect(state.selectedAlbum.remoteID == "nav-album")
    }

    @Test func upcomingReleaseOpensByReleaseGroupAndCannotRequestDownloads() async throws {
        let release = try release(owned: false, upcoming: true, available: false)
        let state = AppState(screen: .discover, output: FakeOutput())
        state.open(album: DiscoveryModel.album(for: release))
        let album = state.selectedAlbum
        #expect(state.screen == .album && state.albumBack == .discover)
        #expect(album.remoteID == nil && !album.owned)
        #expect(album.releaseGroupMBID == release.releaseGroupMBID)
        let (acquisition, transport) = try make([:])
        #expect(!acquisition.canGet(album))
        #expect(!acquisition.canGet(album, song: "Track"))
        await acquisition.get(album)
        await acquisition.getSong(album, title: "Track", trackNumber: 1)
        #expect(transport.sent.isEmpty)
    }

    @Test func onlyConfirmedAvailableUnownedReleasesExposeGet() throws {
        let available = try release(owned: false, upcoming: false, available: true)
        let partialDate = try release(owned: false, upcoming: false, available: false)
        let unknown = try release(owned: nil, upcoming: false, available: false)
        let acquisition = AcquisitionModel()
        #expect(acquisition.canGet(DiscoveryModel.album(for: available)))
        #expect(!acquisition.canGet(DiscoveryModel.album(for: partialDate)))
        #expect(!acquisition.canGet(DiscoveryModel.album(for: unknown)))
    }

    @Test func unavailableFreshReleasesLeaveMusicBrainzAvailable() async throws {
        let transport = RouteTransport([
            "/api/discovery/fresh-releases": (200, #"{"state":"unavailable","items":[],"total_count":0}"#),
            "/api/discovery/new_releases": (200, #"{"items":[{"artist":"Artist","album":"MusicBrainz release"}]}"#),
        ])
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!,
                                         credential: Credential(username: "owner", password: "pw"), transport: transport)
        let model = DiscoveryModel()
        model.configure(librarian: client)
        model.freshView = .upcoming
        let request = try #require(model.freshRequest)
        await model.loadFreshReleases(request)
        guard case .loaded(let releases) = model.freshPage else {
            Issue.record("Expected the server's unavailable state")
            return
        }
        #expect(releases.state == .unavailable)
        model.freshView = nil
        await model.load(.newReleases)
        #expect(model.page(.newReleases).albums.map(\.title) == ["MusicBrainz release"])
    }
}

@MainActor
struct CoverColorTests {
    private let endpoint = "/api/discovery/cover-color"

    @Test func selectionAndRetryLoadOnlyTheCurrentRequest() async throws {
        let transport = RouteTransport([
            endpoint: (200, #"{"color":"3b82f6","state":"unavailable","items":[],"total_count":0,"index_state":null}"#),
        ])
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!,
                                         credential: Credential(username: "owner", password: "pw"), transport: transport)
        let model = DiscoveryModel()
        model.configure(librarian: client)
        #expect(model.coverColorRequest == nil)

        model.selectCoverColor("dc2626")
        let red = try #require(model.coverColorRequest)
        model.selectCoverColor("3b82f6")
        let blue = try #require(model.coverColorRequest)
        await model.loadCoverColor(red)
        #expect(transport.sent.isEmpty)
        await model.loadCoverColor(blue)
        guard case .loaded(let first) = model.coverColorPage else {
            Issue.record("Expected unavailable results")
            return
        }
        #expect(first.state == .unavailable)

        transport.routes[endpoint] = (200, #"{"color":"3b82f6","state":"empty","items":[],"total_count":0,"index_state":null}"#)
        model.selectCoverColor(blue.hex)
        let retry = try #require(model.coverColorRequest)
        #expect(retry != blue && retry.hex == blue.hex)
        await model.loadCoverColor(retry)
        await model.loadCoverColor(retry)
        guard case .loaded(let second) = model.coverColorPage else {
            Issue.record("Expected the retry result")
            return
        }
        #expect(second.state == .empty)
        #expect(transport.sent.map(\.path) == [endpoint, endpoint])

        model.configure(librarian: nil)
        #expect(model.coverColorRequest?.hex == retry.hex && model.coverColorRequest != retry)
        if case .loading = model.coverColorPage {} else { Issue.record("Expected the old connection's results to clear") }
    }

    @Test(arguments: [true, false, nil] as [Bool?])
    func rankedResultOpensTheAlbumAndReturnsToDiscover(_ owned: Bool?) throws {
        let json = """
        {
            "release_mbid":"a1000000-0000-4000-8000-000000000001",
            "artist":"The Artist","album":"Album","cover_url":null,
            "owned":\(owned.map { String($0) } ?? "null"),
            "album_id":\(owned == true ? #""nav-album""# : "null"),
            "artist_key":"canonical artist","album_key":"canonical title"
        }
        """
        let result = try JSONDecoder().decode(CoverColorAlbum.self, from: Data(json.utf8))
        let state = AppState(screen: .discover, output: FakeOutput())
        state.discovery.selected = .coverColor
        state.discovery.selectCoverColor("3b82f6")
        state.open(album: DiscoveryModel.album(for: result))

        #expect(state.screen == .album && state.albumBack == .discover)
        #expect(state.selectedAlbum.owned == (owned == true))
        #expect(state.selectedAlbum.remoteID == (owned == true ? "nav-album" : nil))
        #expect(state.selectedAlbum.albumPageKeys == AlbumPageKeys(artist: "canonical artist", album: "canonical title"))
        #expect(state.selectedAlbum.releaseGroupMBID == nil)
        #expect(state.selectedAlbum.acquisitionRestricted == (owned == nil))
    }
}

private let ok = (200, #"{"ok":true,"status":"queued","message":"Queued for download."}"#)
private let refused = (200, #"{"ok":false,"status":"settings_required","message":"Add the slskd API key in Discovery Settings first."}"#)
private let fb = (200, #"{"ok":true}"#)
private let jobsEmpty = (200, #"{"ok":true,"acquisitions":[]}"#)

@MainActor
private func make(_ routes: [String: (Int, String)], window: Duration = .milliseconds(60)) throws -> (AcquisitionModel, RouteTransport) {
    let t = RouteTransport(routes)
    let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!,
                                     credential: Credential(username: "owner", password: "pw"), transport: t)
    let m = AcquisitionModel(undoWindow: window)
    m.configure(librarian: client)
    return (m, t)
}

/// Waits for a condition instead of a fixed sleep: the main actor is shared with the screenshot tests, so timing varies.
@MainActor
private func until(_ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
}

private let album = AlbumItem(id: 1, title: "Tago Mago", artist: "Can", year: 1971, genre: "Krautrock", format: "", owned: false, hue: 100)

@MainActor
struct AcquisitionModelTests {
    @Test func anImportedGetAsksTheAppToReloadTheLibraryOnce() async throws {
        let running = #"{"ok":true,"acquisitions":[{"artist":"Can","album":"Tago Mago","status":"downloading"}]}"#
        let done = #"{"ok":true,"acquisitions":[{"artist":"Can","album":"Tago Mago","status":"imported"}]}"#
        let (m, t) = try make(["/api/acquisitions": (200, running)])
        var reloads = 0
        m.onImported = { reloads += 1 }
        await m.refresh()
        #expect(reloads == 0)
        t.routes["/api/acquisitions"] = (200, done)
        await m.refresh()
        await m.refresh()
        #expect(reloads == 1)
        m.configure(librarian: nil)
    }

    @Test func getShowsPendingThenTheServersAnswer() async throws {
        let (m, t) = try make(["/api/acquire": ok, "/api/acquisitions": jobsEmpty])
        #expect(m.buttonLabel(for: album) == "Get" && m.canGet(album))
        await m.get(album)
        #expect(m.buttonLabel(for: album) == "Requested" && !m.canGet(album))
        #expect(m.detail(for: album) == "Queued for download.")
        let first = try #require(t.sent.first { $0.path == "/api/acquire" })
        #expect(first.body["artist"] as? String == "Can" && first.body["album"] as? String == "Tago Mago")
        #expect(first.body["auto_queue"] as? Bool == true)
    }

    @Test func aRefusalIsNotShownAsSuccess() async throws {
        let (m, _) = try make(["/api/acquire": refused, "/api/acquisitions": jobsEmpty])
        await m.get(album)
        #expect(m.buttonLabel(for: album) == "Retry" && m.canGet(album))
        #expect(m.detail(for: album).contains("slskd API key"))
    }

    @Test func aServerErrorKeepsItsText() async throws {
        let (m, _) = try make(["/api/acquire": (502, #"{"detail":"Could not search slskd for this album."}"#), "/api/acquisitions": jobsEmpty])
        await m.get(album)
        #expect(m.buttonLabel(for: album) == "Retry" && m.detail(for: album) == "Could not search slskd for this album.")
    }

    @Test func getWithoutALibrarianSaysSo() async {
        let m = AcquisitionModel()
        await m.get(album)
        #expect(m.buttonLabel(for: album) == "Retry" && m.detail(for: album).contains("Settings"))
    }

    @Test func getSongTracksItsOwnState() async throws {
        let (m, t) = try make(["/api/acquire/track": ok, "/api/acquisitions": jobsEmpty])
        await m.getSong(album, title: "Halleluhwah", trackNumber: 2)
        #expect(m.buttonLabel(for: album, song: "Halleluhwah") == "Requested")
        #expect(m.buttonLabel(for: album, song: "Paperhouse") == "Get")   // other songs and the album are untouched
        #expect(m.buttonLabel(for: album) == "Get")
        let r = try #require(t.sent.first { $0.path == "/api/acquire/track" })
        #expect(r.body["title"] as? String == "Halleluhwah" && r.body["track_number"] as? Int == 2 && r.body["year"] as? Int == 1971)
    }

    @Test func anExistingJobShowsAsRequestedAfterARestart() async throws {
        let jobs = #"{"ok":true,"acquisitions":[{"artist":"Can","album":"Tago Mago","status":"downloading","details":{"live_progress":{"available":true,"percent":64.2}}}]}"#
        let (m, _) = try make(["/api/acquisitions": (200, jobs)])
        await m.refresh()
        #expect(m.buttonLabel(for: album) == "Requested" && m.detail(for: album) == "Downloading 64%")
        #expect(m.activeCount == 1 && m.tickerText.contains("Downloading 64%: Tago Mago"))
    }

    @Test func tickerNamesWorkingQueuedImportedAndFailed() async throws {
        let jobs = #"{"ok":true,"acquisitions":[{"artist":"A","album":"One","status":"downloading"},{"artist":"B","album":"Two","status":"queued"},{"artist":"C","album":"Three","status":"imported","updated_at":5},{"artist":"D","album":"Four","status":"no_matches"}]}"#
        let (m, _) = try make(["/api/acquisitions": (200, jobs)])
        await m.refresh()
        #expect(m.tickerText == "▶ Downloading: One  ■  Queued: Two  ■  Imported: Three  ■  Failed: 1")
        #expect(AcquisitionModel().tickerText == "Pipeline: no downloads in progress")
    }

    @Test func saveSendsFeedbackAndMarksSaved() async throws {
        let (m, t) = try make(["/api/discovery/feedback": fb, "/api/acquisitions": jobsEmpty])
        await m.save(album)
        #expect(m.isSaved(album))
        #expect(t.sent.last { $0.path == "/api/discovery/feedback" }?.body["action"] as? String == "save")
    }

    @Test func aFailedSaveShowsANoticeAndStaysUnsaved() async throws {
        let (m, _) = try make(["/api/discovery/feedback": (502, #"{"detail":"Could not save discovery feedback."}"#)])
        await m.save(album)
        #expect(!m.isSaved(album) && m.notice == "Could not save: Could not save discovery feedback.")
        m.clearNotice()
        #expect(m.notice == nil)
    }

    @Test func notForMeHidesAtOnceAndSendsAfterTheUndoWindow() async throws {
        let (m, t) = try make(["/api/discovery/feedback": fb, "/api/acquisitions": jobsEmpty])
        m.notForMe(album)
        #expect(m.isHidden(album) && m.pending?.title == "Tago Mago")
        #expect(!t.sent.contains { $0.path == "/api/discovery/feedback" })   // nothing sent yet
        await until { m.pending == nil && t.sent.contains { $0.path == "/api/discovery/feedback" } }
        #expect(m.pending == nil && m.isHidden(album))
        let sent = try #require(t.sent.first { $0.path == "/api/discovery/feedback" })
        #expect(sent.body["action"] as? String == "dismiss")
    }

    @Test func undoBringsTheAlbumBackAndSendsNothing() async throws {
        let (m, t) = try make(["/api/discovery/feedback": fb, "/api/acquisitions": jobsEmpty])
        m.notForMe(album)
        m.undo()
        #expect(!m.isHidden(album) && m.pending == nil)
        try await Task.sleep(for: .milliseconds(300))   // longer than the 60 ms window: nothing may be sent
        #expect(!t.sent.contains { $0.path == "/api/discovery/feedback" })
    }

    @Test func neverSuggestSendsTheArtistActionAndHidesTheirAlbums() async throws {
        let (m, t) = try make(["/api/discovery/feedback": fb, "/api/acquisitions": jobsEmpty], window: .seconds(30))
        m.notForMe(album)
        await m.neverSuggest()
        let other = AlbumItem(id: 2, title: "Ege Bamyasi", artist: "Can", year: 1972, genre: "", format: "", owned: false, hue: 1)
        #expect(m.isHidden(other) && m.pending == nil)
        let sends = t.sent.filter { $0.path == "/api/discovery/feedback" }
        #expect(sends.count == 1 && sends[0].body["action"] as? String == "dismiss_artist")
    }

    @Test func aFailedDismissalBringsTheAlbumBackWithANotice() async throws {
        let (m, _) = try make(["/api/discovery/feedback": (502, #"{"detail":"Could not save discovery feedback."}"#), "/api/acquisitions": jobsEmpty])
        m.notForMe(album)
        await until { m.notice != nil }
        #expect(!m.isHidden(album))
        #expect(m.notice?.contains("Could not dismiss Tago Mago") == true)
    }

    @Test func flushSendsAWaitingDismissalNow() async throws {
        let (m, t) = try make(["/api/discovery/feedback": fb, "/api/acquisitions": jobsEmpty], window: .seconds(30))
        m.notForMe(album)
        await m.flush()
        #expect(m.pending == nil && t.sent.contains { $0.path == "/api/discovery/feedback" })
    }

    @Test func aSecondDismissalSendsTheFirstImmediately() async throws {
        let (m, t) = try make(["/api/discovery/feedback": fb, "/api/acquisitions": jobsEmpty], window: .seconds(30))
        m.notForMe(album)
        m.notForMe(AlbumItem(id: 3, title: "Monster Movie", artist: "Can", year: 1969, genre: "", format: "", owned: false, hue: 2))
        await until { t.sent.contains { $0.path == "/api/discovery/feedback" } }
        #expect(m.pending?.title == "Monster Movie")
        #expect(t.sent.filter { $0.path == "/api/discovery/feedback" }.count == 1)
        #expect(m.isHidden(album))
    }

    // MARK: Downloads screen

    static let sampleJobs: [Acquisition] = {
        let json = """
        {"acquisitions":[
         {"artist":"Can","album":"Tago Mago","status":"downloading","updated_at":30,"details":{"kind":"album","album_name":"Tago Mago","live_progress":{"available":true,"total_tracks":11,"completed_tracks":3,"percent":27.5,"speed_bytes_per_second":1200000}}},
         {"artist":"Neu!","album":"Neu! 75","status":"queued","updated_at":20,"details":{"kind":"album"}},
         {"artist":"Faust","album":"Zamzam (song on Faust IV)","status":"no_matches","updated_at":10,"details":{"kind":"track","album_name":"Faust IV","track_title":"Zamzam","message":"No source found."}},
         {"artist":"Talk Talk","album":"Laughing Stock","status":"imported","updated_at":5,"details":{"kind":"album"}}]}
        """
        struct P: Decodable { let acquisitions: [Acquisition] }
        return try! JSONDecoder().decode(P.self, from: Data(json.utf8)).acquisitions
    }()

    @Test func downloadsAreOrderedMovingWaitingFailedImported() {
        let m = AcquisitionModel()
        m.showJobs(Self.sampleJobs.reversed())
        #expect(m.sortedJobs.map(\.artist) == ["Can", "Neu!", "Faust", "Talk Talk"])
        #expect(m.importedCount == 1)
    }

    @Test func progressIsWordsAndAFraction() {
        let m = AcquisitionModel()
        let can = Self.sampleJobs[0]
        #expect(m.fraction(can) == 0.275)
        #expect(m.progressLine(can).hasPrefix("3 of 11 tracks · "))
        #expect(m.statusLine(can) == "Downloading 27%")
        #expect(m.fraction(Self.sampleJobs[1]) == nil && m.progressLine(Self.sampleJobs[1]).isEmpty)
        #expect(m.canSkip(can) && !m.canRetry(can))
        #expect(m.canRetry(Self.sampleJobs[2]) && !m.canSkip(Self.sampleJobs[2]))
    }

    @Test func retryOfASongAsksForThatSongOnItsAlbum() async throws {
        let (m, t) = try make(["/api/acquire/track": ok, "/api/acquisitions": jobsEmpty])
        await m.retry(Self.sampleJobs[2])
        let sent = try #require(t.sent.first { $0.path == "/api/acquire/track" })
        #expect(sent.body["title"] as? String == "Zamzam" && sent.body["album"] as? String == "Faust IV")
        #expect(m.notice == nil)
    }

    @Test func skipSourceSendsTheJob() async throws {
        let (m, t) = try make(["/api/acquisitions/skip": fb, "/api/acquisitions": jobsEmpty])
        await m.skipSource(Self.sampleJobs[0])
        #expect(t.sent.contains { $0.path == "/api/acquisitions/skip" && $0.body["artist"] as? String == "Can" })
    }

    @Test func dismissOnlyHidesTheCardAndNeverCallsTheServer() async throws {
        let suite = UserDefaults(suiteName: "discair-test-\(UUID().uuidString)")!
        let t = RouteTransport([:])
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!, credential: Credential(username: "o", password: "pw"), transport: t)
        let m = AcquisitionModel(defaults: suite)
        m.configure(librarian: client)
        m.showJobs(Self.sampleJobs)
        m.dismiss(Self.sampleJobs[2])
        #expect(m.visibleJobs.count == 3 && !m.visibleJobs.contains { $0.artist == "Faust" })
        m.dismissImported()
        #expect(m.visibleJobs.map(\.artist) == ["Can", "Neu!"])
        #expect(t.sent.filter { $0.path.contains("dismiss") }.isEmpty)
        // It stays hidden after a restart, and returns if the server changes the job.
        let again = AcquisitionModel(defaults: suite)
        again.showJobs(Self.sampleJobs)
        #expect(again.visibleJobs.count == 2)
    }

    @Test func aClearedJobComesBackWhenItChanges() {
        let m = AcquisitionModel(defaults: UserDefaults(suiteName: "discair-test-\(UUID().uuidString)")!)
        m.showJobs(Self.sampleJobs)
        m.dismiss(Self.sampleJobs[2])
        let retried = Self.sampleJobs[2]
        let json = #"{"artist":"Faust","album":"Zamzam (song on Faust IV)","status":"searching","updated_at":99,"details":{"kind":"track","track_title":"Zamzam"}}"#
        let changed = try! JSONDecoder().decode(Acquisition.self, from: Data(json.utf8))
        m.showJobs([Self.sampleJobs[0], changed])
        #expect(m.visibleJobs.contains { $0.artist == "Faust" } && retried.updatedAt == 10)
    }

    // MARK: Discover

    @Test func discoveryLoadsInServerOrderAndShowsTheServersEmptyMessage() async throws {
        let list = #"{"list":"personal","items":[{"artist":"Can","album":"Ege Bamyasi","reason":"Because."},{"artist":"Neu!","album":"Neu! 2"}]}"#
        let empty = #"{"list":"classics","items":[],"message":"No saved list yet."}"#
        let t = RouteTransport(["/api/discovery/personal": (200, list), "/api/discovery/classics": (200, empty), "/api/discovery/new_releases": (500, #"{"detail":"boom"}"#)])
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!, credential: Credential(username: "o", password: "pw"), transport: t)
        let d = DiscoveryModel()
        d.configure(librarian: client)
        await d.load(.personal)
        #expect(d.page(.personal).albums.map(\.title) == ["Ege Bamyasi", "Neu! 2"] && d.page(.personal).albums[0].reason == "Because.")
        await d.load(.classics)
        #expect(d.page(.classics).albums.isEmpty && d.page(.classics).message == "No saved list yet.")
        await d.load(.newReleases)
        #expect(d.page(.newReleases).phase == .failed("boom"))
    }

    @Test func buildingAListReadsItAfterwards() async throws {
        let t = RouteTransport(["/api/discovery/classics/refresh": fb, "/api/discovery/classics": (200, #"{"items":[{"artist":"Can","album":"Tago Mago"}]}"#)])
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!, credential: Credential(username: "o", password: "pw"), transport: t)
        let d = DiscoveryModel()
        d.configure(librarian: client)
        await d.build(.classics)
        #expect(d.page(.classics).albums.count == 1)
        #expect(t.sent.map(\.path) == ["/api/discovery/classics/refresh", "/api/discovery/classics"])
    }
}

