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
    public let missingCount: Int?
    public let pinned: Bool?
    public let pinnedAt: Double?
    public let autoExport: Bool?
    public let saved: Bool?
    public let playlistID: String?
    public let status: String?
    public let tracks: [PlaylistInboxTrack]

    public init(state: String, previewID: String? = nil, kind: String? = nil, title: String? = nil,
                totalCount: Int? = nil, ownedCount: Int? = nil, missingCount: Int? = nil,
                pinned: Bool? = nil, pinnedAt: Double? = nil, autoExport: Bool? = nil,
                saved: Bool? = nil, playlistID: String? = nil, status: String? = nil,
                tracks: [PlaylistInboxTrack]) {
        self.state = state; self.previewID = previewID; self.kind = kind; self.title = title
        self.totalCount = totalCount; self.ownedCount = ownedCount; self.missingCount = missingCount
        self.pinned = pinned; self.pinnedAt = pinnedAt; self.autoExport = autoExport
        self.saved = saved; self.playlistID = playlistID; self.status = status; self.tracks = tracks
    }

    enum CodingKeys: String, CodingKey {
        case state, kind, title, tracks, pinned, saved, status
        case previewID = "preview_id", totalCount = "total_count", ownedCount = "owned_count"
        case missingCount = "missing_count", pinnedAt = "pinned_at"
        case autoExport = "auto_export", playlistID = "playlist_id"
    }
}

public struct SavedRadioMix: Decodable, Identifiable, Equatable, Sendable {
    public var id: String { previewID }
    public let previewID: String
    public let kind: String
    public let title: String
    public let createdAt: Double?
    public let pinnedAt: Double?
    public let pinned: Bool
    public let autoExport: Bool
    public let saved: Bool
    public let playlistID: String?
    public let status: String
    public let totalCount: Int
    public let ownedCount: Int?
    public let missingCount: Int?

    public init(previewID: String, kind: String, title: String, createdAt: Double? = nil,
                pinnedAt: Double? = nil, pinned: Bool = true, autoExport: Bool = true,
                saved: Bool = false, playlistID: String? = nil, status: String = "collecting",
                totalCount: Int = 0, ownedCount: Int? = nil, missingCount: Int? = nil) {
        self.previewID = previewID; self.kind = kind; self.title = title
        self.createdAt = createdAt; self.pinnedAt = pinnedAt; self.pinned = pinned
        self.autoExport = autoExport; self.saved = saved; self.playlistID = playlistID
        self.status = status; self.totalCount = totalCount; self.ownedCount = ownedCount
        self.missingCount = missingCount
    }

    enum CodingKeys: String, CodingKey {
        case kind, title, pinned, saved, status
        case previewID = "preview_id", createdAt = "created_at", pinnedAt = "pinned_at"
        case autoExport = "auto_export", playlistID = "playlist_id"
        case totalCount = "total_count", ownedCount = "owned_count", missingCount = "missing_count"
    }
}

public struct SavedRadioMixList: Decodable, Sendable {
    public let items: [SavedRadioMix]
    public let indexState: String?

    enum CodingKeys: String, CodingKey {
        case items
        case indexState = "index_state"
    }
}

public struct PinRadioMixRequest: Encodable, Equatable, Sendable {
    public let title: String?
    public let autoExport: Bool

    public init(title: String? = nil, autoExport: Bool = true) {
        self.title = title; self.autoExport = autoExport
    }

    enum CodingKeys: String, CodingKey {
        case title
        case autoExport = "auto_export"
    }
}

public struct ExportRadioMixResult: Decodable, Equatable, Sendable {
    public let state: String
    public let playlistID: String
    public let savedCount: Int

    enum CodingKeys: String, CodingKey {
        case state
        case playlistID = "playlist_id", savedCount = "saved_count"
    }
}

public struct DeleteRadioMixResult: Decodable, Equatable, Sendable {
    public let deleted: Bool
    public let previewID: String

    enum CodingKeys: String, CodingKey {
        case deleted
        case previewID = "preview_id"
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
    public func listSavedRadioMixes() async throws -> SavedRadioMixList {
        let (data, http) = try await authedSendPublic("GET", "api/radio-mixes", body: nil)
        return try decodePublic(SavedRadioMixList.self, data, http)
    }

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

    public func pinRadioMix(id: String, title: String? = nil, autoExport: Bool = true) async throws -> SavedRadioMix {
        let body = try JSONEncoder().encode(PinRadioMixRequest(title: title, autoExport: autoExport))
        let (data, http) = try await authedSendPublic("POST", "api/radio-mixes/\(id)/pin", body: body)
        return try decodePublic(SavedRadioMix.self, data, http)
    }

    public func unpinRadioMix(id: String) async throws -> DeleteRadioMixResult {
        let (data, http) = try await authedSendPublic("DELETE", "api/radio-mixes/\(id)", body: nil)
        return try decodePublic(DeleteRadioMixResult.self, data, http)
    }

    public func exportRadioMix(id: String) async throws -> ExportRadioMixResult {
        let (data, http) = try await authedSendPublic("POST", "api/radio-mixes/\(id)/save", body: nil)
        return try decodePublic(ExportRadioMixResult.self, data, http)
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
