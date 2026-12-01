import DiscairNavidrome
import Foundation
import Testing
@testable import DiscairUI

private func makeAlbumSong(
    id: String,
    title: String,
    artist: String = "Can",
    album: String = "Tago Mago",
    albumId: String = "al-42",
    track: Int = 1,
    duration: Int = 240
) throws -> NavidromeSong {
    let obj: [String: Any] = [
        "id": id,
        "title": title,
        "artist": artist,
        "album": album,
        "albumId": albumId,
        "track": track,
        "duration": duration,
        "suffix": "flac"
    ]
    let data = try JSONSerialization.data(withJSONObject: obj)
    return try JSONDecoder().decode(NavidromeSong.self, from: data)
}

@MainActor
struct AlbumTrackMenuTests {
    @Test func queueItemResolvesOwnedAlbumTrackAndRejectsMissing() throws {
        let state = AppState()
        let song = try makeAlbumSong(id: "song-2", title: "Mushroom", track: 2, duration: 243)
        let owned = TrackItem(id: 0, title: "Mushroom", duration: "4:03", format: "FLAC", owned: true, playing: false, songID: "song-2", trackNumber: 2)
        let missing = TrackItem(id: 1, title: "Paperhouse", duration: "7:28", format: "", owned: false, playing: false, songID: nil, trackNumber: 1)

        // Before album songs are loaded, nothing resolves.
        #expect(state.queueItem(for: owned) == nil)
        #expect(state.queueItem(for: missing) == nil)

        // After loading owned album songs, owned track resolves to a QueueItem; missing track stays nil.
        state.library.setOwnedAlbumSongsForTesting([song])
        let item = try #require(state.queueItem(for: owned))
        #expect(item.songID == "song-2")
        #expect(item.title == "Mushroom")
        #expect(item.artist == "Can")
        #expect(state.queueItem(for: missing) == nil)
    }

    @Test func resolvedQueueItemCanBeAddedToQueue() throws {
        let state = AppState()
        let first = try makeAlbumSong(id: "song-1", title: "Paperhouse", track: 1, duration: 448)
        let second = try makeAlbumSong(id: "song-2", title: "Mushroom", track: 2, duration: 243)
        state.library.setOwnedAlbumSongsForTesting([first, second])

        let track1 = TrackItem(id: 0, title: "Paperhouse", duration: "7:28", format: "FLAC", owned: true, playing: false, songID: "song-1", trackNumber: 1)
        let track2 = TrackItem(id: 1, title: "Mushroom", duration: "4:03", format: "FLAC", owned: true, playing: false, songID: "song-2", trackNumber: 2)

        let item1 = try #require(state.queueItem(for: track1))
        let item2 = try #require(state.queueItem(for: track2))

        state.player.addToQueue(item1)
        state.player.playNext(item2)
        #expect(state.player.queue.upNext.map { $0.songID }.contains("song-2"))
    }
}
