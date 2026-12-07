import Foundation

/// Knowledge work page returned by `GET /api/knowledge/work?mbid=<mbid>`.
public struct WorkPage: Decodable, Sendable, Equatable {
    public let work: Entity
    public let poem: Poem?
    public let maqamInfo: GenrePage.MaqamInfo?
    public let aliases: [Alias]
    public let summary: Summary
    public let writtenBy: [Contributor]
    public let versions: [Version]

    public struct Entity: Decodable, Sendable, Equatable {
        public let id: Int?
        public let mbid: String
        public let canonicalName: String
        public let type: String?

        enum CodingKeys: String, CodingKey {
            case id, mbid, type
            case canonicalName = "canonical_name"
        }

        public init(id: Int? = nil, mbid: String, canonicalName: String, type: String? = "work") {
            self.id = id
            self.mbid = mbid
            self.canonicalName = canonicalName
            self.type = type
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(Int.self, forKey: .id)
            mbid = try c.decodeIfPresent(String.self, forKey: .mbid) ?? ""
            canonicalName = try c.decodeIfPresent(String.self, forKey: .canonicalName) ?? ""
            type = try c.decodeIfPresent(String.self, forKey: .type)
        }
    }

    public struct Poem: Decodable, Sendable, Equatable {
        public let source: String
        public let title: String
        public let url: URL?
        public let author: String?
        public let categories: [String]
        public let excerpt: String
        public let rights: String?
        public let rightsURL: URL?

        enum CodingKeys: String, CodingKey {
            case source, title, url, author, categories, excerpt, rights
            case rightsURL = "rights_url"
        }

        public init(
            source: String = "ar_wikisource",
            title: String,
            url: URL? = nil,
            author: String? = nil,
            categories: [String] = [],
            excerpt: String,
            rights: String? = nil,
            rightsURL: URL? = nil
        ) {
            self.source = source
            self.title = title
            self.url = url
            self.author = author
            self.categories = categories
            self.excerpt = excerpt
            self.rights = rights
            self.rightsURL = rightsURL
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            source = try c.decodeIfPresent(String.self, forKey: .source) ?? "ar_wikisource"
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
            url = (try? c.decodeIfPresent(String.self, forKey: .url)).flatMap(URL.init(string:))
            author = try c.decodeIfPresent(String.self, forKey: .author)
            categories = try c.decodeIfPresent([String].self, forKey: .categories) ?? []
            excerpt = try c.decodeIfPresent(String.self, forKey: .excerpt) ?? ""
            rights = try c.decodeIfPresent(String.self, forKey: .rights)
            rightsURL = (try? c.decodeIfPresent(String.self, forKey: .rightsURL)).flatMap(URL.init(string:))
        }
    }

    public struct Alias: Decodable, Sendable, Equatable {
        public let alias: String
        public let kind: String?

        public init(alias: String, kind: String? = nil) {
            self.alias = alias
            self.kind = kind
        }
    }

    public struct Summary: Decodable, Sendable, Equatable {
        public let recordings: Int
        public let inLibrary: Int
        public let covers: Int

        enum CodingKeys: String, CodingKey {
            case recordings, covers
            case inLibrary = "in_library"
        }

        public init(recordings: Int = 0, inLibrary: Int = 0, covers: Int = 0) {
            self.recordings = recordings
            self.inLibrary = inLibrary
            self.covers = covers
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            recordings = try c.decodeIfPresent(Int.self, forKey: .recordings) ?? 0
            inLibrary = try c.decodeIfPresent(Int.self, forKey: .inLibrary) ?? 0
            covers = try c.decodeIfPresent(Int.self, forKey: .covers) ?? 0
        }
    }

    public struct Relation: Decodable, Sendable, Equatable {
        public let role: String?
        public let type: String?

        public init(role: String? = nil, type: String? = nil) {
            self.role = role
            self.type = type
        }
    }

    public struct Contributor: Decodable, Sendable, Equatable, Identifiable {
        public var id: String { entity.mbid.isEmpty ? entity.canonicalName : entity.mbid }
        public let entity: Entity
        public let relations: [Relation]

        public init(entity: Entity, relations: [Relation] = []) {
            self.entity = entity
            self.relations = relations
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entity = try c.decode(Entity.self, forKey: .entity)
            relations = try c.decodeIfPresent([Relation].self, forKey: .relations) ?? []
        }

        enum CodingKeys: String, CodingKey {
            case entity, relations
        }
    }

    public struct Version: Decodable, Sendable, Equatable, Identifiable {
        public var id: String { recording.mbid.isEmpty ? recording.canonicalName : recording.mbid }
        public let recording: Entity
        public let owned: Bool
        public let attributes: [String]

        enum CodingKeys: String, CodingKey {
            case recording, owned, attributes
        }

        public init(recording: Entity, owned: Bool = false, attributes: [String] = []) {
            self.recording = recording
            self.owned = owned
            self.attributes = attributes
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            recording = try c.decode(Entity.self, forKey: .recording)
            owned = try c.decodeIfPresent(Bool.self, forKey: .owned) ?? false
            attributes = try c.decodeIfPresent([String].self, forKey: .attributes) ?? []
        }
    }

    enum CodingKeys: String, CodingKey {
        case work, poem, aliases, summary, versions
        case maqamInfo = "maqam_info"
        case writtenBy = "written_by"
    }

    public init(
        work: Entity,
        poem: Poem? = nil,
        maqamInfo: GenrePage.MaqamInfo? = nil,
        aliases: [Alias] = [],
        summary: Summary = Summary(),
        writtenBy: [Contributor] = [],
        versions: [Version] = []
    ) {
        self.work = work
        self.poem = poem
        self.maqamInfo = maqamInfo
        self.aliases = aliases
        self.summary = summary
        self.writtenBy = writtenBy
        self.versions = versions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        work = try c.decode(Entity.self, forKey: .work)
        poem = try c.decodeIfPresent(Poem.self, forKey: .poem)
        maqamInfo = try c.decodeIfPresent(GenrePage.MaqamInfo.self, forKey: .maqamInfo)
        aliases = try c.decodeIfPresent([Alias].self, forKey: .aliases) ?? []
        summary = try c.decodeIfPresent(Summary.self, forKey: .summary) ?? Summary()
        writtenBy = try c.decodeIfPresent([Contributor].self, forKey: .writtenBy) ?? []
        versions = try c.decodeIfPresent([Version].self, forKey: .versions) ?? []
    }
}
