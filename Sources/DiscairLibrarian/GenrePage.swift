public struct GenrePage: Decodable, Sendable {
    public let capabilities: Capabilities
    public let sections: Sections
    public let done: LibrarySearchDone

    public struct Capabilities: Decodable, Sendable {
        public let sections: [String: LibraryAvailability]
        public let sources: [String: LibraryAvailability]
        public let ownedIndex: LibraryOwnedIndex
        public let maqamInfo: MaqamInfo?

        enum CodingKeys: String, CodingKey {
            case sections, sources
            case ownedIndex = "owned_index"
            case maqamInfo = "maqam_info"
        }
    }

    public struct MaqamInfo: Decodable, Sendable, Equatable {
        public let id: String
        public let name: String
        public let nameAr: String?
        public let source: String
        public let url: String?
        public let tuningSystem: TuningSystem?
        public let startingNote: String?
        public let ascendingAjnas: [Jins]
        public let descendingAjnas: [Jins]
        public let citations: [Citation]
        public let modulationNeighbors: [ModulationNeighbor]

        public struct TuningSystem: Decodable, Sendable, Equatable {
            public let id: String
            public let name: String
            public let nameAr: String?

            enum CodingKeys: String, CodingKey {
                case id, name
                case nameAr = "name_ar"
            }
        }

        public struct Jins: Decodable, Sendable, Equatable, Identifiable {
            public let id: String
            public let name: String
            public let nameAr: String?
            public let degree: String?

            enum CodingKeys: String, CodingKey {
                case id, name, degree
                case nameAr = "name_ar"
            }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decode(String.self, forKey: .id)
                name = try c.decode(String.self, forKey: .name)
                nameAr = try c.decodeIfPresent(String.self, forKey: .nameAr)
                if let s = try? c.decodeIfPresent(String.self, forKey: .degree) {
                    degree = s
                } else if let n = try? c.decodeIfPresent(Int.self, forKey: .degree) {
                    degree = String(n)
                } else {
                    degree = nil
                }
            }
        }

        public struct Citation: Decodable, Sendable, Equatable {
            public let sourceID: String?
            public let page: String?
            public let url: String?

            enum CodingKeys: String, CodingKey {
                case page, url
                case sourceID = "source_id"
            }
        }

        public struct ModulationNeighbor: Decodable, Sendable, Equatable, Identifiable {
            public let id: String
            public let name: String
            public let nameAr: String?

            enum CodingKeys: String, CodingKey {
                case id, name
                case nameAr = "name_ar"
            }

            /// Bare maqam label suitable for navigating to `/api/genres/<tag>`.
            public var genreTag: String {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                for prefix in ["maqām ", "maqam ", "Maqām ", "Maqam "] where trimmed.hasPrefix(prefix) {
                    return String(trimmed.dropFirst(prefix.count))
                }
                return trimmed
            }
        }

        enum CodingKeys: String, CodingKey {
            case id, name, source, url, citations
            case nameAr = "name_ar"
            case tuningSystem = "tuning_system"
            case startingNote = "starting_note"
            case ascendingAjnas = "ascending_ajnas"
            case descendingAjnas = "descending_ajnas"
            case modulationNeighbors = "modulation_neighbors"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            nameAr = try c.decodeIfPresent(String.self, forKey: .nameAr)
            source = try c.decodeIfPresent(String.self, forKey: .source) ?? "diarmaqar"
            url = try c.decodeIfPresent(String.self, forKey: .url)
            tuningSystem = try c.decodeIfPresent(TuningSystem.self, forKey: .tuningSystem)
            startingNote = try c.decodeIfPresent(String.self, forKey: .startingNote)
            ascendingAjnas = try c.decodeIfPresent([Jins].self, forKey: .ascendingAjnas) ?? []
            descendingAjnas = try c.decodeIfPresent([Jins].self, forKey: .descendingAjnas) ?? []
            citations = try c.decodeIfPresent([Citation].self, forKey: .citations) ?? []
            modulationNeighbors = try c.decodeIfPresent([ModulationNeighbor].self, forKey: .modulationNeighbors) ?? []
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
