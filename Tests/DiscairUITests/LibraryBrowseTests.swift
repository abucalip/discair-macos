import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

@MainActor
struct LibraryBrowseTests {
    @Test func directoryExpiresAndCannotCrossConnections() throws {
        let browse = LibraryBrowse()
        let start = ContinuousClock.now
        let artists = try page("A", cursor: nil, snapshot: "one").items
        browse.cacheArtists(artists, connection: 0, at: start)
        #expect(browse.cachedArtists(at: start)?.first?.name == "A")
        #expect(browse.cachedArtists(at: start.advanced(by: .seconds(300))) == nil)
        browse.configure(nil)
        browse.cacheArtists(artists, connection: 0, at: start)
        #expect(browse.cachedArtists(at: start) == nil)
    }

    @Test func convertsOnlyIncomingPagesAndRestartsOnSnapshotChange() async {
        var starts: [Int] = []
        let browse = MappedBrowsePage<LibraryArtist, String> { items, start in
            starts.append(start)
            return items.map { $0.name }
        }
        await browse.start { _ in try page("A", cursor: "b", snapshot: "1") }
        await browse.more { _ in try page("B", cursor: "c", snapshot: "1") }
        #expect(browse.items == ["A", "B"])
        await browse.more { cursor in try page(cursor == nil ? "New" : "Old", cursor: nil, snapshot: "2") }
        #expect(starts == [0, 1, 0])
        #expect(browse.items == ["New"])
    }

    private func page(_ name: String, cursor: String?, snapshot: String, state: String = "fresh") throws -> LibraryPage<LibraryArtist> {
        let item: [String: Any] = ["id": name, "key": name.lowercased(), "name": name, "album_count": 1]
        let data = try JSONSerialization.data(withJSONObject: [
            "items": [item], "next_cursor": cursor.map { $0 as Any } ?? NSNull(), "total": 2,
            "snapshot_at": snapshot, "index_state": state,
        ])
        return try JSONDecoder().decode(LibraryPage<LibraryArtist>.self, from: data)
    }

    @Test func requestsTheOpaqueCursorAndStopsAtTheEnd() async {
        let browse = LibraryBrowsePage<LibraryArtist>()
        var calls: [String?] = []
        let fetch: LibraryBrowsePage<LibraryArtist>.Fetch = { cursor in
            calls.append(cursor)
            return try cursor == nil
                ? page("First", cursor: "opaque/+=", snapshot: "one")
                : page("Second", cursor: nil, snapshot: "one")
        }
        await browse.start(fetch)
        await browse.more(fetch)
        await browse.more(fetch)
        #expect(calls == [nil, "opaque/+="])
        #expect(browse.items.map(\.name) == ["First", "Second"])
        #expect(browse.total == 2)
    }

    @Test func aNewQueryInvalidatesAnInFlightPage() async {
        let browse = LibraryBrowsePage<LibraryArtist>()
        await browse.start { _ in try page("First query", cursor: "old-next", snapshot: "one") }
        await browse.more { _ in
            await browse.start { _ in try page("New query", cursor: "new-next", snapshot: "one") }
            return try page("Late old result", cursor: nil, snapshot: "one")
        }
        #expect(browse.items.map(\.name) == ["New query"])
        #expect(browse.nextCursor == "new-next")
    }

    @Test func snapshotChangeRestartsFromTheFirstPage() async {
        let browse = LibraryBrowsePage<LibraryArtist>()
        await browse.start { _ in try page("Old", cursor: "old-next", snapshot: "old") }
        var calls: [String?] = []
        await browse.more { cursor in
            calls.append(cursor)
            return try cursor == nil
                ? page("New first", cursor: "new-next", snapshot: "new")
                : page("New second", cursor: nil, snapshot: "new")
        }
        #expect(calls == ["old-next", nil])
        #expect(browse.items.map(\.name) == ["New first"])
        #expect(browse.nextCursor == "new-next")
    }

    @Test func failedNextPageKeepsRowsAndCursorForRetry() async {
        let browse = LibraryBrowsePage<LibraryArtist>()
        await browse.start { _ in try page("First", cursor: "next", snapshot: "one") }
        await browse.more { _ in throw URLError(.timedOut) }
        #expect(browse.items.map(\.name) == ["First"])
        #expect(browse.nextCursor == "next")
        #expect(browse.error != nil)
        await browse.more { _ in try page("Second", cursor: nil, snapshot: "one") }
        #expect(browse.items.map(\.name) == ["First", "Second"])
        #expect(browse.error == nil)
    }

    @Test func buildingIndexCanBeRetried() async {
        let browse = LibraryBrowsePage<LibraryArtist>()
        await browse.start { _ in try page("Ignored", cursor: nil, snapshot: "", state: "building") }
        #expect(browse.items.isEmpty)
        #expect(browse.error == "The library index is building.")
        await browse.start { _ in try page("First", cursor: nil, snapshot: "one") }
        #expect(browse.items.map(\.name) == ["First"])
    }

    @Test func browseSongKeepsPlaybackIDAndCanonicalAlbumKeys() throws {
        let data = Data("""
            {"id":"catalog","navidrome_id":"stream-id","title":"Écho","album":"Mélange","album_id":"al1",
             "album_key":"melange","album_artist_key":"various artists","duration":284,"bit_rate":1411,
             "suffix":"flac","sampling_rate":44100,"bit_depth":16,"track_number":3,"disc_number":2,
             "artwork_url":"/api/owned/artwork/al1"}
            """.utf8)
        let row = try LibraryBrowse.song(JSONDecoder().decode(LibraryTrack.self, from: data), index: 0)
        #expect(PlayerModel.item(row)?.songID == "stream-id")
        #expect(row.seconds == 284)
        #expect(row.track == 3 && row.disc == 2)
        #expect(row.format == "FLAC 16/44")
        #expect(row.albumItem.albumPageKeys?.artist == "various artists")
        #expect(row.albumItem.albumPageKeys?.album == "melange")
        #expect(row.albumItem.ownedArtworkURL.flatMap(ArtworkStore.ownedArtworkID) == "al1")
    }

    @Test func ownedArtworkUsesOnlyAValidRelativeRoute() throws {
        for path in ["https://example.com/api/owned/artwork/al1", "//example.com/api/owned/artwork/al1",
                     "/api/owned/artwork/..", "/api/owned/artwork/nested/al1", "/api/owned/artwork/al1?size=30"] {
            let url = try #require(URL(string: path))
            #expect(ArtworkStore.ownedArtworkID(url) == nil)
        }
    }
}
