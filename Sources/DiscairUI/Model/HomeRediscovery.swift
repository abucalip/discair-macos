import DiscairNavidrome
import Foundation

/// Pure selection, date-window, and formatting helpers for the Home library-rediscovery modules.
/// No SwiftUI, no network; views only render computed state.
enum HomeRediscovery {

    // MARK: Window constants

    static let addedWindowDays = 30...105
    static let fadedPlayCountMinimum = 5
    static let fadedWindowDays = 21...120
    static let dustyQuietMinimumDays = 180

    // MARK: Deterministic RNG

    /// Deterministic SplitMix64 generator so seeded selections and tests are reproducible.
    struct SeededGenerator: RandomNumberGenerator, Sendable {
        private var state: UInt64

        init(seed: Int) {
            let raw = UInt64(bitPattern: Int64(seed))
            self.state = raw == 0 ? 0x9E37_79B9_7F4A_7C15 : raw
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    static func generator(seed: Int) -> SeededGenerator {
        SeededGenerator(seed: seed)
    }

    // MARK: Scaffold value types

    struct PromptCard: Equatable, Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let covers: [NavidromeAlbum]
        let albums: [NavidromeAlbum]
    }

    struct UnvisitedArtist: Equatable, Identifiable {
        let id: String
        let name: String
        let albumCount: Int
        let representativeAlbum: NavidromeAlbum
        let status: String
    }

    struct BackCatalogSong: Equatable, Identifiable {
        let id: String
        let song: NavidromeSong
        let reason: String
    }

    struct FadedFavoriteSpot: Equatable, Identifiable {
        let id: String
        let album: NavidromeAlbum
        let subtitle: String
    }

    // MARK: Date-window helpers

    /// Parses Navidrome ISO-8601 timestamps using the shared `HomeScreen` formatter.
    static func parseDate(_ value: String?) -> Date? {
        HomeScreen.parseDate(value)
    }

    /// Whole calendar days elapsed from `date` to `now`, or `nil` if `date` is absent or in the future.
    static func daysElapsed(since date: Date?, relativeTo now: Date, calendar: Calendar = .current) -> Int? {
        guard let date, let days = calendar.dateComponents([.day], from: date, to: now).day, days >= 0 else {
            return nil
        }
        return days
    }

    /// True when an album was added 1–3 months ago (30 to 105 days before `now`).
    static func isAddedOneToThreeMonthsAgo(created: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let days = daysElapsed(since: created, relativeTo: now, calendar: calendar) else { return false }
        return addedWindowDays.contains(days)
    }

    /// True when an album has been quiet for 6+ months (180+ days since last play, or never played and added 180+ days ago).
    static func isSixMonthsQuiet(created: Date?, played: Date?, playCount: Int? = nil, now: Date, calendar: Calendar = .current) -> Bool {
        if let played {
            guard let days = daysElapsed(since: played, relativeTo: now, calendar: calendar) else { return false }
            return days >= dustyQuietMinimumDays
        }
        guard (playCount ?? 0) == 0,
              let days = daysElapsed(since: created, relativeTo: now, calendar: calendar) else {
            return false
        }
        return days >= dustyQuietMinimumDays
    }

    /// True when an album is a faded favorite (`playCount >= 5` and last played 21–120 days ago).
    static func isFadedFavorite(playCount: Int?, played: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard (playCount ?? 0) >= fadedPlayCountMinimum,
              let days = daysElapsed(since: played, relativeTo: now, calendar: calendar) else {
            return false
        }
        return fadedWindowDays.contains(days)
    }
}
