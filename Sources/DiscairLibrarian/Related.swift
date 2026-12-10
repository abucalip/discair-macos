import Foundation

/// One similar artist on an album or artist page. `owned` is the server's word that the library holds them.
public struct SimilarArtistEntry: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { key.isEmpty ? name.lowercased() : key }
    public let name: String
    public let key: String
    public let owned: Bool
    public let navidromeID: String?
    public let artworkURL: URL?

    enum CodingKeys: String, CodingKey { case name, key, owned, id, artworkUrl = "artwork_url" }

    public init(name: String, key: String = "", owned: Bool = false, navidromeID: String? = nil, artworkURL: URL? = nil) {
        self.name = name; self.key = key; self.owned = owned; self.navidromeID = navidromeID; self.artworkURL = artworkURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = ((try? c.decode(String.self, forKey: .name)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        key = (try? c.decode(String.self, forKey: .key)) ?? ""
        owned = (try? c.decode(Bool.self, forKey: .owned)) ?? false
        navidromeID = try? c.decode(String.self, forKey: .id)
        // Only absolute https addresses are used; a server-relative path would need the Librarian address and its login.
        artworkURL = (try? c.decode(String.self, forKey: .artworkUrl)).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
    }
}

/// One similar album the library does not hold.
public struct SimilarAlbumEntry: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { key.isEmpty ? (artist + "|" + name).lowercased() : key }
    public let name: String
    public let artist: String
    public let key: String
    public let year: Int?
    public let owned: Bool
    public let releaseGroupMBID: String?

    enum CodingKeys: String, CodingKey { case name, artist, key, year, owned, releaseGroupMBID = "release_group_mbid" }

    public init(name: String, artist: String, key: String = "", year: Int? = nil, owned: Bool = false, releaseGroupMBID: String? = nil) {
        self.name = name; self.artist = artist; self.key = key; self.year = year; self.owned = owned
        self.releaseGroupMBID = releaseGroupMBID.flatMap { $0.isEmpty ? nil : $0 }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = ((try? c.decode(String.self, forKey: .name)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        artist = ((try? c.decode(String.self, forKey: .artist)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        key = (try? c.decode(String.self, forKey: .key)) ?? ""
        year = try? c.decode(Int.self, forKey: .year)
        owned = (try? c.decode(Bool.self, forKey: .owned)) ?? false
        releaseGroupMBID = (try? c.decodeIfPresent(String.self, forKey: .releaseGroupMBID)).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// A track the server lists for an album page (owned and missing tracks together).
public struct RelatedTrack: Decodable, Equatable, Sendable {
    public let title: String
    public let number: Int?
    public let durationSeconds: Int?
    public let owned: Bool?
    public let artist: String?
    enum CodingKeys: String, CodingKey { case title, number = "track_number", durationSeconds = "duration_seconds", owned, artist }

    public init(title: String, number: Int? = nil, durationSeconds: Int? = nil, owned: Bool? = nil, artist: String? = nil) {
        self.title = title; self.number = number; self.durationSeconds = durationSeconds; self.owned = owned
        self.artist = artist
    }
}

/// One album on an artist page (`albums`: owned and not owned together, most listened first).
public struct ArtistAlbumEntry: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { key.isEmpty ? name.lowercased() : key }
    public let name: String
    public let key: String
    public let year: Int?
    public let owned: Bool
    /// The library's album id for an owned album, and the MusicBrainz release group when the server knows it (artwork lookups).
    public let albumID: String?
    public let releaseGroupMBID: String?
    public let essential: Bool
    enum CodingKeys: String, CodingKey { case name, key, year, owned, albumID = "id", releaseGroupMBID = "release_group_mbid", essential }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        albumID = (try? c.decodeIfPresent(String.self, forKey: .albumID)).flatMap { $0.isEmpty ? nil : $0 }
        releaseGroupMBID = (try? c.decodeIfPresent(String.self, forKey: .releaseGroupMBID)).flatMap { $0.isEmpty ? nil : $0 }
        name = ((try? c.decode(String.self, forKey: .name)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        key = (try? c.decode(String.self, forKey: .key)) ?? ""
        year = try? c.decode(Int.self, forKey: .year)
        owned = (try? c.decode(Bool.self, forKey: .owned)) ?? false
        essential = (try? c.decodeIfPresent(Bool.self, forKey: .essential)) ?? false
    }
}

/// The server's `done` event: `partial` means a section ended early (its deadline) or failed, so asking again may fill it.
struct PageDone: Decodable { let partial: Bool? }

public struct AlbumPageRelated: Equatable, Sendable {
    public var partial = false
    public var albumArtists: [SimilarArtistEntry] = []
    public var similarArtists: [SimilarArtistEntry] = []
    public var similarAlbums: [SimilarAlbumEntry] = []
    public var tracks: [RelatedTrack] = []
    /// The album's MusicBrainz release group, which keys its artwork index. nil when the server did not say.
    public var releaseGroupMBID: String?
    /// Cached edition, recording, and musical work verification metadata when the server has it.
    public var editionIdentity: EditionIdentity?
}

struct Section<T: Decodable>: Decodable { let items: [T]? }

struct AlbumPageEnvelope: Decodable {
    struct Sections: Decodable {
        let albumArtists: Section<SimilarArtistEntry>?
        let similarArtists: Section<SimilarArtistEntry>?
        let similarAlbums: Section<SimilarAlbumEntry>?
        let tracks: Section<RelatedTrack>?
        struct AlbumBlock: Decodable {
            struct Info: Decodable {
                let releaseGroupMBID: String?
                let editionIdentity: EditionIdentity?
                enum CodingKeys: String, CodingKey {
                    case releaseGroupMBID = "release_group_mbid"
                    case editionIdentity = "edition_identity"
                }
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    releaseGroupMBID = try? c.decodeIfPresent(String.self, forKey: .releaseGroupMBID)
                    editionIdentity = try? c.decodeIfPresent(EditionIdentity.self, forKey: .editionIdentity)
                }
            }
            let album: Info?
        }
        let album: AlbumBlock?
        enum CodingKeys: String, CodingKey { case album, albumArtists = "album_artists", similarArtists = "similar_artists", similarAlbums = "similar_albums", tracks }
    }
    let sections: Sections
    let done: PageDone?
    var related: AlbumPageRelated {
        AlbumPageRelated(partial: done?.partial ?? false, albumArtists: sections.albumArtists?.items ?? [], similarArtists: sections.similarArtists?.items ?? [], similarAlbums: (sections.similarAlbums?.items ?? []).filter { !$0.owned && !$0.name.isEmpty },
                         tracks: sections.tracks?.items ?? [],
                         releaseGroupMBID: sections.album?.album?.releaseGroupMBID.flatMap { $0.isEmpty ? nil : $0 },
                         editionIdentity: sections.album?.album?.editionIdentity)
    }
}

extension AlbumPageRelated {
    private struct SectionHeader: Decodable { let section: String }

    mutating func apply(sectionData data: Data, decoder: JSONDecoder = JSONDecoder()) {
        guard let name = try? decoder.decode(SectionHeader.self, from: data).section else { return }
        switch name {
        case "album":
            if let info = (try? decoder.decode(AlbumPageEnvelope.Sections.AlbumBlock.self, from: data))?.album {
                if let rg = info.releaseGroupMBID, !rg.isEmpty {
                    releaseGroupMBID = rg
                }
                if let identity = info.editionIdentity {
                    editionIdentity = identity
                }
            }
        case "tracks":
            if let items = (try? decoder.decode(Section<RelatedTrack>.self, from: data))?.items, !items.isEmpty {
                tracks = items
            }
        case "album_artists":
            if let items = (try? decoder.decode(Section<SimilarArtistEntry>.self, from: data))?.items, !items.isEmpty {
                albumArtists = items
            }
        case "similar_artists":
            if let items = (try? decoder.decode(Section<SimilarArtistEntry>.self, from: data))?.items, !items.isEmpty {
                similarArtists = items
            }
        case "similar_albums":
            if let items = (try? decoder.decode(Section<SimilarAlbumEntry>.self, from: data))?.items {
                let unowned = items.filter { !$0.owned && !$0.name.isEmpty }
                if !unowned.isEmpty { similarAlbums = unowned }
            }
        default:
            break
        }
    }

    mutating func apply(doneData data: Data, decoder: JSONDecoder = JSONDecoder()) {
        if let done = try? decoder.decode(PageDone.self, from: data) {
            partial = done.partial ?? false
        }
    }
}

/// One of an artist's most listened songs (`top_songs` on the artist page).
public struct TopSongEntry: Decodable, Equatable, Sendable, Identifiable {
    public var id: Int { rank }
    public let rank: Int
    public let name: String
    public let listenCount: Int?
    public let source: String?
    public let owned: Bool
    public let album: String?
    public let artist: String?
    public let downloadEligible: Bool?

    enum CodingKeys: String, CodingKey {
        case rank, name, listenCount = "listen_count", source, owned, album, artist
        case downloadEligible = "download_eligible"
    }

    public init(rank: Int, name: String, listenCount: Int? = nil, source: String? = nil, owned: Bool = false, album: String? = nil) {
        self.rank = rank; self.name = name; self.listenCount = listenCount; self.source = source; self.owned = owned; self.album = album
        artist = nil
        downloadEligible = nil
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rank = (try? c.decode(Int.self, forKey: .rank)) ?? 0
        name = ((try? c.decode(String.self, forKey: .name)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        listenCount = try? c.decode(Int.self, forKey: .listenCount)
        source = try? c.decode(String.self, forKey: .source)
        owned = (try? c.decode(Bool.self, forKey: .owned)) ?? false
        album = (try? c.decode(String.self, forKey: .album)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        artist = try? c.decode(String.self, forKey: .artist)
        downloadEligible = try? c.decode(Bool.self, forKey: .downloadEligible)
    }

    /// "7.6K", "1.2M", or the plain number; nil when the source gave no count.
    public var listensText: String? {
        guard let n = listenCount, n > 0 else { return nil }
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fK", Double(n) / 1_000) }
        return String(n)
    }
}

/// The parts of an artist page the macOS app shows besides the library's own albums.
public struct ArtistPageRelated: Equatable, Sendable {
    public var partial = false
    public var albums: [ArtistAlbumEntry] = []
    public var similar: [SimilarArtistEntry] = []
    public var bio: String?
    public var bioSource: String?
    public var topSongs: [TopSongEntry] = []
    public var identity: ArtistIdentityMetadata?
}

struct ArtistPageEnvelope: Decodable {
    struct ArtistSection: Decodable { let artist: ArtistIdentityMetadata? }
    struct Bio: Decodable { let text: String?; let source: String? }
    struct BioSection: Decodable { let bio: Bio? }
    struct Sections: Decodable {
        let artist: ArtistSection?
        let similar: Section<SimilarArtistEntry>?
        let bio: BioSection?
        let topSongs: Section<TopSongEntry>?
        let albums: Section<ArtistAlbumEntry>?
        enum CodingKeys: String, CodingKey { case artist, similar, bio, albums, topSongs = "top_songs" }
    }
    let sections: Sections
    let done: PageDone?
    var related: ArtistPageRelated {
        let text = sections.bio?.bio?.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawIdentity = sections.artist?.artist
        let identity = (rawIdentity?.isEmpty == false) ? rawIdentity : nil
        return ArtistPageRelated(partial: done?.partial ?? false, albums: (sections.albums?.items ?? []).filter { !$0.name.isEmpty }, similar: sections.similar?.items ?? [], bio: (text?.isEmpty == false) ? text : nil,
                                 bioSource: sections.bio?.bio?.source,
                                 topSongs: (sections.topSongs?.items ?? []).filter { !$0.name.isEmpty }.sorted { $0.rank < $1.rank },
                                 identity: identity)
    }
}
