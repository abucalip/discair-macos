import DiscairCore
import Foundation

/// Stored radio previews use the same occurrence and acquisition fields as the Inbox.
public struct RadioMix: Decodable, Sendable {
    public let state: String
    public let previewID: String?
    public let kind: String?
    public let title: String?
    public let totalCount: Int?
    public let ownedCount: Int?
    public let tracks: [PlaylistInboxTrack]

    public init(state: String, previewID: String? = nil, kind: String? = nil, title: String? = nil,
                totalCount: Int? = nil, ownedCount: Int? = nil, tracks: [PlaylistInboxTrack]) {
        self.state = state; self.previewID = previewID; self.kind = kind; self.title = title
        self.totalCount = totalCount; self.ownedCount = ownedCount; self.tracks = tracks
    }

    enum CodingKeys: String, CodingKey {
        case state, kind, title, tracks
        case previewID = "preview_id", totalCount = "total_count", ownedCount = "owned_count"
    }
}

public struct RadioMixRequest: Encodable, Equatable, Sendable {
    public enum Kind: String, Encodable, Sendable { case artist, discovery }
    public let kind: Kind
    public let artistMBID: String?
    public let tag: String?
    public let familiarity: String
    public let mode: String

    public init(kind: Kind, artistMBID: String? = nil, tag: String? = nil,
                familiarity: String = "familiar", mode: String = "easy") {
        self.kind = kind; self.artistMBID = artistMBID; self.tag = tag
        self.familiarity = familiarity; self.mode = mode
    }

    enum CodingKeys: String, CodingKey {
        case kind, tag, familiarity, mode
        case artistMBID = "artist_mbid"
    }
}

extension LibrarianClient {
    public func previewRadioMix(_ request: RadioMixRequest) async throws -> RadioMix {
        let (data, http) = try await authedSendPublic("POST", "api/radio-mixes/preview", body: JSONEncoder().encode(request))
        if http.statusCode == 404 {
            return try await legacyRadioMix(request)
        }
        return try decodePublic(RadioMix.self, data, http)
    }

    public func radioMix(id: String) async throws -> RadioMix {
        let (data, http) = try await authedSendPublic("GET", "api/radio-mixes/\(id)", body: nil)
        return try decodePublic(RadioMix.self, data, http)
    }

    public func downloadRadioMixTrack(id: String, position: Int) async throws -> PlaylistInboxDownload {
        let (data, http) = try await authedSendPublic("POST", "api/radio-mixes/\(id)/tracks/\(position)/download", body: nil)
        return try decodePublic(PlaylistInboxDownload.self, data, http)
    }

    /// Fallback for servers with LB-17/LB-18 read-only routes but without LB-19 `POST /api/radio-mixes/preview`.
    private func legacyRadioMix(_ request: RadioMixRequest) async throws -> RadioMix {
        switch request.kind {
        case .artist:
            guard let mbid = request.artistMBID else {
                throw DiscairError.server(status: 422, message: "Artist Radio requires an artist MusicBrainz ID.")
            }
            let path = "api/artist-radio?artist_mbid=\(Self.enc(mbid))&familiarity=\(Self.enc(request.familiarity))&count=40"
            let (data, http) = try await authedSendPublic("GET", path, body: nil)
            let legacy = try decodePublic(LegacyArtistRadio.self, data, http)
            let tracks = legacy.tracks.enumerated().map { index, row in
                PlaylistInboxTrack(
                    position: index,
                    title: row.title,
                    artist: row.artist,
                    album: row.album,
                    durationMs: row.duration.map { Int(($0 * 1000).rounded()) },
                    recordingMBID: row.recordingMBID,
                    matchState: "owned",
                    songID: row.songID
                )
            }
            return RadioMix(
                state: legacy.state,
                previewID: nil,
                kind: "artist",
                title: "Discair · Artist Radio · " + request.familiarity.replacingOccurrences(of: "_", with: " ").capitalized,
                totalCount: tracks.count,
                ownedCount: legacy.state == "ready" ? tracks.count : nil,
                tracks: tracks
            )
        case .discovery:
            var query: [String] = []
            if let mbid = request.artistMBID {
                query.append("artist_mbid=\(Self.enc(mbid))")
            } else if let tag = request.tag {
                query.append("tag=\(Self.enc(tag))")
            }
            query.append("mode=\(Self.enc(request.mode))")
            let path = "api/discovery/lb-radio?\(query.joined(separator: "&"))"
            let (data, http) = try await authedSendPublic("GET", path, body: nil)
            let legacy = try decodePublic(LegacyDiscoveryMix.self, data, http)
            return RadioMix(
                state: legacy.state,
                previewID: nil,
                kind: "discovery",
                title: nil,
                totalCount: legacy.totalCount,
                ownedCount: legacy.ownedCount,
                tracks: legacy.tracks
            )
        }
    }
}

private struct LegacyArtistRadio: Decodable {
    struct Track: Decodable {
        let songID: String?
        let title: String?
        let artist: String?
        let album: String?
        let duration: Double?
        let recordingMBID: String?

        enum CodingKeys: String, CodingKey {
            case title, artist, album, duration
            case songID = "song_id", recordingMBID = "recording_mbid"
        }
    }

    let state: String
    let tracks: [Track]
}

private struct LegacyDiscoveryMix: Decodable {
    let state: String
    let totalCount: Int?
    let ownedCount: Int?
    let tracks: [PlaylistInboxTrack]

    enum CodingKeys: String, CodingKey {
        case state, tracks
        case totalCount = "total_count", ownedCount = "owned_count"
    }
}
