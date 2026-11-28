import Foundation

/// A single album returned by `GET /api/insights/faded-favorites` (MacHome Slice 7).
public struct FadedFavoriteItem: Decodable, Equatable, Sendable {
    public let albumID: String
    public let artist: String
    public let album: String
    public let year: Int?
    public let plays: Int
    public let peakMonth: String
    public let peakMonthPlays: Int
    public let lastPlayed: String
    public let daysQuiet: Int

    enum CodingKeys: String, CodingKey {
        case albumID = "album_id"
        case artist
        case album
        case year
        case plays
        case peakMonth = "peak_month"
        case peakMonthPlays = "peak_month_plays"
        case lastPlayed = "last_played"
        case daysQuiet = "days_quiet"
    }

    public init(
        albumID: String,
        artist: String = "",
        album: String = "",
        year: Int? = nil,
        plays: Int,
        peakMonth: String = "",
        peakMonthPlays: Int = 0,
        lastPlayed: String = "",
        daysQuiet: Int
    ) {
        self.albumID = albumID
        self.artist = artist
        self.album = album
        self.year = year
        self.plays = plays
        self.peakMonth = peakMonth
        self.peakMonthPlays = peakMonthPlays
        self.lastPlayed = lastPlayed
        self.daysQuiet = daysQuiet
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        albumID = try c.decode(String.self, forKey: .albumID)
        artist = (try? c.decode(String.self, forKey: .artist)) ?? ""
        album = (try? c.decode(String.self, forKey: .album)) ?? ""
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
        plays = (try? c.decode(Int.self, forKey: .plays)) ?? 0
        peakMonth = (try? c.decode(String.self, forKey: .peakMonth)) ?? ""
        peakMonthPlays = (try? c.decode(Int.self, forKey: .peakMonthPlays)) ?? 0
        lastPlayed = (try? c.decode(String.self, forKey: .lastPlayed)) ?? ""
        daysQuiet = max(0, (try? c.decode(Int.self, forKey: .daysQuiet)) ?? 0)
    }
}

/// Response from `GET /api/insights/faded-favorites`.
public struct FadedFavoritesResponse: Decodable, Equatable, Sendable {
    public let items: [FadedFavoriteItem]
    public let source: String
    public let windowDays: Int
    public let quietDays: Int

    enum CodingKeys: String, CodingKey {
        case items
        case source
        case windowDays = "window_days"
        case quietDays = "quiet_days"
    }

    public init(items: [FadedFavoriteItem], source: String = "listenbrainz", windowDays: Int = 120, quietDays: Int = 21) {
        self.items = items
        self.source = source
        self.windowDays = windowDays
        self.quietDays = quietDays
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? c.decode([FadedFavoriteItem].self, forKey: .items)) ?? []
        source = (try? c.decode(String.self, forKey: .source)) ?? "unknown"
        windowDays = (try? c.decode(Int.self, forKey: .windowDays)) ?? 120
        quietDays = (try? c.decode(Int.self, forKey: .quietDays)) ?? 21
    }
}
