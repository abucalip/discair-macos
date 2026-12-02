import Testing
import Foundation
import DiscairCore
@testable import DiscairLibrarian

@Suite("Librarian discovery") struct DiscoveryClientTests {
    let base = URL(string: "https://lib.example.ts.net")!
    let cred = Credential(username: "owner", password: "s3cret-pw-1234")
    func client(_ t: MockTransport) throws -> LibrarianClient { try LibrarianClient(baseURL: base, credential: cred, transport: t) }

    @Test func personalListKeepsTheServersOrderAndReasons() async throws {
        let t = MockTransport { _, _ in (200, try fixtureBody("discovery_personal")) }
        let list = try await client(t).discoveryList("personal", count: 10)
        #expect(list.items.first?.artist == "Black Sabbath" && list.items.first?.album == "Paranoid")
        #expect(list.items.first?.suggestedTracks?.first == "Paranoid")
        #expect(t.sent[0].url!.path == "/api/discovery/personal" && t.sent[0].url!.query == "count=10")
    }

    @Test func anEmptyListCarriesTheServersMessage() async throws {
        let t = MockTransport { _, _ in (200, try fixtureBody("discovery_classics")) }
        let list = try await client(t).discoveryList("classics")
        #expect(list.items.isEmpty && list.message == "No saved list yet. Use discovery_refresh_list or wait for the daily background refresh.")
    }

    @Test func savedListReadsItsItems() async throws {
        let t = MockTransport { _, _ in (200, try fixtureBody("discovery_for_me")) }
        let list = try await client(t).discoveryList("for_me")
        #expect(list.items.map(\.album) == ["Contract Fixture Album"])
    }

    @Test func freshReleasesReadTheServerProjectionInOrder() async throws {
        let t = MockTransport { _, _ in (200, try fixtureBody("discovery_fresh_releases")) }
        let releases = try await client(t).freshReleases(view: .personal)
        #expect(releases.state == .ready && releases.totalCount == 4)
        #expect(releases.items.map(\.releaseDate) == ["2026-11-20", "2026-11", "2027", "2026-12-05"])
        #expect(releases.items.map(\.label) == ["Owned", "Out now", "Upcoming", "Upcoming"])
        #expect(releases.items.first?.albumID == "local-album-1")
        #expect(t.sent.first?.httpMethod == "GET")
        #expect(t.sent.first?.url?.path == "/api/discovery/fresh-releases")
        #expect(t.sent.first?.url?.query == "view=personal&count=150")
    }

    @Test(arguments: FreshReleaseType.allCases)
    func upcomingReleasesSendTheSelectedFilter(_ type: FreshReleaseType) async throws {
        let t = MockTransport { _, _ in (200, Data(#"{"state":"empty","items":[],"total_count":0}"#.utf8)) }
        let releases = try await client(t).freshReleases(view: .upcoming, releaseType: type)
        #expect(releases.state == .empty)
        #expect(t.sent.first?.url?.query == "view=upcoming&count=150&release_type=\(type.rawValue)")
    }

    @Test func coverColorReadsRankedResultsAndOptionalArtwork() async throws {
        let t = MockTransport { _, _ in (200, try fixtureBody("discovery_cover_color")) }
        let result = try await client(t).coverColor("3b82f6")
        #expect(result.state == .ready)
        #expect(result.items.map(\.releaseMBID) == [
            "a1000000-0000-4000-8000-000000000001", "a1000000-0000-4000-8000-000000000002",
        ])
        #expect(result.items.map(\.owned) == [true, false])
        #expect(result.items.map { $0.coverURL?.host } == ["coverartarchive.org", nil])
        #expect(t.sent.first?.httpMethod == "GET")
        #expect(t.sent.first?.url?.path == "/api/discovery/cover-color")
        #expect(t.sent.first?.url?.query == "color=3b82f6")
    }

    @Test func coverColorAlbumPagesUseTheServerKeysWithTheAppropriateLookup() async throws {
        let t = MockTransport { _, n in
            (200, n == 1 ? try fixtureBody("discovery_cover_color") : Data("{}".utf8))
        }
        let librarian = try client(t)
        let result = try await librarian.coverColor("3b82f6")
        for album in result.items {
            let keys = AlbumPageKeys(artist: album.artistKey, album: album.albumKey)
            for try await _ in librarian.albumPageStream(artist: album.artist, album: album.album, id: album.albumID, keys: keys) {}
        }
        let requests = t.sent.dropFirst().compactMap(\.url)
        #expect(requests.map { $0.path(percentEncoded: true) } == ["/api/albums/local%20artist/local%20title", "/api/albums/artist/album"])
        #expect(requests.map(\.query) == ["artist=The%20Artist&name=Album&id=nav-album", "artist=The%20Artist&name=Album"])
    }

    @Test func buildPostsTheCountClampedToTwenty() async throws {
        let t = MockTransport { _, _ in (200, Data(#"{"ok":true}"#.utf8)) }
        try await client(t).refreshDiscoveryList("classics", count: 99)
        #expect(t.sent[0].url!.path == "/api/discovery/classics/refresh" && t.sent[0].httpMethod == "POST")
        let b = try JSONSerialization.jsonObject(with: t.sent[0].httpBody ?? Data()) as? [String: Any]
        #expect(b?["count"] as? Int == 20)
    }
}
