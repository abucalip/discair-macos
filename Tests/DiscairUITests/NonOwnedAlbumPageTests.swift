import AppKit
import DiscairCore
import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairLibrarian
@testable import DiscairUI

private actor AlbumStreamTransport: HTTPTransport {
    var requests: [URLRequest] = []
    private let responder: @Sendable (URLRequest, Int) -> (Data, Int, [String: String])

    init(_ responder: @escaping @Sendable (URLRequest, Int) -> (Data, Int, [String: String])) {
        self.responder = responder
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (data, status, headers) = responder(request, requests.count)
        let http = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        return (data, http)
    }

    func stream(_ request: URLRequest) async throws -> (AsyncThrowingStream<ServerSentEvent, Error>, HTTPURLResponse) {
        let (data, http) = try await send(request)
        let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let text = String(decoding: data, as: UTF8.self)
        let stream = AsyncThrowingStream<ServerSentEvent, Error> { continuation in
            if contentType.contains("text/event-stream") {
                var parser = SSEParser()
                for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                    if let ev = parser.feed(line: String(line)) { continuation.yield(ev) }
                }
                if let ev = parser.finish() { continuation.yield(ev) }
            } else if !text.isEmpty {
                continuation.yield(ServerSentEvent(event: nil, data: text))
            }
            continuation.finish()
        }
        return (stream, http)
    }
}

struct NonOwnedAlbumPageTests {
    @Test func sseParserSplitsEventsOnBlankLinesAndCRLF() {
        var parser = SSEParser()
        #expect(parser.feed(line: "event: section\r") == nil)
        #expect(parser.feed(line: "data: {\"section\":\"tracks\"}\r") == nil)
        let first = parser.feed(line: "\r")
        #expect(first == ServerSentEvent(event: "section", data: "{\"section\":\"tracks\"}"))

        #expect(parser.feed(line: ": keepalive") == nil)
        #expect(parser.feed(line: "event: done") == nil)
        #expect(parser.feed(line: "data: {\"partial\":false}") == nil)
        #expect(parser.finish() == ServerSentEvent(event: "done", data: "{\"partial\":false}"))
    }

    @Test func albumPagePathIncludesYearMbidAndSafeEmptyKeys() {
        let path = LibrarianClient.albumPagePath(artist: "...", album: "Kid A", year: 2000, mbid: "rg-123")
        #expect(path.hasPrefix("api/albums/_/kid%20a?"))
        #expect(path.contains("year=2000"))
        #expect(path.contains("mbid=rg-123"))
    }

    @Test func albumPageStreamDecodesIncrementalSectionsAndDone() async throws {
        let sse = """
        event: capabilities
        data: {"sources":{}}

        event: section
        data: {"section":"album","album":{"release_group_mbid":"rg-abc"}}

        event: section
        data: {"section":"tracks","items":[{"title":"Everything In Its Right Place","track_number":1,"duration_seconds":251}]}

        event: section
        data: {"section":"similar_artists","items":[{"name":"Boards of Canada","key":"boards of canada","owned":false}]}

        event: section
        data: {"section":"similar_albums","items":[{"name":"Geogaddi","artist":"Boards of Canada","year":2002,"owned":false}]}

        event: done
        data: {"partial":true}

        """
        let transport = AlbumStreamTransport { _, _ in
            (Data(sse.utf8), 200, ["Content-Type": "text/event-stream"])
        }
        let client = try LibrarianClient(
            baseURL: URL(string: "https://lib.example.ts.net")!,
            credential: Credential(username: "owner", password: "pw"),
            transport: transport
        )

        var snapshots: [AlbumPageRelated] = []
        for try await page in client.albumPageStream(artist: "Radiohead", album: "Kid A", year: 2000, mbid: "rg-abc") {
            snapshots.append(page)
        }

        let requests = await transport.requests
        #expect(requests.count == 1)
        #expect(requests[0].value(forHTTPHeaderField: "Accept") == "text/event-stream")
        #expect(snapshots.count == 5)
        #expect(snapshots[0].releaseGroupMBID == "rg-abc")
        #expect(snapshots[1].tracks.map(\.title) == ["Everything In Its Right Place"])
        #expect(snapshots[2].similarArtists.map(\.name) == ["Boards of Canada"])
        #expect(snapshots[3].similarAlbums.map(\.name) == ["Geogaddi"])
        #expect(snapshots[4].partial == true)
    }

    @MainActor
    @Test func relatedModelStreamsSectionsAndUpdatesTracks() async throws {
        let sse = """
        event: section
        data: {"section":"album","album":{"release_group_mbid":"rg-1"}}

        event: section
        data: {"section":"tracks","items":[{"title":"Track One","track_number":1,"duration_seconds":180,"artist":"Bark Psychosis"},{"title":"Track Two","track_number":2,"duration_seconds":210,"artist":"Talk Talk"}]}

        event: section
        data: {"section":"album_artists","items":[{"name":" Bark Psychosis ","key":"bark psychosis"},{"name":"Talk Talk","key":"talk talk"},{"name":"talk talk"},{"name":" "}]}

        event: section
        data: {"section":"similar_artists","items":[{"name":"Talk Talk","key":"talk talk","owned":true}]}

        event: section
        data: {"section":"similar_albums","items":[{"name":"Spirit of Eden","artist":"Talk Talk","year":1988,"owned":false}]}

        event: done
        data: {"partial":false}

        """
        let transport = AlbumStreamTransport { _, _ in
            (Data(sse.utf8), 200, ["Content-Type": "text/event-stream"])
        }
        let client = try LibrarianClient(
            baseURL: URL(string: "https://lib.example.ts.net")!,
            credential: Credential(username: "owner", password: "pw"),
            transport: transport
        )

        let model = RelatedModel()
        model.retryPause = .milliseconds(1)
        let library = LibraryModel()
        library.apply(newest: [], first: [], artists: [], picks: [])

        let album = AlbumItem(id: 7000, title: "Compilation", artist: "Various Artists", year: 1994, genre: "", format: "", owned: false, hue: 10, suggestedTracks: ["Provisional"])
        await library.loadTracks(for: album, navidrome: nil, librarian: nil, related: model)
        #expect(library.tracks.map(\.title) == ["Provisional"])

        var updates = 0
        await model.loadAlbum(album, librarian: client) { listed in
            updates += 1
            library.showRelatedTracks(listed)
        }

        let requests = await transport.requests
        #expect(requests.count == 1)
        #expect(updates == 1)
        #expect(!model.incomplete)
        #expect(model.releaseGroupMBID == "rg-1")
        #expect(model.artists.map(\.name) == ["Talk Talk"])
        #expect(model.albums.map(\.title) == ["Spirit of Eden"])
        #expect(library.tracks.map(\.title) == ["Track One", "Track Two"])
        #expect(library.tracks.map(\.duration) == ["3:00", "3:30"])
        #expect(library.tracks.map(\.artist) == ["Bark Psychosis", "Talk Talk"])
        #expect(model.albumArtists.map(\.name) == ["Bark Psychosis", "Talk Talk"])
    }

    @MainActor
    @Test func catalogAlbumWithoutSuggestionsUsesOneRequestForTracksAndDetails() async throws {
        let transport = AlbumStreamTransport { _, _ in
            let json = #"{"sections":{"tracks":{"items":[{"title":"First song","track_number":1}]}},"done":{"partial":false}}"#
            return (Data(json.utf8), 200, ["Content-Type": "application/json"])
        }
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!,
                                         credential: Credential(username: "owner", password: "pw"), transport: transport)
        let library = LibraryModel()
        library.apply(newest: [], first: [], artists: [], picks: [])
        let album = AlbumItem(id: 7000, title: "Hex", artist: "Bark Psychosis", year: 1994, genre: "", format: "", owned: false, hue: 10)
        let model = RelatedModel()
        await library.loadTracks(for: album, navidrome: nil, librarian: client, related: model)
        await model.loadAlbum(album, librarian: client) { library.showRelatedTracks($0) }
        #expect(await transport.requests.count == 1)
        #expect(library.tracks.map(\.title) == ["First song"])
    }

    @MainActor
    @Test func catalogCoverAndBackdropShareLookupAndBitmap() async throws {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aX8AAAAASUVORK5CYII=")!
        let transport = AlbumStreamTransport { request, _ in
            switch request.url!.path {
            case "/api/artwork": return (Data(#"{"artwork_url":"https://covers.example/cover.png"}"#.utf8), 200, [:])
            case "/cover.png": return (png, 200, [:])
            default: return (Data("{}".utf8), 200, [:])
            }
        }
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example.ts.net")!,
                                         credential: Credential(username: "owner", password: "pw"), transport: transport)
        let store = ArtworkStore(transport: transport)
        store.configure(librarian: client)
        async let cover = store.image(artist: "A", album: "B", px: 300)
        async let backdrop = store.image(artist: "A", album: "B", px: 300)
        let (first, second) = await (cover, backdrop)
        #expect(first != nil && first === second)
        let paths = await transport.requests.compactMap { $0.url?.path }
        #expect(paths.count(where: { $0 == "/api/artwork" }) == 1)
        #expect(paths.count(where: { $0 == "/cover.png" }) == 1)
    }

    @MainActor
    @Test func openAlbumClearsStateWhenArtistDiffersWithSameIdAndTitle() {
        let state = AppState(screen: .album)
        let first = AlbumItem(id: 7000, title: "self titled", artist: "Artist A", year: 2020, genre: "", format: "", owned: false, hue: 1)
        let second = AlbumItem(id: 7000, title: "self titled", artist: "Artist B", year: 2021, genre: "", format: "", owned: false, hue: 2)
        state.open(album: first)
        state.library.showTracks([TrackItem(id: 0, title: "Old Track", duration: "1:00", format: "", owned: false, playing: false)])
        state.open(album: second)
        #expect(state.selectedAlbum.artist == "Artist B")
        #expect(state.library.tracks.isEmpty)
    }

    @MainActor
    @Test func relatedModelPreservesReleaseGroupMBIDForSimilarAndMissingAlbums() async throws {
        let albumSSE = """
        event: section
        data: {"section":"similar_albums","items":[{"name":"Remembers The High Numbers","artist":"The Who","year":1965,"owned":false,"release_group_mbid":"4355aef1-e11e-499b-b2c4-2fef9dc77130"}]}

        event: done
        data: {"partial":false}

        """
        let artistJSON = """
        {"sections":{"albums":{"items":[
          {"name":"Owned Album","year":2000,"owned":true,"id":"al-1","release_group_mbid":"11111111-1111-1111-1111-111111111111"},
          {"name":"Song to Fly","year":1998,"owned":false,"release_group_mbid":"ea2fb1e5-5e75-3caf-aafe-dba866a5b625"}
        ]}},"done":{"partial":false}}
        """
        let transport = AlbumStreamTransport { req, _ in
            if req.url?.path.contains("/api/artists/") == true {
                return (Data(artistJSON.utf8), 200, ["Content-Type": "application/json"])
            }
            return (Data(albumSSE.utf8), 200, ["Content-Type": "text/event-stream"])
        }
        let client = try LibrarianClient(
            baseURL: URL(string: "https://lib.example.ts.net")!,
            credential: Credential(username: "owner", password: "pw"),
            transport: transport
        )

        let model = RelatedModel()
        model.retryPause = .milliseconds(1)
        let seed = AlbumItem(id: 1, title: "1", artist: "The Beatles", year: 2000, genre: "", format: "", owned: true, hue: 1)
        await model.loadAlbum(seed, librarian: client)
        #expect(model.albums.count == 1)
        #expect(model.albums[0].releaseGroupMBID == "4355aef1-e11e-499b-b2c4-2fef9dc77130")

        await model.loadArtist(name: "Yoko Kanno", remoteID: nil, librarian: client)
        #expect(model.artistAlbums.count == 1)
        #expect(model.artistAlbums[0].title == "Song to Fly")
        #expect(model.artistAlbums[0].releaseGroupMBID == "ea2fb1e5-5e75-3caf-aafe-dba866a5b625")

        let pickJSON = #"{"artist":"Rush","album":"2112","release_group_mbid":"9243ac59-9390-37e1-abee-fcf31fb8035f"}"#
        let pick = try JSONDecoder().decode(DashboardPick.self, from: Data(pickJSON.utf8))
        #expect(LibraryModel.item(pick, index: 5000).releaseGroupMBID == "9243ac59-9390-37e1-abee-fcf31fb8035f")
    }

    private static func makePNG(width: Int, height: Int) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        return rep.representation(using: .png, properties: [:])!
    }

    @MainActor
    @Test func artistPhotoRequestsAreDeduplicatedAndDownsampled() async throws {
        let oversized = Self.makePNG(width: 1200, height: 1200)
        let transport = AlbumStreamTransport { request, _ in
            switch request.url!.path {
            case "/api/artist-image":
                return (Data(#"{"artwork_url":"https://images.example/artist.png"}"#.utf8), 200, [:])
            case "/artist.png":
                return (oversized, 200, [:])
            default:
                return (Data("{}".utf8), 200, [:])
            }
        }
        let client = try LibrarianClient(
            baseURL: URL(string: "https://lib.example.ts.net")!,
            credential: Credential(username: "owner", password: "pw"),
            transport: transport
        )
        let store = ArtworkStore(transport: transport)
        store.configure(librarian: client)

        async let hero = store.image(artistName: "Talk Talk", url: nil)
        async let compact = store.image(artistName: "Talk Talk", url: nil)
        let (first, second) = await (hero, compact)

        #expect(first != nil && first === second)
        let rep = first?.representations.first
        #expect(rep != nil)
        #expect(max(rep?.pixelsWide ?? 0, rep?.pixelsHigh ?? 0) <= ArtworkStore.artistPhotoMaxPixels)

        let paths = await transport.requests.compactMap { $0.url?.path }
        #expect(paths.count(where: { $0 == "/api/artist-image" }) == 1)
        #expect(paths.count(where: { $0 == "/artist.png" }) == 1)
    }

    @MainActor
    @Test func concurrentArtworkIndexRequestsShareSingleFetch() async throws {
        let indexJSON = """
        {"status":"ok","rgid":"rg-shared","images":[{"image_id":42,"release":"rel-1","releases":["rel-1"],"edition":"1988 UK CD","types":["Back"],"comment":"","approved":true,"format":"jpg"}]}
        """
        let transport = AlbumStreamTransport { request, _ in
            if request.url?.path == "/api/artwork/index" {
                return (Data(indexJSON.utf8), 200, ["Content-Type": "application/json"])
            }
            return (Data("{}".utf8), 200, ["Content-Type": "application/json"])
        }
        let client = try LibrarianClient(
            baseURL: URL(string: "https://lib.example.ts.net")!,
            credential: Credential(username: "owner", password: "pw"),
            transport: transport
        )
        let store = ArtworkStore(transport: transport)
        store.configure(librarian: client)

        async let flip = store.artworkIndex(rgid: "rg-shared", release: nil)
        async let booklet = store.artworkIndex(rgid: "rg-shared", release: nil)
        let (r1, r2) = await (flip, booklet)

        if case .ready(let i1) = r1, case .ready(let i2) = r2 {
            #expect(i1.rgid == "rg-shared" && i2.rgid == "rg-shared")
        } else {
            Issue.record("Expected both callers to receive .ready artwork index")
        }
        let indexRequests = await transport.requests.filter { $0.url?.path == "/api/artwork/index" }
        #expect(indexRequests.count == 1)
    }

    @MainActor
    @Test func decodedImagesPreserveIsSmallAndReportBitmapCost() async {
        let smallData = Self.makePNG(width: 200, height: 200)
        let largeData = Self.makePNG(width: 800, height: 800)

        let smallCG = await ArtworkStore.decodeImage(smallData, maxPixelSize: 600)
        let largeCG = await ArtworkStore.decodeImage(largeData, maxPixelSize: 600)
        #expect(smallCG != nil && largeCG != nil)

        if let smallCG, let largeCG {
            let smallImg = ArtworkStore.makeImage(from: smallCG)
            let largeImg = ArtworkStore.makeImage(from: largeCG)
            #expect(ArtworkStore.isSmall(smallImg))
            #expect(!ArtworkStore.isSmall(largeImg))
            #expect(max(largeCG.width, largeCG.height) == 600)
            #expect(ArtworkStore.imageCost(largeImg) >= 600 * 600 * 4)
        }
    }

    @MainActor
    @Test func openArtistClearsPreviousArtistDataAndAlbumTitleKeyStripsYear() throws {
        let state = AppState(screen: .artist)
        state.library.setLiveForTesting()
        state.open(artist: ArtistItem(id: 1, name: "Talk Talk", albumCount: 3))
        let identity = try JSONDecoder().decode(ArtistIdentityMetadata.self, from: Data(#"{"canonical_id":"a1"}"#.utf8))
        state.related.showIdentity(artist: identity)
        state.open(artist: ArtistItem(id: 2, name: "Bark Psychosis", albumCount: 2))
        #expect(state.selectedArtist.name == "Bark Psychosis")
        #expect(state.related.artistIdentity == nil)
        #expect(AppState.albumTitleKey("Spirit of Eden (1988)") == "spiritofeden")
        #expect(AppState.albumTitleKey("Hex [1994]") == "hex")
    }

    @MainActor
    @Test func albumCreditsSkipsDuplicateFetchWhenNavidromeIDAlreadyResolved() async throws {
        let knowledgeJSON = """
        {"album":{"mbid":"rel-1","canonical_name":"Kind of Blue","type":"release","owned":true},"release_family":{"editions":[]},"tracks":[],"people":[],"labels":[],"recording_places":[],"credits_truncated":false,"sources":{"musicbrainz_dump":{"coverage":"loaded"}},"not_loaded":[]}
        """
        let transport = AlbumStreamTransport { _, _ in
            (Data(knowledgeJSON.utf8), 200, ["Content-Type": "application/json"])
        }
        let client = try LibrarianClient(
            baseURL: URL(string: "https://lib.example.ts.net")!,
            credential: Credential(username: "owner", password: "pw"),
            transport: transport
        )
        let credits = AlbumCreditsModel()
        await credits.load(navidromeID: "al-1", rgid: nil, librarian: client)
        await credits.load(navidromeID: "al-1", rgid: "rg-1", librarian: client)
        #expect(await transport.requests.count == 1)
    }
}
