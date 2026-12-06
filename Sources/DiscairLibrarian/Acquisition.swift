import Foundation

/// What the Librarian answered to Get (album or song). A refusal such as `settings_required` arrives as HTTP 200 with
/// `ok: false`, so callers must read `ok` and `status`, never the HTTP code alone (Android contract, Phase 0).
public struct AcquireResult: Decodable, Equatable, Sendable {
    public let ok: Bool
    public let status: String?
    public let message: String?
    public let artist: String?
    public let album: String?

    enum CodingKeys: String, CodingKey { case ok, status, message, artist, album }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        status = try c.decodeIfPresent(String.self, forKey: .status)
        message = try c.decodeIfPresent(String.self, forKey: .message)
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
        album = try c.decodeIfPresent(String.self, forKey: .album)
    }

    public init(ok: Bool, status: String?, message: String?, artist: String? = nil, album: String? = nil) {
        self.ok = ok; self.status = status; self.message = message; self.artist = artist; self.album = album
    }
}

/// Per-track live telemetry inside an active album download.
public struct TrackProgress: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let trackNumber: String
    public let title: String
    public let filename: String
    public let sizeBytes: Int
    public let transferredBytes: Int
    public let percent: Double
    public let speedBytesPerSecond: Double
    public let state: String
    public let rawState: String
    public let peer: String
    public let altPeer: Bool
    public let slowSeconds: Int
    public let autoSwitchInSeconds: Int?
    public let note: String

    enum CodingKeys: String, CodingKey {
        case id, title, filename, percent, state, peer, note
        case trackNumber = "track_number"
        case sizeBytes = "size_bytes"
        case transferredBytes = "transferred_bytes"
        case speedBytesPerSecond = "speed_bytes_per_second"
        case rawState = "raw_state"
        case altPeer = "alt_peer"
        case slowSeconds = "slow_seconds"
        case autoSwitchInSeconds = "auto_switch_in_seconds"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        trackNumber = try c.decodeIfPresent(String.self, forKey: .trackNumber) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? id
        filename = try c.decodeIfPresent(String.self, forKey: .filename) ?? ""
        sizeBytes = try c.decodeIfPresent(Int.self, forKey: .sizeBytes) ?? 0
        transferredBytes = try c.decodeIfPresent(Int.self, forKey: .transferredBytes) ?? 0
        percent = try c.decodeIfPresent(Double.self, forKey: .percent) ?? 0
        speedBytesPerSecond = try c.decodeIfPresent(Double.self, forKey: .speedBytesPerSecond) ?? 0
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "queued"
        rawState = try c.decodeIfPresent(String.self, forKey: .rawState) ?? ""
        peer = try c.decodeIfPresent(String.self, forKey: .peer) ?? ""
        altPeer = try c.decodeIfPresent(Bool.self, forKey: .altPeer) ?? false
        slowSeconds = try c.decodeIfPresent(Int.self, forKey: .slowSeconds) ?? 0
        autoSwitchInSeconds = try c.decodeIfPresent(Int.self, forKey: .autoSwitchInSeconds)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

/// Alternate peer candidate for swapping a single track.
public struct TrackCandidate: Decodable, Equatable, Sendable, Identifiable {
    public let username: String
    public let filename: String
    public let size: Int
    public let hasFreeUploadSlot: Bool
    public let queueLength: Int
    public let uploadSpeed: Int
    public let qualitySummary: [String]

    public var id: String { "\(username)|\(filename)" }

    enum CodingKeys: String, CodingKey {
        case username, filename, size
        case hasFreeUploadSlot = "has_free_upload_slot"
        case queueLength = "queue_length"
        case uploadSpeed = "upload_speed"
        case qualitySummary = "quality_summary"
    }
}

struct TrackCandidatesPayload: Decodable {
    let ok: Bool
    let candidates: [TrackCandidate]?
}

/// Live download progress of one job (only present while downloading).
public struct LiveProgress: Decodable, Equatable, Sendable {
    public let available: Bool
    public let totalTracks: Int?
    public let completedTracks: Int?
    public let percent: Double?
    public let speedBytesPerSecond: Double?
    public let mainPeer: String?
    public let fallbackCount: Int?
    public let autoSwitchEnabled: Bool?
    public let tracks: [TrackProgress]?

    enum CodingKeys: String, CodingKey {
        case available, percent, tracks
        case totalTracks = "total_tracks"
        case completedTracks = "completed_tracks"
        case speedBytesPerSecond = "speed_bytes_per_second"
        case mainPeer = "main_peer"
        case fallbackCount = "fallback_count"
        case autoSwitchEnabled = "auto_switch_enabled"
    }
}

/// One acquisition job from `GET /api/acquisitions`. Unknown fields are ignored.
public struct Acquisition: Decodable, Equatable, Sendable, Identifiable {
    public struct Details: Decodable, Equatable, Sendable {
        public let kind: String?
        public let albumName: String?
        public let trackTitle: String?
        public let message: String?
        public let liveProgress: LiveProgress?
        /// The MusicBrainz release group the Get was made for, when the request carried one (docs/archive/completed/artwork.md, idea 13).
        public let releaseGroupMBID: String?

        enum CodingKeys: String, CodingKey {
            case kind, message, metadata
            case albumName = "album_name"
            case trackTitle = "track_title"
            case liveProgress = "live_progress"
        }

        /// The stored request metadata. Only the release group is read; other keys (the year is a number) are not decoded, so an
        /// unexpected value can never fail the whole job list.
        private struct StoredMetadata: Decodable {
            let releaseGroupMBID: String?
            enum CodingKeys: String, CodingKey { case releaseGroupMBID = "release_group_mbid" }
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decodeIfPresent(String.self, forKey: .kind)
            message = try c.decodeIfPresent(String.self, forKey: .message)
            albumName = try c.decodeIfPresent(String.self, forKey: .albumName)
            trackTitle = try c.decodeIfPresent(String.self, forKey: .trackTitle)
            liveProgress = try c.decodeIfPresent(LiveProgress.self, forKey: .liveProgress)
            let stored = try? c.decodeIfPresent(StoredMetadata.self, forKey: .metadata)
            releaseGroupMBID = artworkGroupID(stored?.releaseGroupMBID)
        }
    }

    public let artist: String
    public let album: String
    public let status: String
    public let details: Details?
    public let createdAt: Double?
    public let updatedAt: Double?

    public var id: String { "\(artist.lowercased())|\(album.lowercased())" }
    /// A song job reads as "Title (song on Album)" in `album`; this gives the plain title to show.
    public var title: String { details?.trackTitle ?? album }
    public var isSong: Bool { details?.kind == "track" }

    enum CodingKeys: String, CodingKey {
        case artist, album, status, details
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    /// Where a job stands, grouped for the ticker and the Downloads badge.
    public enum Phase: Equatable, Sendable { case working, queued, imported, failed, other }

    public var phase: Phase {
        switch status {
        case "downloading", "download_complete_waiting_for_folder", "importing", "searching", "monitoring": .working
        case "requested", "queued", "queued_unconfirmed", "retry_requested", "recovery_started": .queued
        case "imported": .imported
        case "no_matches", "queue_failed", "settings_required", "slskd_error", "monitor_error", "monitor_recovery_failed",
             "source_switch_failed", "recovery_unavailable": .failed
        default: .other
        }
    }
}

/// The four feedback actions of `POST /api/discovery/feedback`.
public enum FeedbackAction: String, Sendable {
    case save
    case dismiss
    case dismissArtist = "dismiss_artist"
    case removeForMe = "remove_for_me"
}

struct AcquisitionsPayload: Decodable { let acquisitions: [Acquisition] }
