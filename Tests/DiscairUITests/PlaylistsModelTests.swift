import DiscairNavidrome
import Foundation
import Testing
@testable import DiscairUI

private actor PlaylistServer: PlaylistSource {
    var catalog: [NavidromePlaylist] = []
    var library: [NavidromeSong] = []
    var entries: [String: [String]] = [:]
    var searches = 0
    var failNextWrite = false

    func index(_ songs: [NavidromeSong]) { library = songs }
    func loseNextWriteResponse() { failNextWrite = true }
    func playlists() async throws -> [NavidromePlaylist] { catalog }
    func playlistSongs(id: String) async throws -> [NavidromeSong] {
        (entries[id] ?? []).compactMap { id in library.first { $0.id == id } }
    }

    func createPlaylist(name: String, songIDs: [String]) async throws -> NavidromePlaylist {
        let id = String(catalog.count + 1)
        let data = try JSONEncoder().encode(["id": id, "name": name, "owner": "listener"])
        let playlist = try JSONDecoder().decode(NavidromePlaylist.self, from: data)
        catalog.append(playlist)
        try await addToPlaylist(id: id, songIDs: songIDs)
        return playlist
    }

    func addToPlaylist(id: String, songIDs: [String]) async throws {
        entries[id, default: []].append(contentsOf: songIDs)
        if failNextWrite {
            failNextWrite = false
            throw URLError(.networkConnectionLost)
        }
    }

    func searchSongs(_ query: String, count: Int) async throws -> [NavidromeSong] {
        searches += 1
        return library
    }
}

@MainActor
struct PlaylistsModelTests {
    private let song = PlaylistsModel.PendingSong(artist: "Air", title: "Kelly Watch the Stars", album: "Moon Safari")

    @Test func waitsForIndexingAndRetriesWithoutCreatingDuplicates() async throws {
        let server = PlaylistServer()
        let model = makeModel()
        defer { model.configure(source: nil) }
        model.configure(source: server, scope: "profile", username: "listener")

        let liveVersion = try track(id: "live-version", album: "Live")
        await server.index([liveVersion])
        model.remember(song)
        model.remember(song)
        await waitUntil { await server.searches > 0 }
        #expect(model.pending == [song])
        #expect(try await server.playlists().isEmpty)

        let studioVersion = try track(id: "studio-version", album: "Moon Safari")
        await server.loseNextWriteResponse()
        await server.index([liveVersion, studioVersion])
        await waitUntil { model.pending.isEmpty }

        let playlist = try #require(model.radioGems)
        #expect(try await server.playlists().count == 1)
        #expect(await server.entries[playlist.id] == ["studio-version"])
        #expect(try await model.songs(for: playlist.id).map(\.songID) == ["studio-version"])
    }

    @Test func restoresPendingRequestsForTheSameProfileAndSupportsManualAdds() async throws {
        let server = PlaylistServer()
        let model = makeModel()
        defer { model.configure(source: nil) }
        model.configure(source: server, scope: "first", username: "listener")
        model.remember(song)
        model.configure(source: server, scope: "second", username: "listener")
        #expect(model.pending.isEmpty)
        model.configure(source: server, scope: "first", username: "listener")
        #expect(model.pending == [song])
        model.configure(source: nil)

        let manual = makeModel()
        manual.configure(source: server, scope: "third", username: "listener")
        let studioVersion = try track(id: "studio-version", album: "Moon Safari")
        await server.index([studioVersion])
        let destination = try await server.createPlaylist(name: "Favorites", songIDs: [])
        await manual.load()
        #expect(manual.writable == [destination])
        #expect(await manual.add(songID: studioVersion.id, to: destination))
        #expect(await manual.add(songID: studioVersion.id, to: destination))
        #expect(await server.entries[destination.id] == [studioVersion.id])
    }

    @Test func leavesAmbiguousRecordingsPending() throws {
        let first = try track(id: "first", album: "Moon Safari")
        let second = try track(id: "second", album: "Moon Safari")
        #expect(PlaylistsModel.match(song, in: [first, second]) == nil)
    }

    private func makeModel() -> PlaylistsModel {
        PlaylistsModel(defaults: UserDefaults(suiteName: "playlist-test-\(UUID())")!, retryDelay: .milliseconds(10))
    }

    private func track(id: String, album: String) throws -> NavidromeSong {
        let data = try JSONEncoder().encode(["id": id, "title": song.title, "artist": song.artist, "album": album])
        return try JSONDecoder().decode(NavidromeSong.self, from: data)
    }

    private func waitUntil(_ condition: () async -> Bool) async {
        for _ in 0..<200 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Timed out waiting for playlist sync")
    }
}
