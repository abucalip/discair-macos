import Foundation

public struct CoverColorResults: Decodable, Sendable {
    public enum State: String, Decodable, Sendable {
        case ready, empty, unconfigured, unavailable
    }

    public let state: State
    public let items: [CoverColorAlbum]
}

public struct CoverColorAlbum: Decodable, Identifiable, Sendable {
    public let releaseMBID: String
    public let artist: String
    public let album: String
    public let coverURL: URL?
    public let owned: Bool?
    public let albumID: String?
    public let artistKey: String
    public let albumKey: String

    public var id: String { releaseMBID }

    enum CodingKeys: String, CodingKey {
        case artist, album, owned
        case releaseMBID = "release_mbid"
        case coverURL = "cover_url"
        case albumID = "album_id"
        case artistKey = "artist_key"
        case albumKey = "album_key"
    }
}

extension LibrarianClient {
    public func coverColor(_ hex: String) async throws -> CoverColorResults {
        let (data, http) = try await authedSendPublic("GET", "api/discovery/cover-color?color=" + Self.enc(hex), body: nil)
        return try decodePublic(CoverColorResults.self, data, http)
    }
}
