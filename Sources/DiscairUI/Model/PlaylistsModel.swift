import DiscairAudio
import DiscairCore
import DiscairLibrarian
import Foundation
import Observation

protocol PlaylistSource: Sendable {
    func libraryPlaylists() async throws -> [LibraryPlaylist]
    func libraryPlaylist(id: String) async throws -> LibraryPlaylistDetail
    func createLibraryPlaylist(name: String, trackIDs: [String]) async throws -> LibraryPlaylistDetail
    func updateLibraryPlaylist(id: String, name: String?, trackIDs: [String]?) async throws -> LibraryPlaylistDetail
    func librarySongs(query: String?, sort: String?, order: String?, cursor: String?, limit: Int) async throws -> LibraryPage<LibraryTrack>
}

extension LibrarianClient: PlaylistSource {}

@MainActor
@Observable
final class PlaylistsModel {
    static let radioGemsName = "Radio Gems"

    struct PendingSong: Codable, Equatable {
        let artist: String
        let title: String
        let album: String?
    }

    private(set) var lists: [LibraryPlaylist] = []
    private(set) var pending: [PendingSong] = []
    private(set) var connected = false
    private(set) var isWriting = false
    private(set) var loadError: String?
    private(set) var contentRevision = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let retryDelay: Duration
    @ObservationIgnored private var source: (any PlaylistSource)?
    @ObservationIgnored private var storageKey: String?
    @ObservationIgnored private var username: String?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var connection = UUID()
    @ObservationIgnored private var catalogRevision = 0

    init(defaults: UserDefaults, retryDelay: Duration = .seconds(60)) {
        self.defaults = defaults
        self.retryDelay = retryDelay
    }

    var writable: [LibraryPlaylist] { lists.filter { $0.owner.isEmpty || $0.owner == username } }
    var radioGems: LibraryPlaylist? { writable.first { $0.name == Self.radioGemsName } }
    func configure(source: (any PlaylistSource)?, scope: String? = nil, username: String? = nil) {
        syncTask?.cancel()
        syncTask = nil
        connection = UUID()
        self.source = source
        self.username = username
        connected = source != nil
        lists = []
        pending = []
        isWriting = false
        loadError = nil
        contentRevision += 1
        storageKey = scope.map { "radio-gems.v1|\($0)" }
        if let storageKey, let data = defaults.data(forKey: storageKey) {
            pending = (try? JSONDecoder().decode([PendingSong].self, from: data)) ?? []
        }
        startSync()
    }

    func load() async {
        guard let source else { return }
        let connection = self.connection
        let catalogRevision = self.catalogRevision
        do {
            let lists = try await source.libraryPlaylists()
            guard !Task.isCancelled, connection == self.connection, catalogRevision == self.catalogRevision else { return }
            self.lists = lists
            loadError = nil
        } catch {
            guard !Task.isCancelled, connection == self.connection, catalogRevision == self.catalogRevision else { return }
            loadError = "Could not load playlists from Librarian."
        }
    }

    func songs(for id: String) async throws -> [QueueItem] {
        guard let source else { return [] }
        let connection = self.connection
        let detail = try await source.libraryPlaylist(id: id)
        try checkConnection(connection)
        return detail.tracks.compactMap { PlayerModel.item($0) }
    }

    func remember(_ song: PendingSong) {
        guard connected, !LibrarySearch.fold(song.artist).isEmpty, !LibrarySearch.fold(song.title).isEmpty,
              !pending.contains(song) else { return }
        pending.append(song)
        persist()
        startSync()
    }

    func add(songID: String, to playlist: LibraryPlaylist?) async -> Bool {
        guard let source, !isWriting else { return false }
        if let playlist, !writable.contains(where: { $0.id == playlist.id }) { return false }
        let connection = self.connection
        isWriting = true
        defer { if connection == self.connection { isWriting = false } }
        do {
            if let playlist {
                try await append(songIDs: [songID], to: playlist, source: source, connection: connection)
            } else {
                try await writeRadioGems(ids: [songID], source: source, connection: connection)
            }
            return connection == self.connection
        } catch { return false }
    }

    private func persist() {
        guard let storageKey, let data = try? JSONEncoder().encode(pending) else { return }
        defaults.set(data, forKey: storageKey)
    }

    private func startSync() {
        guard connected, syncTask == nil, !pending.isEmpty else { return }
        let connection = self.connection
        // Downloads can take time and their songs only get IDs once Navidrome has indexed them.
        syncTask = Task { [weak self, retryDelay] in
            while !Task.isCancelled {
                await self?.syncRadioGems()
                guard self?.connection == connection else { return }
                guard self?.pending.isEmpty == false else { break }
                try? await Task.sleep(for: retryDelay)
            }
            if self?.connection == connection { self?.syncTask = nil }
        }
    }

    private func syncRadioGems() async {
        guard let source, !pending.isEmpty else { return }
        let connection = self.connection

        var resolved: [PendingSong] = []
        var ids: [String] = []
        for song in pending {
            guard connection == self.connection, !Task.isCancelled else { return }
            if let candidates = try? await source.librarySongs(query: song.title, sort: nil, order: nil, cursor: nil, limit: 50),
               let id = Self.match(song, in: candidates.items) {
                resolved.append(song)
                if !ids.contains(id) { ids.append(id) }
            }
        }
        guard !ids.isEmpty, connection == self.connection, !Task.isCancelled, !isWriting else { return }
        isWriting = true
        defer { if connection == self.connection { isWriting = false } }
        do {
            try await writeRadioGems(ids: ids, source: source, connection: connection)
            pending.removeAll { resolved.contains($0) }
            persist()
        } catch {
            // Keep the pending requests for the next attempt.
        }
    }

    private func writeRadioGems(ids: [String], source: any PlaylistSource, connection: UUID) async throws {
        // Re-read before creating so a write whose response was lost can be retried safely.
        let lists = try await source.libraryPlaylists()
        try checkConnection(connection)
        self.lists = lists
        catalogRevision += 1
        loadError = nil
        if let playlist = radioGems {
            try await append(songIDs: ids, to: playlist, source: source, connection: connection)
        } else {
            let playlist = try await source.createLibraryPlaylist(name: Self.radioGemsName, trackIDs: ids)
            try checkConnection(connection)
            catalogRevision += 1
            self.lists.append(playlist.summary)
            contentRevision += 1
        }
    }

    private func append(songIDs: [String], to playlist: LibraryPlaylist, source: any PlaylistSource, connection: UUID) async throws {
        let detail = try await source.libraryPlaylist(id: playlist.id)
        try checkConnection(connection)
        let orderedIDs = detail.tracks.compactMap(\.navidromeID).filter { !$0.isEmpty }
        guard orderedIDs.count == detail.trackCount, orderedIDs.count == detail.tracks.count else {
            throw DiscairError.server(status: 200, message: "Playlist track IDs are incomplete.")
        }
        var existing = Set(orderedIDs)
        let missing = songIDs.filter { existing.insert($0).inserted }
        guard !missing.isEmpty else { return }
        let updated = try await source.updateLibraryPlaylist(id: playlist.id, name: nil, trackIDs: orderedIDs + missing)
        try checkConnection(connection)
        catalogRevision += 1
        if let index = lists.firstIndex(where: { $0.id == playlist.id }) {
            lists[index] = updated.summary
        }
        contentRevision += 1
    }

    private func checkConnection(_ connection: UUID) throws {
        guard connection == self.connection, !Task.isCancelled else { throw CancellationError() }
    }

    static func match(_ song: PendingSong, in candidates: [LibraryTrack]) -> String? {
        let title = LibrarySearch.fold(song.title)
        let artist = LibrarySearch.fold(song.artist)
        let album = song.album.map(LibrarySearch.fold)
        let matches = candidates.filter {
            LibrarySearch.fold($0.title) == title && $0.artist.map(LibrarySearch.fold) == artist
                && (album == nil || $0.album.map(LibrarySearch.fold) == album)
        }
        return matches.count == 1 ? matches.first?.navidromeID : nil
    }
}
