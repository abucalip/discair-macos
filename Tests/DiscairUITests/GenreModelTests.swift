import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

@MainActor
struct GenreModelTests {
    @Test func loadsPartialContentAndAppliesAlbumControls() async throws {
        let page = try makePage()
        let model = GenreModel { tag in
            #expect(tag == "rock")
            return page
        }
        #expect(model.phase == .idle)
        await model.load(tag: "rock")
        #expect(model.phase == .loaded)
        #expect(model.isPartial)
        #expect(model.artists.map(\.name) == ["Artist"])
        #expect(model.albums.map(\.name) == ["Zoo", "Echo"])
        model.albumFilter = .all
        #expect(model.albums.map(\.name) == ["Zoo", "Echo", "Alpha"])
        #expect(model.albums.last?.attribution == "Data provided by Discogs")
        model.albumSort = .year
        #expect(model.albums.map(\.name) == ["Alpha", "Zoo", "Echo"])
        model.albumSort = .alphabetical
        #expect(model.albums.map(\.name) == ["Alpha", "Echo", "Zoo"])
    }

    @Test func retriesFailedLoad() async throws {
        let page = try makePage()
        var requests = 0
        let model = GenreModel { _ in
            requests += 1
            if requests == 1 { throw URLError(.cannotConnectToHost) }
            return page
        }
        await model.load(tag: "rock")
        #expect(model.phase == .failed)
        #expect(model.error != nil)
        #expect(model.albums.isEmpty)
        await model.load(tag: "rock")
        #expect(model.phase == .loaded)
        #expect(model.error == nil)
    }

    private func makePage() throws -> GenrePage {
        try JSONDecoder().decode(GenrePage.self, from: Data("""
        {
          "capabilities": {"sections": {}, "sources": {},
            "owned_index": {"available": true, "state": "fresh"}},
          "sections": {
            "artists": {"available": true, "complete": true, "items": [
              {"owned": true, "id": "artist", "key": "artist", "name": "Artist", "sources": ["navidrome"]}
            ]},
            "albums": {"available": true, "complete": false, "reason": "deadline", "items": [
              {"owned": true, "id": "z", "key": "z", "name": "Zoo", "artist": "Artist",
                "artist_key": "artist", "year": 2000, "sources": ["navidrome"]},
              {"owned": true, "id": "e", "key": "e", "name": "Echo", "artist": "Artist",
                "artist_key": "artist", "sources": ["navidrome"]},
              {"owned": false, "key": "a", "name": "Alpha", "artist": "Artist",
                "artist_key": "artist", "year": 2020, "sources": ["discogs"],
                "attribution": "Data provided by Discogs"}
            ]}
          },
          "done": {"elapsed_ms": 3000, "deadline_hit": true, "partial": true}
        }
        """.utf8))
    }
}
