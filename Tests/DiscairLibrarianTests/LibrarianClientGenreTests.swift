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

    @Test func decodesOptionalMaqamInfoInCapabilities() throws {
        let json = """
        {
          "capabilities": {
            "sections": {},
            "sources": {},
            "owned_index": {"state": "fresh", "available": true},
            "maqam_info": {
              "id": "rast",
              "name": "maqām rāst",
              "name_ar": "مقام راست",
              "source": "diarmaqar",
              "url": "https://diarmaqar.net/maqam/rast",
              "tuning_system": {
                "id": "cairocongresstuningcommittee_1932a",
                "name": "Cairo Congress Tuning Committee (1932a)",
                "name_ar": "مؤتمر القاهرة"
              },
              "starting_note": "rast",
              "ascending_ajnas": [{"id": "jins_rast", "name": "jins rāst", "name_ar": "جنس راست", "degree": 1}],
              "descending_ajnas": [{"id": "jins_nahawand", "name": "jins nahāwand", "name_ar": null, "degree": "5"}],
              "citations": [{"source_id": "cairo_1932", "page": "42", "url": "https://diarmaqar.net/ref"}],
              "modulation_neighbors": [{"id": "suznak", "name": "maqām suznāk", "name_ar": "مقام سوزناك"}]
            }
          },
          "sections": {
            "artists": {"available": true, "complete": true, "items": []},
            "albums": {"available": true, "complete": true, "items": []}
          },
          "done": {"partial": false, "elapsed_ms": 12, "deadline_hit": false}
        }
        """
        let page = try JSONDecoder().decode(GenrePage.self, from: Data(json.utf8))
        let maqam = try #require(page.capabilities.maqamInfo)
        #expect(maqam.id == "rast")
        #expect(maqam.nameAr == "مقام راست")
        #expect(maqam.tuningSystem?.id == "cairocongresstuningcommittee_1932a")
        #expect(maqam.ascendingAjnas.map(\.degree) == ["1"])
        #expect(maqam.descendingAjnas.map(\.degree) == ["5"])
        #expect(maqam.modulationNeighbors.first?.genreTag == "suznāk")
    }
}
