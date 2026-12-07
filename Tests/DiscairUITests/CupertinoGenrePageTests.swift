import DiscairCore
import DiscairLibrarian
import Foundation
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
@Suite(.serialized)
struct CupertinoGenrePageTests {
    @Test func returnsToFilteredGenresFromDetail() throws {
        let state = AppState(themeID: .cupertino, screen: .library, output: FakeOutput())
        state.libraryTab = .genres
        state.librarySearch = "ja"
        let genre = try makeGenre()
        state.open(genre: genre)
        #expect(state.screen == .genre)
        #expect(state.selectedGenre?.tag == "jazz")
        #expect(state.genreModel != nil)

        let artist = ArtistItem.catalogArtist(named: "Miles Davis")
        state.open(artist: artist, owned: true)
        #expect(state.screen == .artist)
        #expect(!state.selectedArtistIsUnowned)
        state.closeArtist()
        #expect(state.screen == .genre)

        state.open(album: Fixtures.albums[0])
        #expect(state.albumBack == .genre)
        state.screen = state.albumBack
        #expect(state.screen == .genre)
        state.closeGenre()
        #expect(state.screen == .library)
        #expect(state.libraryTab == .genres)
        #expect(state.librarySearch == "ja")
    }

    @Test(arguments: [AppearanceMode.day, .night])
    func rendersGenrePage(_ mode: AppearanceMode) async throws {
        let state = AppState(themeID: .cupertino, screen: .library, output: FakeOutput())
        let client = try LibrarianClient(baseURL: #require(URL(string: "http://librarian.local:8080")),
                                         credential: Credential(username: "fixture", password: "fixture"),
                                         transport: GenreScreenshotTransport(page: try makePage()))
        state.libraryBrowse.configure(client)
        state.open(genre: try makeGenre())
        let model = try #require(state.genreModel)
        await model.load(tag: "jazz")
        model.albumFilter = .all
        #expect(model.phase == .loaded)
        #expect(model.artists.count == 8)
        #expect(model.albums.count == 12)
        #expect(model.isPartial)
        let palette = mode == .day ? "day" : "night"
        let priorRenderMode = RenderMode.offscreenScreenshot
        defer { RenderMode.offscreenScreenshot = priorRenderMode }
        try CupertinoPagesRenderTests().render("genre-\(palette)", width: 1460, height: 1200,
                                              CupertinoWindow(state: state), mode: mode) { _ in }
    }

    private func makeGenre() throws -> LibraryGenre {
        try JSONDecoder().decode(LibraryGenre.self, from: Data("""
        {"name":"Jazz","tag":"jazz","album_count":48,"song_count":612}
        """.utf8))
    }

    private func makePage() throws -> Data {
        let names = ["Miles Davis", "John Coltrane", "Herbie Hancock", "Alice Coltrane",
                     "Kamasi Washington", "Pharoah Sanders", "Sun Ra", "Charles Mingus"]
        let titles = ["Kind of Blue", "A Love Supreme", "Head Hunters", "Journey in Satchidananda", "The Epic", "Karma",
                      "Space Is the Place", "Mingus Ah Um", "Bitches Brew", "Blue Train", "Maiden Voyage", "Ptah, the El Daoud"]
        let years = [1959, 1965, 1973, 1971, 2015, 1969, 1973, 1959, 1970, 1958, 1965, 1970]
        let artists: [[String: Any]] = names.enumerated().map { index, name in
            ["owned": index != 6, "id": "artist-\(index)", "key": name.lowercased(), "name": name,
             "cover_id": "album-\(index)", "album_count": 9 - index, "sources": ["navidrome"]]
        }
        let albums: [[String: Any]] = titles.enumerated().map { index, title in
            let artist = names[index % names.count]
            var row: [String: Any] = ["owned": index != 6, "key": "\(artist.lowercased())/\(title.lowercased())",
                                      "name": title, "artist": artist, "artist_key": artist.lowercased(), "year": years[index]]
            if index == 6 {
                row["sources"] = ["discogs"]
                row["attribution"] = "Data provided by Discogs"
                row["release_group_mbid"] = "e1444810-0531-31e1-a6c7-4e2ded16b342"
            } else {
                row["id"] = "album-\(index)"
                row["sources"] = ["navidrome"]
            }
            return row
        }
        return try JSONSerialization.data(withJSONObject: [
            "capabilities": ["sections": [:], "sources": [:], "owned_index": ["available": true, "state": "fresh"]],
            "sections": ["artists": ["available": true, "complete": true, "items": artists],
                         "albums": ["available": true, "complete": false, "items": albums]],
            "done": ["elapsed_ms": 3000, "deadline_hit": true, "partial": true],
        ])
    }
}

private struct GenreScreenshotTransport: HTTPTransport {
    let page: Data

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        #expect(url.path == "/api/genres/jazz")
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                  headerFields: ["Content-Type": "application/json"]))
        return (page, response)
    }
}
