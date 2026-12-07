import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

private actor PlaylistServer: PlaylistSource {
    var catalog: [(id: String, name: String)] = []
    var library: [LibraryTrack] = []
    var entries: [String: [String]] = [:]
    var searches = 0
    var failNextWrite = false

    func index(_ songs: [LibraryTrack]) { library = songs }
    func loseNextWriteResponse() { failNextWrite = true }
    func libraryPlaylists() async throws -> [LibraryPlaylist] {
        try catalog.map { try detail(id: $0.id, name: $0.name).summary }
    }

    func libraryPlaylist(id: String) async throws -> LibraryPlaylistDetail {
        try detail(id: id, name: #require(catalog.first { $0.id == id }?.name))
    }

    func createLibraryPlaylist(name: String, trackIDs: [String]) async throws -> LibraryPlaylistDetail {
        let id = String(catalog.count + 1)
        catalog.append((id, name))
        return try await updateLibraryPlaylist(id: id, name: nil, trackIDs: trackIDs)
    }

    func updateLibraryPlaylist(id: String, name: String?, trackIDs: [String]?) async throws -> LibraryPlaylistDetail {
        entries[id] = trackIDs
        if failNextWrite {
            failNextWrite = false
            throw URLError(.networkConnectionLost)
        }
        return try await libraryPlaylist(id: id)
    }

    private func detail(id: String, name: String) throws -> LibraryPlaylistDetail {
        let ids = entries[id] ?? []
        let tracks = ids.map { id in
            let track = library.first { $0.navidromeID == id }
            return ["id": "index-\(id)", "navidrome_id": id, "title": track?.title ?? id,
                    "artist": track?.artist ?? "", "album": track?.album ?? ""]
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "id": id, "name": name, "owner": "listener", "comment": "", "public": false,
            "track_count": ids.count, "tracks": tracks,
        ])
        return try JSONDecoder().decode(LibraryPlaylistDetail.self, from: data)
    }

    func librarySongs(query: String?, sort: String?, order: String?, cursor: String?, limit: Int) async throws -> LibraryPage<LibraryTrack> {
        searches += 1
        #expect(query == "Kelly Watch the Stars")
        let data = try JSONSerialization.data(withJSONObject: [
            "items": library.compactMap { song -> [String: String]? in
                guard let id = song.navidromeID else { return nil }
                return ["navidrome_id": id, "title": song.title, "artist": song.artist ?? "", "album": song.album ?? ""]
            },
            "index_state": "fresh",
        ])
        return try JSONDecoder().decode(LibraryPage<LibraryTrack>.self, from: data)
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
        #expect(try await server.libraryPlaylists().isEmpty)

        let studioVersion = try track(id: "studio-version", album: "Moon Safari")
        await server.loseNextWriteResponse()
        await server.index([liveVersion, studioVersion])
        await waitUntil { model.pending.isEmpty }

        let playlist = try #require(model.radioGems)
        #expect(try await server.libraryPlaylists().count == 1)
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
        let destination = try await server.createLibraryPlaylist(name: "Favorites", trackIDs: ["old", "other", "old"]).summary
        let studioID = try #require(studioVersion.navidromeID)
        await manual.load()
        #expect(manual.writable == [destination])
        #expect(await manual.add(songID: studioID, to: destination))
        #expect(await manual.add(songID: studioID, to: destination))
        #expect(await server.entries[destination.id] == ["old", "other", "old", studioID])
        let queue = try await manual.songs(for: destination.id)
        #expect(queue.map(\.songID) == ["old", "other", "old", studioID])
        #expect(Set(queue.map(\.id)).count == 4)
        #expect(manual.writable.first?.trackCount == 4)
    }

    @Test func leavesAmbiguousRecordingsPending() throws {
        let first = try track(id: "first", album: "Moon Safari")
        let second = try track(id: "second", album: "Moon Safari")
        #expect(PlaylistsModel.match(song, in: [first, second]) == nil)
    }

    private func makeModel() -> PlaylistsModel {
        PlaylistsModel(defaults: UserDefaults(suiteName: "playlist-test-\(UUID())")!, retryDelay: .milliseconds(10))
    }

    private func track(id: String, album: String) throws -> LibraryTrack {
        let data = try JSONEncoder().encode(["navidrome_id": id, "title": song.title, "artist": song.artist, "album": album])
        return try JSONDecoder().decode(LibraryTrack.self, from: data)
    }

    private func waitUntil(_ condition: () async -> Bool) async {
        for _ in 0..<200 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Timed out waiting for playlist sync")
    }
}
