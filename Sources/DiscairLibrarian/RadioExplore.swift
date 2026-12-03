import Foundation

public struct RadioExploreStation: Decodable, Equatable, Sendable {
    public let stationUUID: String
    public let name: String
    public let country: String?
    public let countryCode: String?
    public let state: String?
    public let language: String?
    public let tags: [String]
    public let codec: String?
    public let bitrate: Int
    public let hls: Bool
    public let relayReady: Bool
    public let votes: Int
    public let clickCount: Int
    public let clickTrend: Int
    public let homepageURL: String?
    public let logoURL: String
    public let previewURL: String
    public let alreadyAdded: Bool
    public let ownedStationID: String?

    enum CodingKeys: String, CodingKey {
        case name, country, state, language, tags, codec, bitrate, hls, votes
        case stationUUID = "stationuuid"
        case countryCode = "country_code"
        case relayReady = "relay_ready"
        case clickCount = "click_count"
        case clickTrend = "click_trend"
        case homepageURL = "homepage_url"
        case logoURL = "logo_url"
        case previewURL = "preview_url"
        case alreadyAdded = "already_added"
        case ownedStationID = "owned_station_id"
    }
}

public struct RadioExploreFacet: Decodable, Equatable, Sendable {
    public let name: String
    public let stationCount: Int
    public let countryCode: String?
    public let languageCode: String?

    enum CodingKeys: String, CodingKey {
        case name
        case stationCount = "stationcount"
        case countryCode = "iso_3166_1"
        case languageCode = "iso_639"
    }
}

public struct RadioExploreStats: Decodable, Equatable, Sendable {
    public let stations: Int
}

public struct RadioExploreHub: Decodable, Equatable, Sendable {
    public let stats: RadioExploreStats
    public let genres: [RadioExploreFacet]
    public let countries: [RadioExploreFacet]
    public let trending: [RadioExploreStation]
    public let highBitrate: [RadioExploreStation]

    enum CodingKeys: String, CodingKey {
        case stats, genres, countries, trending
        case highBitrate = "high_bitrate"
    }
}

public struct RadioExploreFacets: Decodable, Equatable, Sendable {
    public let genres: [RadioExploreFacet]
    public let countries: [RadioExploreFacet]
    public let languages: [RadioExploreFacet]
}

public struct RadioExploreResults: Decodable, Equatable, Sendable {
    public let items: [RadioExploreStation]
    public let totalReturned: Int
    public let hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case items
        case totalReturned = "total_returned"
        case hasMore = "has_more"
    }
}

public struct RadioExplorePreview: Decodable, Equatable, Sendable {
    public let stationUUID: String
    public let previewURL: String

    enum CodingKeys: String, CodingKey {
        case stationUUID = "stationuuid"
        case previewURL = "preview_url"
    }
}

public struct RadioExploreAddedStation: Decodable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let proxied: Bool
    public let homepageURL: String?
    public let logoURL: String
    public let favourite: Bool
    public let tags: [String]
    public let lastPlayedAt: Double?

    enum CodingKeys: String, CodingKey {
        case id, name, proxied, favourite, tags
        case homepageURL = "homepage_url"
        case logoURL = "logo_url"
        case lastPlayedAt = "last_played_at"
    }
}

public struct RadioExploreAddResult: Decodable, Equatable, Sendable {
    public let station: RadioExploreAddedStation
    public let relayEnabled: Bool
    public let relayNote: String?

    enum CodingKeys: String, CodingKey {
        case station
        case relayEnabled = "relay_enabled"
        case relayNote = "relay_note"
    }
}

public enum RadioExploreSort: String, Sendable {
    case trend, votes, clicks, bitrate, name, random
}

extension LibrarianClient {
    private func explore<Response: Decodable>(_ route: String, body: Data? = nil) async throws -> Response {
        let (data, http) = try await authedSendPublic(body == nil ? "GET" : "POST", "api/radio/explore/" + route, body: body)
        return try decodePublic(Response.self, data, http)
    }

    public func radioExploreHub() async throws -> RadioExploreHub {
        try await explore("hub")
    }

    public func radioExploreFacets() async throws -> RadioExploreFacets {
        try await explore("facets")
    }

    public func radioExploreSearch(q: String? = nil, tag: String? = nil, countryCode: String? = nil,
                                   language: String? = nil, bitrateMin: Int = 0, relayReady: Bool = true,
                                   sort: RadioExploreSort = .trend, limit: Int = 30, offset: Int = 0) async throws -> RadioExploreResults {
        let filters = [("q", q), ("tag", tag), ("country_code", countryCode), ("language", language)]
        var query = filters.compactMap { key, value in value.map { key + "=" + Self.enc($0) } }
        query += ["bitrate_min=\(bitrateMin)", "relay_ready=\(relayReady)", "sort=\(sort.rawValue)",
                  "limit=\(limit)", "offset=\(offset)"]
        return try await explore("search?" + query.joined(separator: "&"))
    }

    public func radioExploreLogo(stationUUID: String) async throws -> ArtworkImageData {
        try await radioCover(path: "/api/radio/explore/logo/" + Self.enc(stationUUID))
    }

    public func radioExplorePreview(stationUUID: String) async throws -> RadioExplorePreview {
        try await explore("preview", body: JSONSerialization.data(withJSONObject: ["stationuuid": stationUUID]))
    }

    public func radioExploreAdd(stationUUID: String, enableRelay: Bool = true, autoTag: Bool = true,
                                tags: [String] = []) async throws -> RadioExploreAddResult {
        let body = try JSONSerialization.data(withJSONObject: [
            "stationuuid": stationUUID, "enable_relay": enableRelay, "auto_tag": autoTag, "tags": tags
        ])
        return try await explore("add", body: body)
    }
}
