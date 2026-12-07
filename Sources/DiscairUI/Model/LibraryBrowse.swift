import DiscairCore
import DiscairLibrarian
import Foundation
import Observation

/// Cursor state belongs to one collection and one set of query parameters.
@MainActor
@Observable
final class LibraryBrowsePage<Item: Decodable & Sendable> {
    private(set) var items: [Item] = []
    private(set) var nextCursor: String?
    private(set) var total: Int?
    private(set) var loading = false
    private(set) var error: String?
    private var snapshot: String?
    private var generation = 0

    typealias Fetch = (String?) async throws -> LibraryPage<Item>

    func reset() {
        generation += 1
        items = []
        nextCursor = nil
        total = nil
        snapshot = nil
        loading = false
        error = nil
    }

    func start(_ fetch: Fetch) async {
        reset()
        await read(cursor: nil, fetch)
    }

    func more(from cursor: String? = nil, _ fetch: Fetch) async {
        guard let nextCursor, cursor == nil || cursor == nextCursor else { return }
        await read(cursor: nextCursor, fetch)
    }

    private func read(cursor: String?, _ fetch: Fetch) async {
        guard !loading, !Task.isCancelled else { return }
        let request = generation
        loading = true
        error = nil
        defer { if generation == request { loading = false } }
        do {
            var page = try await fetch(cursor)
            guard generation == request, !Task.isCancelled else { return }
            let changed = cursor != nil && page.snapshotAt != snapshot
            if changed {
                page = try await fetch(nil)
                guard generation == request, !Task.isCancelled else { return }
            }
            guard page.indexState == .fresh || page.indexState == .stale else {
                error = page.indexState == .building ? "The library index is building." : "The library index is unavailable."
                return
            }
            if cursor == nil || changed { items = page.items } else { items += page.items }
            snapshot = page.snapshotAt
            total = page.total
            nextCursor = !changed && page.nextCursor == cursor ? nil : page.nextCursor
        } catch {
            guard generation == request, !Task.isCancelled else { return }
            self.error = ErrorMapping.map(error).summary
        }
    }
}

@MainActor
@Observable
final class LibraryBrowse {
    private(set) var client: LibrarianClient?
    private(set) var connection = 0
    let artists = LibraryBrowsePage<LibraryArtist>()
    let albums = LibraryBrowsePage<LibraryAlbum>()
    let recent = LibraryBrowsePage<LibraryAlbum>()

    func configure(_ client: LibrarianClient?) {
        self.client = client
        connection += 1
        artists.reset()
        albums.reset()
        recent.reset()
    }

    static func artist(_ artist: LibraryArtist, index: Int) -> ArtistItem {
        ArtistItem(id: index, remoteID: artist.id, name: artist.name, albumCount: artist.albumCount, artistKey: artist.key)
    }

    static func album(_ album: LibraryAlbum, index: Int) -> AlbumItem {
        AlbumItem(id: index, title: album.name, artist: album.artist, year: album.year ?? 0, genre: "",
                  format: "", owned: true, hue: LibraryModel.hue(for: album.name), remoteID: album.id,
                  ownedArtworkURL: album.artworkURL, songCount: album.songCount, albumPageKeys: album.pageKeys)
    }

    static func song(_ song: LibraryTrack, index: Int) -> SongRow {
        let title = song.album ?? ""
        let artist = song.artist ?? "Unknown artist"
        let keys = song.albumArtistKey.flatMap { artistKey in
            song.albumKey.map { AlbumPageKeys(artist: artistKey, album: $0) }
        }
        let cover = AlbumItem(id: index, title: title, artist: artist, year: song.year ?? 0, genre: "",
                              format: "", owned: true, hue: LibraryModel.hue(for: title), remoteID: song.albumID,
                              ownedArtworkURL: song.artworkURL, albumPageKeys: keys)
        let suffix = song.suffix?.uppercased() ?? ""
        let format: String
        if let depth = song.bitDepth, depth > 0, let rate = song.samplingRate, rate >= 1000, !suffix.isEmpty {
            format = "\(suffix) \(depth)/\(rate / 1000)"
        } else {
            format = suffix
        }
        return SongRow(id: index, album: 0, title: song.title, artist: artist, genre: "", format: format,
                       bitrate: song.bitRate.map { "\($0) kb" } ?? "", lastPlayed: "", added: LibraryModel.shortDate(song.added),
                       year: song.year ?? 0, plays: 0, remoteID: song.navidromeID, cover: cover, suffix: song.suffix,
                       seconds: Double(song.duration ?? song.durationSeconds ?? 0), track: song.trackNumber, disc: song.discNumber,
                       bitrateKbps: song.bitRate ?? 0, addedAt: LibraryModel.date(song.added))
    }
}
