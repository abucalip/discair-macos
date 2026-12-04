import Foundation

/// One artist entry in an artist page's `influences` section (`influenced_by` or `influenced`).
public struct ArtistInfluenceItem: Decodable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let mbid: String?
    public let name: String
    public let owned: Bool
    public let source: String?
    public let sourceURL: String?

    enum CodingKeys: String, CodingKey {
        case id, mbid, name, owned, source
        case sourceURL = "source_url"
    }

    public init(id: Int, mbid: String? = nil, name: String, owned: Bool = false, source: String? = nil, sourceURL: String? = nil) {
        self.id = id
        self.mbid = mbid
        self.name = name
        self.owned = owned
        self.source = source
        self.sourceURL = sourceURL
    }
}

/// The `influences` section of an artist page (`GET /api/search/artist/{key}`).
public struct ArtistInfluencesSection: Decodable, Equatable, Sendable {
    public let available: Bool
    public let complete: Bool
    public let reason: String?
    public let influencedBy: [ArtistInfluenceItem]
    public let influenced: [ArtistInfluenceItem]

    enum CodingKeys: String, CodingKey {
        case available, complete, reason
        case influencedBy = "influenced_by"
        case influenced
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = (try? c.decodeIfPresent(Bool.self, forKey: .available)) ?? false
        complete = (try? c.decodeIfPresent(Bool.self, forKey: .complete)) ?? false
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
        influencedBy = (try? c.decodeIfPresent([ArtistInfluenceItem].self, forKey: .influencedBy)) ?? []
        influenced = (try? c.decodeIfPresent([ArtistInfluenceItem].self, forKey: .influenced)) ?? []
    }
}

/// One owned artist influenced by a Missing Root.
public struct MissingRootOwnedArtist: Decodable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let mbid: String?
    public let name: String
    public let sourceURL: String?

    enum CodingKeys: String, CodingKey {
        case id, mbid, name
        case sourceURL = "source_url"
    }
}

/// One card returned by `GET /api/insights/missing-roots`.
public struct MissingRootCard: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { key }
    public let kind: String
    public let key: String
    public let entityID: Int
    public let mbid: String?
    public let name: String
    public let count: Int
    public let summary: String
    public let influencedOwned: [MissingRootOwnedArtist]

    enum CodingKeys: String, CodingKey {
        case kind, key, mbid, name, count, summary
        case entityID = "entity_id"
        case influencedOwned = "influenced_owned"
    }
}

/// Response from `GET /api/insights/missing-roots`.
public struct MissingRootsResponse: Decodable, Equatable, Sendable {
    public let cards: [MissingRootCard]
    public let total: Int

    enum CodingKeys: String, CodingKey { case cards, total }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cards = (try? c.decodeIfPresent([MissingRootCard].self, forKey: .cards)) ?? []
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? cards.count
    }
}

public extension LibrarianClient {
    /// `GET /api/insights/missing-roots`: unowned artists who influenced multiple artists in the library.
    func missingRoots(minInfluenced: Int = 2, limit: Int = 20) async throws -> MissingRootsResponse {
        let minVal = min(max(minInfluenced, 1), 50)
        let limVal = min(max(limit, 1), 100)
        let (data, http) = try await authedSendPublic(
            "GET",
            "api/insights/missing-roots?min_influenced=\(minVal)&limit=\(limVal)",
            body: nil
        )
        return try decodePublic(MissingRootsResponse.self, data, http)
    }
}
