import DiscairAudio
import DiscairCore
import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

private final class StubDetailTransport: HTTPTransport, @unchecked Sendable {
    var handler: @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)
    var paths: [String] = []

    init(_ handler: @escaping @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if let url = request.url {
            let path = url.query.map { "\(url.path)?\($0)" } ?? url.path
            paths.append(path)
        }
        return try handler(request)
    }
}

@MainActor
struct LibraryDetailAndSearchTests {
    private func makeClient(_ handler: @escaping @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)) throws -> (LibrarianClient, StubDetailTransport) {
        let transport = StubDetailTransport(handler)
        let client = try LibrarianClient(
            baseURL: URL(string: "http://librarian.local:8080")!,
            credential: Credential(username: "u", password: "p"),
            transport: transport
        )
        return (client, transport)
    }

    private func ok(_ url: URL, json: String) -> (Data, HTTPURLResponse) {
        (Data(json.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!)
    }

    @Test func libraryTrackMapsToQueueItemWithNavidromeID() throws {
        let data = Data("""
            {"id":"cat-1","navidrome_id":"nd-song-42","title":"Naima","artist":"John Coltrane",
             "album":"Giant Steps","album_id":"al-9","duration":261,"bit_rate":1411,
             "suffix":"flac","sampling_rate":96000,"bit_depth":24,"track_number":5,"disc_number":1}
            """.utf8)
        let track = try JSONDecoder().decode(LibraryTrack.self, from: data)
        let item = try #require(PlayerModel.item(track))
        #expect(item.songID == "nd-song-42")
        #expect(item.title == "Naima")
        #expect(item.artist == "John Coltrane")
        #expect(item.album == "Giant Steps")
        #expect(item.albumID == "al-9")
        #expect(item.duration == 261)
        #expect(item.suffix == "flac")
        #expect(item.track == 5 && item.disc == 1)
        #expect(item.quality == "FLAC 24/96")

        let unowned = try JSONDecoder().decode(LibraryTrack.self, from: Data(#"{"title":"Missing","owned":false}"#.utf8))
        #expect(PlayerModel.item(unowned) == nil)
    }

    @Test func searchSongResultMapsToPlayableSongRow() throws {
        let data = Data("""
            {"type":"song","owned":true,"id":"nd-song-7","key":"song/7","name":"So What",
             "sources":["owned"],"artwork_url":"/api/owned/artwork/al-1","artist":"Miles Davis",
             "album":"Kind of Blue","album_id":"al-1","year":1959,"duration":562,
             "track_number":1,"suffix":"flac","bit_rate":920,"sampling_rate":44100,"bit_depth":16}
            """.utf8)
        let hit = try JSONDecoder().decode(LibrarySearchResult.self, from: data)
        let row = LibraryBrowse.searchSong(hit, index: 0)
        #expect(row.remoteID == "nd-song-7")
        #expect(row.title == "So What")
        #expect(row.artist == "Miles Davis")
        #expect(row.albumItem.title == "Kind of Blue")
        #expect(row.albumItem.remoteID == "al-1")
        #expect(row.albumItem.ownedArtworkURL?.path == "/api/owned/artwork/al-1")
        #expect(row.format == "FLAC 16/44")
        #expect(PlayerModel.item(row)?.songID == "nd-song-7")
    }

    @Test func mergeTracksKeepsOwnedNavidromeIDsAndAddsMissingTracks() {
        let owned = [
            QueueItem(songID: "nd-1", title: "Track One", artist: "Artist", album: "Album", albumID: "al-1",
                      coverArt: nil, duration: 200, suffix: "flac", track: 1, disc: 1, path: nil, mbid: nil, quality: "FLAC 16/44"),
        ]
        let listed = [
            RelatedTrack(title: "Track One", number: 1, durationSeconds: 200, owned: true),
            RelatedTrack(title: "Missing Track", number: 2, durationSeconds: 180, owned: false, artist: "Guest Artist"),
        ]
        let merged = LibraryModel.mergeTracks(owned: owned, listed: listed)
        #expect(merged.count == 2)
        #expect(merged.map(\.artist) == ["Artist", "Guest Artist"])
        #expect(merged[0].owned && merged[0].songID == "nd-1" && merged[0].format == "FLAC 16/44")
        #expect(!merged[1].owned && merged[1].songID == nil && merged[1].title == "Missing Track")
    }

    @Test func loadTracksUsesLibrarianFastLocalDetailAndResolvesQueueItem() async throws {
        let (client, transport) = try makeClient { req in
            let url = req.url!
            if url.path.contains("/api/auth/login") {
                return (Data(#"{"ok":true}"#.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let body = """
            {
              "capabilities": {"sections": {}, "owned_index": {"available": true, "state": "fresh"}},
              "sections": {
                "tracks": {
                  "available": true, "complete": true,
                  "items": [
                    {"navidrome_id": "nd-tr-1", "title": "Opening", "duration": 210, "suffix": "flac", "bit_depth": 16, "sampling_rate": 44100, "track_number": 1, "owned": true}
                  ]
                }
              },
              "done": {"partial": false}
            }
            """
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }

        let library = LibraryModel()
        library.setLiveForTesting()
        let album = AlbumItem(id: 1, title: "Giant Steps", artist: "John Coltrane", year: 1960, genre: "Jazz",
                              format: "FLAC", owned: true, hue: 120, remoteID: "al-9",
                              albumPageKeys: AlbumPageKeys(artist: "john coltrane", album: "giant steps"))
        await library.loadTracks(for: album, navidrome: nil, librarian: client, related: nil)

        #expect(library.tracks.count == 1)
        #expect(library.tracks[0].songID == "nd-tr-1")
        #expect(library.tracks[0].format == "FLAC 16/44")
        let queueItem = try #require(library.queueItem(for: library.tracks[0]))
        #expect(queueItem.songID == "nd-tr-1")
        #expect(queueItem.album == "Giant Steps")
        #expect(transport.paths.contains { $0.contains("api/albums/") && $0.contains("enrich=false") })
    }

    @Test func loadArtistUsesLibrarianFastLocalDetail() async throws {
        let (client, transport) = try makeClient { req in
            let url = req.url!
            if url.path.contains("/api/auth/login") {
                return (Data(#"{"ok":true}"#.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let body = """
            {
              "capabilities": {"sections": {}, "owned_index": {"available": true, "state": "fresh"}},
              "sections": {
                "owned_albums": {
                  "available": true, "complete": true,
                  "items": [
                    {"id": "al-1", "name": "Blue Train", "key": "john coltrane/blue train", "year": 1957, "song_count": 5, "artwork_url": "/api/owned/artwork/al-1"},
                    {"id": "al-2", "name": "Giant Steps", "key": "john coltrane/giant steps", "year": 1960, "song_count": 7}
                  ]
                }
              },
              "done": {"partial": false}
            }
            """
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }

        let library = LibraryModel()
        library.setLiveForTesting()
        let artist = ArtistItem(id: 1, remoteID: "ar-1", name: "John Coltrane", albumCount: 2, artistKey: "john coltrane")
        await library.loadArtist(artist, navidrome: nil, librarian: client)

        #expect(library.artistOwnedCount == 2)
        #expect(library.artistAlbums.map(\.title) == ["Blue Train", "Giant Steps"])
        #expect(library.artistAlbums[0].albumPageKeys?.album == "blue train")
        #expect(library.artistAlbums[0].ownedArtworkURL?.path == "/api/owned/artwork/al-1")
        #expect(transport.paths.contains { $0.contains("api/artists/") && $0.contains("enrich=false") })
    }

    @Test func routeKeyFallbackHandlesEmptyStrings() {
        #expect(LibrarianClient.artistRouteKey("") == "_")
        #expect(LibrarianClient.albumRouteKeys(artist: "Miles Davis", album: "Kind of Blue").album == "kind of blue")
    }
}
