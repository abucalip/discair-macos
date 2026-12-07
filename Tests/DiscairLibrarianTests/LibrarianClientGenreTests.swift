import Foundation
import Testing
@testable import DiscairLibrarian

struct LibrarianClientGenreTests {
    @Test func decodesRecordedGenrePage() async throws {
        let transport = MockTransport { _, _ in (200, try fixtureBody("genre_page")) }
        let page = try await LibrarianClientTests().client(transport).genre(tag: "rock")
        #expect(transport.sent.first?.url?.path == "/api/genres/rock")
        #expect(page.capabilities.sections["artists"]?.available == true)
        #expect(page.capabilities.sources["discogs"]?.reason == "source_disabled")
        #expect(page.capabilities.ownedIndex.state == .fresh)
        #expect(page.sections.artists.complete)
        let artist = try #require(page.sections.artists.items.first)
        let album = try #require(page.sections.albums.items.first)
        #expect(artist.coverID == album.id)
        #expect(artist.owned && album.owned)
        #expect(album.artistKey == artist.key)
        #expect(page.sections.albums.items[1].releaseGroupMBID != nil)
        #expect(!page.done.partial)
    }

    @Test func encodesGenreTagAsOnePathSegment() async throws {
        let transport = MockTransport { _, _ in (200, try fixtureBody("genre_page")) }
        _ = try await LibrarianClientTests().client(transport).genre(tag: "rock/pop [é] %?#")
        let url = try #require(transport.sent.first?.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.percentEncodedPath == "/api/genres/rock%2Fpop%20%5B%C3%A9%5D%20%25%3F%23")
        #expect(components.query == nil)
        #expect(components.fragment == nil)
    }

    @Test func genreListReadsCoversAndSupportsOlderResponses() throws {
        let genres = try JSONDecoder().decode([LibraryGenre].self, from: Data("""
        [
          {"name":"Rock","tag":"rock","album_count":3,"song_count":10,"cover_ids":["one","two"]},
          {"name":"Jazz","tag":"jazz","album_count":1,"song_count":2}
        ]
        """.utf8))
        #expect(genres.map(\.coverIDs) == [["one", "two"], []])
    }
}
