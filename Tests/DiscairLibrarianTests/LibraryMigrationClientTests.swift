import DiscairCore
import Foundation
import Testing
@testable import DiscairLibrarian

@Suite("Librarian library migration")
struct LibraryMigrationClientTests {
    @Test func browsePagesPreserveCanonicalKeysAndPlaybackFields() async throws {
        let transport = MockTransport { request, _ in
            let name = request.url!.path.replacingOccurrences(of: "/", with: "_")
            return (200, try fixtureBody("m1\(name)"))
        }
        let client = try LibrarianClientTests().client(transport)
        let artists = try await client.libraryArtists(limit: 2)
        #expect(artists.indexState == .fresh)
        #expect(artists.total == 3)
        #expect(artists.nextCursor != nil)
        #expect(artists.snapshotAt != nil)
        #expect(artists.items.first?.key == "ash")

        let albums = try await client.libraryAlbums(sort: "year", order: "asc", filter: "lossless")
        #expect(albums.items[1].pageKeys == AlbumPageKeys(artist: "radiohead", album: "kid a"))
        #expect(query(transport.sent[1])["filter"] == "lossless")

        let songs = try await client.librarySongs(query: "Écho & + /", cursor: "a+/=?%", limit: 1)
        let song = try #require(songs.items.first)
        #expect(song.navidromeID == "s1")
        #expect(song.artistKey == "band")
        #expect(song.albumArtistKey == "various artists")
        #expect(song.albumKey == "melange")
        #expect(song.duration == 284)
        #expect(song.bitRate == 1411)
        #expect(song.suffix == "flac")
        #expect(song.samplingRate == 44100)
        #expect(song.bitDepth == 16)
        #expect(song.trackNumber == 3)
        #expect(song.discNumber == 2)
        #expect(song.artworkURL?.relativeString == "/api/owned/artwork/al1")
        #expect(query(transport.sent[2]) == ["q": "Écho & + /", "cursor": "a+/=?%", "limit": "1"])

        let genres = try await client.libraryGenres()
        #expect(genres.first?.tag == "post rock")
        #expect(genres.first?.albumCount == 3)
        #expect(genres.first?.songCount == 13)
    }

    @Test func buildingIndexIsDistinctFromAnEmptyLibrary() async throws {
        let transport = MockTransport { _, _ in (200, try fixtureBody("m1_api_library_artists_building")) }
        let page = try await LibrarianClientTests().client(transport).libraryArtists()
        #expect(page.items.isEmpty)
        #expect(page.indexState == .building)
        #expect(page.total == nil)
        #expect(page.snapshotAt == nil)
    }

    @Test func localDetailsAndEnrichmentUseTheSameCanonicalRoutes() async throws {
        let transport = MockTransport { _, count in
            let names = ["m1_api_artists_radiohead_local", "m1_api_artists_portishead_enriched",
                         "m1_api_albums_radiohead_kid_a_local", "m1_api_albums_radiohead_kid_a_enriched"]
            return (200, try fixtureBody(names[count - 1]))
        }
        let client = try LibrarianClientTests().client(transport)
        let artist = try await client.libraryArtistDetail(key: "radiohead", id: "ar3")
        #expect(artist.sections.artist?.artist?.id == "ar3")
        #expect(artist.sections.ownedAlbums?.items.first?.pageKeys?.album == "kid a")
        #expect(artist.sections.bio?.bio?.text == "Stored bio.")
        #expect(artist.sections.ownedTracks?.items.first?.navidromeID == "s1")
        let unowned = try await client.libraryArtistEnrichment(key: "portishead", name: "Portishead", mbid: "mb-p")
        #expect(unowned.sections.artist?.artist?.owned == false)
        #expect(unowned.sections.bio?.bio?.text == "Public bio.")
        #expect(query(transport.sent[1])["mbid"] == "mb-p")

        let keys = AlbumPageKeys(artist: "radiohead", album: "kid a")
        let album = try await client.libraryAlbumDetail(keys: keys, id: "al1")
        #expect(album.sections.album?.album?.owned == true)
        #expect(album.sections.tracks?.items.first?.navidromeID == "s1")
        #expect(album.sections.tracks?.items.first?.duration == 284)
        #expect(album.sections.description?.description?.paragraphs == ["Stored notes."])
        #expect(album.sections.similarArtists?.available == false)
        let enriched = try await client.libraryAlbumEnrichment(keys: keys, id: "al1")
        #expect(enriched.sections.tracks?.items.map(\.title) == ["Found", "Kid A"])
        #expect(enriched.sections.tracks?.items.map(\.navidromeID) == [nil, "s1"])
        #expect(transport.sent.map { query($0)["enrich"] } == ["false", "true", "false", "true"])
        let albumURL = try #require(URLComponents(url: transport.sent[2].url!, resolvingAgainstBaseURL: false))
        #expect(albumURL.percentEncodedPath == "/api/albums/radiohead/kid%20a")
        #expect(query(transport.sent[2])["id"] == "al1")
    }

    @Test func playlistCRUDUsesTheDocumentedPayloads() async throws {
        let transport = MockTransport { _, count in
            switch count {
            case 1: return (200, try fixtureBody("m1_api_playlists_get"))
            case 2: return (200, try fixtureBody("m1_api_playlists_existing_get"))
            case 3: return (201, try fixtureBody("m1_api_playlists_post"))
            case 4: return (200, try fixtureBody("m1_api_playlists_existing_patch"))
            case 5: return (200, try fixtureBody("m1_api_playlists_existing_patch_clear"))
            default: return (204, Data())
            }
        }
        let client = try LibrarianClientTests().client(transport)
        let playlists = try await client.libraryPlaylists()
        #expect(playlists.first?.trackCount == 1)
        #expect(playlists.first?.isPublic == false)
        let playlist = try await client.libraryPlaylist(id: "existing")
        #expect(playlist.tracks.first?.navidromeID == "one")
        #expect(playlist.tracks.first?.discNumber == 2)

        let created = try await client.createLibraryPlaylist(name: "New", trackIDs: ["two", "one", "two"])
        #expect(created.tracks.map(\.navidromeID) == ["two", "one", "two"])
        _ = try await client.updateLibraryPlaylist(id: "existing", name: "Renamed")
        let cleared = try await client.updateLibraryPlaylist(id: "existing", trackIDs: [])
        #expect(cleared.tracks.isEmpty)
        try await client.deleteLibraryPlaylist(id: "existing")
        let requests = transport.sent
        #expect(requests.map(\.httpMethod) == ["GET", "GET", "POST", "PATCH", "PATCH", "DELETE"])
        #expect(requests.map { $0.url!.path } == [
            "/api/playlists", "/api/playlists/existing", "/api/playlists",
            "/api/playlists/existing", "/api/playlists/existing", "/api/playlists/existing",
        ])
        let create = try payload(requests[2])
        #expect(create["name"] as? String == "New")
        #expect(create["track_ids"] as? [String] == ["two", "one", "two"])
        #expect(Set(try payload(requests[3]).keys) == ["name"])
        #expect((try payload(requests[4]))["track_ids"] as? [String] == [])
        #expect(requests[5].httpBody == nil)
    }

    @Test func searchYieldsOwnedResultsAndCompletionFromSSE() async throws {
        struct Recording: Decodable {
            struct Response: Decodable { let events: String }
            let response: Response
        }
        let url = try #require(Bundle.module.url(forResource: "m1_api_search", withExtension: "json", subdirectory: "Fixtures"))
        let recording = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
        let transport = SearchTransport(body: Data(recording.response.events.utf8))
        let client = try LibrarianClient(baseURL: LibrarianClientTests().base, credential: LibrarianClientTests().cred, transport: transport)
        var ids: [String] = []
        var completed = false
        for try await event in client.librarySearch("ash", types: [.artist], ownedOnly: true) {
            switch event {
            case .capabilities(let capabilities):
                #expect(capabilities.ownedIndex.state == .fresh)
            case .result(let result):
                #expect(result.owned && result.key == "ash")
                ids.append(result.id)
            case .done(let done):
                #expect(!done.partial)
                completed = true
            case .source:
                Issue.record("Unexpected provider event for the recorded search")
            }
        }
        #expect(ids == ["ar1", "ar2"])
        #expect(completed)
    }

    private func query(_ request: URLRequest) -> [String: String?] {
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value) })
    }

    private func payload(_ request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }
}

private struct SearchTransport: HTTPTransport {
    let body: Data

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
        #expect(request.url?.path == "/api/search")
        #expect(request.url?.query == "q=ash&types=artist&scope=owned&limit=10")
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "text/event-stream"])!
        return (body, response)
    }
}
