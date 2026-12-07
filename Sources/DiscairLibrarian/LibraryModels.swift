import Foundation

public enum LibraryIndexState: String, Decodable, Sendable {
    case fresh, stale, building, unavailable
}

public enum LibrarySearchType: String, CaseIterable, Decodable, Sendable {
    case artist, album, song, genre
}

public enum LibrarySearchEvent: Sendable {
    case capabilities(LibrarySearchCapabilities)
    case result(LibrarySearchResult)
    case source(LibrarySearchSource)
    case done(LibrarySearchDone)
}

public struct LibraryPage<Item: Decodable & Sendable>: Decodable, Sendable {
    public let items: [Item]
    public let nextCursor: String?
    public let total: Int?
    public let indexState: LibraryIndexState
    public let snapshotAt: String?

    enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
        case total
        case indexState = "index_state"
        case snapshotAt = "snapshot_at"
    }
}

public struct LibraryArtist: Decodable, Sendable {
    public let id: String
    public let key: String
    public let name: String
    public let albumCount: Int
    public let plays: Int?
    public let playCount: Int
    public let added: String?
    public let artworkURL: URL?

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case name
        case albumCount = "album_count"
        case plays
        case playCount = "play_count"
        case added
        case artworkURL = "artwork_url"
    }

    public init(id: String, key: String, name: String, albumCount: Int) {
        self.id = id
        self.key = key
        self.name = name
        self.albumCount = albumCount
        plays = nil
        playCount = 0
        added = nil
        artworkURL = nil
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        key = try values.decode(String.self, forKey: .key)
        name = try values.decode(String.self, forKey: .name)
        albumCount = try values.decode(Int.self, forKey: .albumCount)
        plays = try values.decodeIfPresent(Int.self, forKey: .plays)
        playCount = try values.decodeIfPresent(Int.self, forKey: .playCount) ?? 0
        added = try values.decodeIfPresent(String.self, forKey: .added)
        artworkURL = try values.decodeIfPresent(URL.self, forKey: .artworkURL)
    }
}

public struct LibraryAlbum: Decodable, Sendable {
    public let id: String
    public let key: String
    public let name: String
    public let artist: String
    public let artistKey: String
    public let year: Int?
    public let added: String?
    public let songCount: Int
    public let artworkURL: URL?

    /// Album rows carry the two route keys joined by a slash.
    public var pageKeys: AlbumPageKeys? {
        let parts = key.split(separator: "/", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        return AlbumPageKeys(artist: String(parts[0]), album: String(parts[1]))
    }

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case name
        case artist
        case artistKey = "artist_key"
        case year
        case added
        case songCount = "song_count"
        case artworkURL = "artwork_url"
    }
}

public struct LibraryGenre: Decodable, Sendable {
    public let name: String
    public let tag: String
    public let albumCount: Int
    public let songCount: Int
    public let coverIDs: [String]

    enum CodingKeys: String, CodingKey {
        case name
        case tag
        case albumCount = "album_count"
        case songCount = "song_count"
        case coverIDs = "cover_ids"
    }

    public init(name: String, tag: String, albumCount: Int = 0, songCount: Int = 0, coverIDs: [String] = []) {
        self.name = name
        self.tag = tag
        self.albumCount = albumCount
        self.songCount = songCount
        self.coverIDs = coverIDs
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        name = try fields.decode(String.self, forKey: .name)
        tag = try fields.decode(String.self, forKey: .tag)
        albumCount = try fields.decode(Int.self, forKey: .albumCount)
        songCount = try fields.decode(Int.self, forKey: .songCount)
        coverIDs = try fields.decodeIfPresent([String].self, forKey: .coverIDs) ?? []
    }
}

public struct LibraryTrack: Decodable, Sendable {
    public let id: String?
    public let navidromeID: String?
    public let title: String
    public let artist: String?
    public let artistKey: String?
    public let album: String?
    public let albumID: String?
    public let albumKey: String?
    public let albumArtistKey: String?
    public let year: Int?
    public let added: String?
    public let duration: Int?
    public let durationSeconds: Int?
    public let bitRate: Int?
    public let suffix: String?
    public let samplingRate: Int?
    public let bitDepth: Int?
    public let trackNumber: Int?
    public let discNumber: Int?
    public let artworkURL: URL?
    public let owned: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case navidromeID = "navidrome_id"
        case title
        case artist
        case artistKey = "artist_key"
        case album
        case albumID = "album_id"
        case albumKey = "album_key"
        case albumArtistKey = "album_artist_key"
        case year
        case added
        case duration
        case durationSeconds = "duration_seconds"
        case bitRate = "bit_rate"
        case suffix
        case samplingRate = "sampling_rate"
        case bitDepth = "bit_depth"
        case trackNumber = "track_number"
        case discNumber = "disc_number"
        case artworkURL = "artwork_url"
        case owned
    }
}

public struct LibraryPlaylist: Decodable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let owner: String
    public let comment: String
    public let isPublic: Bool
    public let trackCount: Int
    public let duration: Int?
    public let changed: String?
    public let artworkURL: URL?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case owner
        case comment
        case isPublic = "public"
        case trackCount = "track_count"
        case duration
        case changed
        case artworkURL = "artwork_url"
    }
}

public struct LibraryPlaylistDetail: Decodable, Sendable {
    public let id: String
    public let name: String
    public let owner: String
    public let comment: String
    public let isPublic: Bool
    public let trackCount: Int
    public let duration: Int?
    public let changed: String?
    public let artworkURL: URL?
    public let tracks: [LibraryTrack]

    public var summary: LibraryPlaylist {
        LibraryPlaylist(id: id, name: name, owner: owner, comment: comment, isPublic: isPublic,
                        trackCount: trackCount, duration: duration, changed: changed, artworkURL: artworkURL)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case owner
        case comment
        case isPublic = "public"
        case trackCount = "track_count"
        case duration
        case changed
        case artworkURL = "artwork_url"
        case tracks
    }
}

public struct LibrarySearchResult: Decodable, Sendable {
    public let type: LibrarySearchType
    public let owned: Bool
    public let id: String
    public let key: String
    public let name: String
    public let mbid: String?
    public let sources: [String]
    public let artworkURL: URL?
    public let albumCount: Int?
    public let genre: String?
    public let artist: String?
    public let artistKey: String?
    public let year: Int?
    public let releaseGroupMBID: String?
    public let album: String?
    public let albumID: String?
    public let duration: Int?
    public let trackNumber: Int?
    public let suffix: String?
    public let bitRate: Int?
    public let samplingRate: Int?
    public let bitDepth: Int?
    public let quality: String?
    public let tag: String?
    public let tagSource: String?
    public let ownedCandidates: [String]?

    enum CodingKeys: String, CodingKey {
        case type
        case owned
        case id
        case key
        case name
        case mbid
        case sources
        case artworkURL = "artwork_url"
        case albumCount = "album_count"
        case genre
        case artist
        case artistKey = "artist_key"
        case year
        case releaseGroupMBID = "release_group_mbid"
        case album
        case albumID = "album_id"
        case duration
        case trackNumber = "track_number"
        case suffix
        case bitRate = "bit_rate"
        case samplingRate = "sampling_rate"
        case bitDepth = "bit_depth"
        case quality
        case tag
        case tagSource = "tag_source"
        case ownedCandidates = "owned_candidates"
    }
}

public struct LibrarySearchCapabilities: Decodable, Sendable {
    public let types: [String:LibraryAvailability]
    public let sources: [String:LibraryAvailability]
    public let ownedIndex: LibraryOwnedIndex

    enum CodingKeys: String, CodingKey {
        case types
        case sources
        case ownedIndex = "owned_index"
    }
}

public struct LibraryOwnedIndex: Decodable, Sendable {
    public let available: Bool
    public let reason: String?
    public let state: LibraryIndexState
}

public struct LibraryAvailability: Decodable, Sendable {
    public let available: Bool
    public let reason: String?
}

public struct LibrarySearchSource: Decodable, Sendable {
    public let source: String
    public let state: String
    public let count: Int?
    public let ms: Int?
}

public struct LibrarySearchDone: Decodable, Sendable {
    public let elapsedMS: Int
    public let deadlineHit: Bool
    public let partial: Bool

    enum CodingKeys: String, CodingKey {
        case elapsedMS = "elapsed_ms"
        case deadlineHit = "deadline_hit"
        case partial
    }
}

public struct LibraryArtistDetail: Decodable, Sendable {
    public let capabilities: LibraryDetailCapabilities
    public let sections: LibraryArtistSections
    public let done: LibraryDetailDone
}

public struct LibraryArtistSections: Decodable, Sendable {
    public let artist: LibraryArtistSection?
    public let ownedAlbums: LibraryDetailItems<LibraryArtistAlbum>?
    public let ownedTracks: LibraryDetailItems<LibraryTrack>?
    public let topSongs: LibraryDetailItems<LibraryTopSong>?
    public let albums: LibraryDetailItems<ArtistAlbumEntry>?
    public let similar: LibraryDetailItems<SimilarArtistEntry>?
    public let bio: LibraryBioSection?

    enum CodingKeys: String, CodingKey {
        case artist
        case ownedAlbums = "owned_albums"
        case ownedTracks = "owned_tracks"
        case topSongs = "top_songs"
        case albums
        case similar
        case bio
    }
}

public struct LibraryTopSong: Decodable, Sendable {
    public let name: String
    public let rank: Int?
    public let owned: Bool
    public let navidromeID: String?
    public let duration: Int?
    public let bitRate: Int?
    public let suffix: String?
    public let samplingRate: Int?
    public let bitDepth: Int?
    public let trackNumber: Int?
    public let discNumber: Int?
    public let artworkURL: URL?
    public let album: String?
    public let artist: String?
    public let listenCount: Int?
    public let source: String?
    public let downloadEligible: Bool?

    enum CodingKeys: String, CodingKey {
        case name
        case rank
        case owned
        case navidromeID = "navidrome_id"
        case duration
        case bitRate = "bit_rate"
        case suffix
        case samplingRate = "sampling_rate"
        case bitDepth = "bit_depth"
        case trackNumber = "track_number"
        case discNumber = "disc_number"
        case artworkURL = "artwork_url"
        case album
        case artist
        case listenCount = "listen_count"
        case source
        case downloadEligible = "download_eligible"
    }
}

public struct LibraryArtistSection: Decodable, Sendable {
    public let available: Bool
    public let complete: Bool
    public let reason: String?
    public let artist: LibraryArtistHeader?
}

public struct LibraryArtistHeader: Decodable, Sendable {
    public let id: String?
    public let name: String
    public let mbid: String?
    public let owned: Bool
    public let albumCount: Int
    public let genre: String?
    public let canonicalKey: String?
    public let playCount: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case mbid
        case owned
        case albumCount = "album_count"
        case genre
        case canonicalKey = "canonical_key"
        case playCount = "play_count"
    }
}

public struct LibraryArtistAlbum: Decodable, Sendable {
    public let id: String
    public let name: String
    public let key: String
    public let year: Int?
    public let songCount: Int
    public let artworkURL: URL?
    public let releaseGroupMBID: String?

    /// Album rows carry the two route keys joined by a slash.
    public var pageKeys: AlbumPageKeys? {
        let parts = key.split(separator: "/", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        return AlbumPageKeys(artist: String(parts[0]), album: String(parts[1]))
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case key
        case year
        case songCount = "song_count"
        case artworkURL = "artwork_url"
        case releaseGroupMBID = "release_group_mbid"
    }
}

public struct LibraryBioSection: Decodable, Sendable {
    public let available: Bool
    public let complete: Bool
    public let reason: String?
    public let fetchedAt: String?
    public let bio: LibraryArtistBio?

    enum CodingKeys: String, CodingKey {
        case available
        case complete
        case reason
        case fetchedAt = "fetched_at"
        case bio
    }
}

public struct LibraryArtistBio: Decodable, Sendable {
    public let text: String
    public let source: String
}

public struct LibraryAlbumDetail: Decodable, Sendable {
    public let capabilities: LibraryDetailCapabilities
    public let sections: LibraryAlbumSections
    public let done: LibraryDetailDone
}

public struct LibraryAlbumSections: Decodable, Sendable {
    public let description: LibraryAlbumDescriptionSection?
    public let album: LibraryAlbumSection?
    public let tracks: LibraryDetailItems<LibraryTrack>?
    public let similarArtists: LibraryDetailItems<SimilarArtistEntry>?
    public let similarAlbums: LibraryDetailItems<SimilarAlbumEntry>?
    public let reviews: LibraryReviewsSection?

    enum CodingKeys: String, CodingKey {
        case album
        case tracks
        case similarArtists = "similar_artists"
        case similarAlbums = "similar_albums"
        case reviews, description
    }
}

public struct LibraryAlbumSection: Decodable, Sendable {
    public let available: Bool
    public let complete: Bool
    public let reason: String?
    public let album: LibraryAlbumHeader?
}

public struct LibraryAlbumHeader: Decodable, Sendable {
    public let id: String?
    public let name: String
    public let artist: String
    public let artistKey: String
    public let key: String
    public let year: Int?
    public let owned: Bool
    public let artworkURL: URL?
    public let releaseGroupMBID: String?
    public let songCount: Int?
    public let quality: String?
    public let editionIdentity: EditionIdentity?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case artist
        case artistKey = "artist_key"
        case key
        case year
        case owned
        case artworkURL = "artwork_url"
        case releaseGroupMBID = "release_group_mbid"
        case songCount = "song_count"
        case quality
        case editionIdentity = "edition_identity"
    }
}

public struct LibraryReviewsSection: Decodable, Sendable {
    public let available: Bool
    public let complete: Bool
    public let reason: String?
    public let fetchedAt: String?
    public let reviews: AlbumReviews?

    enum CodingKeys: String, CodingKey {
        case available
        case complete
        case reason
        case fetchedAt = "fetched_at"
        case reviews
    }
}

public struct LibraryDetailItems<Item: Decodable & Sendable>: Decodable, Sendable {
    public let available: Bool
    public let complete: Bool
    public let reason: String?
    public let fetchedAt: String?
    public let items: [Item]

    enum CodingKeys: String, CodingKey {
        case available
        case complete
        case reason
        case fetchedAt = "fetched_at"
        case items
    }
}

public struct LibraryDetailDone: Decodable, Sendable {
    public let partial: Bool
}

public struct LibraryDetailCapabilities: Decodable, Sendable {
    public let sections: [String: LibraryAvailability]
    public let ownedIndex: LibraryOwnedIndex

    enum CodingKeys: String, CodingKey {
        case sections
        case ownedIndex = "owned_index"
    }
}

public struct LibraryAlbumDescriptionSection: Decodable, Sendable {
    public let available: Bool
    public let complete: Bool
    public let reason: String?
    public let description: AlbumDescription?
}
