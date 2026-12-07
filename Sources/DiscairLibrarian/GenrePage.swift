public struct GenrePage: Decodable, Sendable {
    public let capabilities: Capabilities
    public let sections: Sections
    public let done: LibrarySearchDone

    public struct Capabilities: Decodable, Sendable {
        public let sections: [String: LibraryAvailability]
        public let sources: [String: LibraryAvailability]
        public let ownedIndex: LibraryOwnedIndex

        enum CodingKeys: String, CodingKey {
            case sections, sources
            case ownedIndex = "owned_index"
        }
    }

    public struct Sections: Decodable, Sendable {
        public let artists: Section<Artist>
        public let albums: Section<Album>
    }

    public struct Section<Item: Decodable & Sendable>: Decodable, Sendable {
        public let available: Bool
        public let complete: Bool
        public let reason: String?
        public let items: [Item]
    }

    public struct Artist: Decodable, Sendable {
        public let owned: Bool
        public let id: String?
        public let key: String
        public let name: String
        public let mbid: String?
        public let coverID: String?
        public let albumCount: Int?
        public let sources: [String]
        public let attribution: String?

        enum CodingKeys: String, CodingKey {
            case owned, id, key, name, mbid, sources, attribution
            case coverID = "cover_id"
            case albumCount = "album_count"
        }
    }

    public struct Album: Decodable, Sendable {
        public let owned: Bool
        public let id: String?
        public let key: String
        public let name: String
        public let artist: String
        public let artistKey: String
        public let year: Int?
        public let mbid: String?
        public let releaseGroupMBID: String?
        public let sources: [String]
        public let attribution: String?

        enum CodingKeys: String, CodingKey {
            case owned, id, key, name, artist, year, mbid, sources, attribution
            case artistKey = "artist_key"
            case releaseGroupMBID = "release_group_mbid"
        }
    }
}
