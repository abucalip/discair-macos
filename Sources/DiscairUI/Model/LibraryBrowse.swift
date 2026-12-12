import DiscairCore
import DiscairLibrarian
import Foundation
import Observation

typealias LibraryBrowsePage<Item: Decodable & Sendable> = MappedBrowsePage<Item, Item>

/// Cursor state belongs to one collection and one set of query parameters.
@MainActor
@Observable
final class MappedBrowsePage<Item: Decodable & Sendable, Row> {
    private(set) var items: [Row] = []
    private let convert: ([Item], Int) -> [Row]

    init(convert: @escaping ([Item], Int) -> [Row]) { self.convert = convert }
    convenience init() where Item == Row { self.init { items, _ in items } }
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
            if cursor == nil || changed {
                items = convert(page.items, 0)
            } else {
                let rows = convert(page.items, items.count)
                items += rows
            }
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
    let albums = LibraryBrowsePage<LibraryAlbum>()
    let recent = LibraryBrowsePage<LibraryAlbum>()

    @ObservationIgnored private var directory: (artists: [LibraryArtist], expires: ContinuousClock.Instant)?

    func cachedArtists(at now: ContinuousClock.Instant = .now) -> [LibraryArtist]? {
        guard let directory, now < directory.expires else { return nil }
        return directory.artists
    }

    func cacheArtists(_ artists: [LibraryArtist], connection: Int, at now: ContinuousClock.Instant = .now) {
        guard connection == self.connection else { return }
        directory = (artists, now.advanced(by: .seconds(300)))
    }

    func configure(_ client: LibrarianClient?) {
        self.client = client
        connection += 1
        directory = nil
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

    static func artistAlbum(_ album: LibraryArtistAlbum, artist: String, index: Int) -> AlbumItem {
        AlbumItem(id: index, title: album.name, artist: artist, year: album.year ?? 0, genre: "",
                  format: "", owned: true, hue: LibraryModel.hue(for: album.name), remoteID: album.id,
                  ownedArtworkURL: album.artworkURL, songCount: album.songCount,
                  releaseGroupMBID: album.releaseGroupMBID, albumPageKeys: album.pageKeys)
    }

    static func trackFormat(suffix: String?, bitDepth: Int?, samplingRate: Int?) -> String {
        let ext = suffix?.uppercased() ?? ""
        if let depth = bitDepth, depth > 0, let rate = samplingRate, rate >= 1000, !ext.isEmpty {
            return "\(ext) \(depth)/\(rate / 1000)"
        }
        return ext
    }

    static func trackFormat(_ track: LibraryTrack) -> String {
        trackFormat(suffix: track.suffix, bitDepth: track.bitDepth, samplingRate: track.samplingRate)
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
        let format = trackFormat(song)
        return SongRow(id: index, album: 0, title: song.title, artist: artist, genre: "", format: format,
                       bitrate: song.bitRate.map { "\($0) kb" } ?? "", lastPlayed: "", added: LibraryModel.shortDate(song.added),
                       year: song.year ?? 0, plays: 0, remoteID: song.navidromeID, cover: cover, suffix: song.suffix,
                       seconds: Double(song.duration ?? song.durationSeconds ?? 0), track: song.trackNumber, disc: song.discNumber,
                       bitrateKbps: song.bitRate ?? 0, addedAt: LibraryModel.date(song.added))
    }

    static func searchArtist(_ result: LibrarySearchResult, index: Int) -> ArtistItem {
        ArtistItem(id: index, remoteID: result.id, name: result.name, albumCount: result.albumCount ?? 0,
                   musicBrainzID: result.mbid, artistKey: result.key)
    }

    static func searchAlbum(_ result: LibrarySearchResult, index: Int) -> AlbumItem {
        let keys = result.artistKey.map { AlbumPageKeys(artist: $0, album: result.key.split(separator: "/", maxSplits: 1).last.map(String.init) ?? result.key) }
        return AlbumItem(id: index, title: result.name, artist: result.artist ?? "Unknown artist",
                         year: result.year ?? 0, genre: result.genre ?? "", format: "", owned: true,
                         hue: LibraryModel.hue(for: result.name), remoteID: result.id,
                         ownedArtworkURL: result.artworkURL, releaseGroupMBID: result.releaseGroupMBID, albumPageKeys: keys)
    }

    static func searchSong(_ result: LibrarySearchResult, index: Int) -> SongRow {
        let albumTitle = result.album ?? ""
        let artist = result.artist ?? "Unknown artist"
        let cover = AlbumItem(id: index, title: albumTitle, artist: artist, year: result.year ?? 0,
                              genre: result.genre ?? "", format: "", owned: result.owned,
                              hue: LibraryModel.hue(for: albumTitle), remoteID: result.albumID,
                              ownedArtworkURL: result.artworkURL)
        let format = result.quality ?? trackFormat(suffix: result.suffix, bitDepth: result.bitDepth, samplingRate: result.samplingRate)
        return SongRow(id: index, album: 0, title: result.name, artist: artist, genre: result.genre ?? "",
                       format: format, bitrate: result.bitRate.map { "\($0) kb" } ?? "", lastPlayed: "", added: "",
                       year: result.year ?? 0, plays: 0, remoteID: result.id, cover: cover, suffix: result.suffix,
                       seconds: Double(result.duration ?? 0), track: result.trackNumber, disc: nil,
                       bitrateKbps: result.bitRate ?? 0)
    }
}
