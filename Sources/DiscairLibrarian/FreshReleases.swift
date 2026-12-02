import Foundation

public enum FreshReleaseView: String, CaseIterable, Sendable {
    case personal, upcoming
}

public enum FreshReleaseType: String, CaseIterable, Decodable, Sendable {
    case album = "Album", ep = "EP", single = "Single"
}

public struct FreshReleases: Decodable, Sendable {
    public enum State: String, Decodable, Sendable {
        case ready, empty, unconfigured, unavailable
    }

    public let state: State
    public let items: [FreshRelease]
    public let totalCount: Int

    enum CodingKeys: String, CodingKey {
        case state, items
        case totalCount = "total_count"
    }
}

public struct FreshRelease: Decodable, Identifiable, Sendable {
    public let releaseGroupMBID: String
    public let artist: String
    public let album: String
    public let releaseDate: String
    public let primaryType: FreshReleaseType
    public let upcoming: Bool
    public let owned: Bool?
    public let albumID: String?
    public let label: String
    public let acquisitionAvailable: Bool

    public var id: String { releaseGroupMBID }

    enum CodingKeys: String, CodingKey {
        case artist, album, upcoming, owned, label
        case releaseGroupMBID = "release_group_mbid"
        case releaseDate = "release_date"
        case primaryType = "primary_type"
        case albumID = "album_id"
        case acquisitionAvailable = "acquisition_available"
    }
}

extension LibrarianClient {
    public func freshReleases(view: FreshReleaseView, releaseType: FreshReleaseType? = nil) async throws -> FreshReleases {
        var path = "api/discovery/fresh-releases?view=\(view.rawValue)&count=150"
        if let releaseType { path += "&release_type=\(releaseType.rawValue)" }
        let (data, http) = try await authedSendPublic("GET", path, body: nil)
        return try decodePublic(FreshReleases.self, data, http)
    }
}
