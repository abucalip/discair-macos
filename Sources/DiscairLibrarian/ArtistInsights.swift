import Foundation

public struct ArtistInsightsResponse: Decodable, Equatable, Sendable {
    public let recent: [RecentArtistListen]
    public let rediscover: [RediscoverArtist]
    public let dataVersion: String?

    enum CodingKeys: String, CodingKey {
        case recent, rediscover
        case dataVersion = "data_version"
    }
}

public struct RecentArtistListen: Decodable, Equatable, Sendable {
    public let artist: String
    public let artistID: String
    public let lastListenedAt: String
    public let listens7d: Int

    enum CodingKeys: String, CodingKey {
        case artist
        case artistID = "artist_id"
        case lastListenedAt = "last_listened_at"
        case listens7d = "listens_7d"
    }
}

public struct RediscoverArtist: Decodable, Equatable, Sendable {
    public let artist: String
    public let artistID: String
    public let lastListenedAt: String
    public let allTimeCount: Int

    enum CodingKeys: String, CodingKey {
        case artist
        case artistID = "artist_id"
        case lastListenedAt = "last_listened_at"
        case allTimeCount = "all_time_count"
    }
}

extension LibrarianClient {
    public func recentArtistInsights() async throws -> ArtistInsightsResponse {
        let (data, http) = try await authedSendPublic("GET", "api/insights/artists/recent", body: nil)
        return try decodePublic(ArtistInsightsResponse.self, data, http)
    }
}
