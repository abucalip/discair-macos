import DiscairLibrarian
import Foundation

enum ArtistListRules {
    enum Period: String, CaseIterable {
        case recent, mid
        case allTime = "all_time"

        var title: String {
            switch self {
            case .recent: "Recent"
            case .mid: "Mid"
            case .allTime: "All time"
            }
        }
    }

    struct RankedArtist {
        let artist: LibraryArtist
        let plays: Int?
        let share: Double?
    }

    struct Ranking {
        let artists: [RankedArtist]
        let playedArtistIDs: Set<String>
        let lowSample: Bool

        var usesTaste: Bool { artists.first?.plays != nil }
        var title: String { usesTaste ? "On repeat" : "Most albums in your library" }
        var caption: String? { lowSample ? "Few listens in this period" : nil }
    }

    static func hasTaste(_ profiles: TasteProfiles?) -> Bool {
        profiles?.windows.values.contains { !$0.artistEntries.isEmpty } == true
    }

    static func ranking(_ artists: [LibraryArtist], window: TasteWindow?) -> Ranking {
        let byName = Dictionary(grouping: artists) { normalizedName($0.name) }
        var seen = Set<String>()
        let matches = (window?.artistEntries ?? [])
            .sorted { $0.count > $1.count }
            .compactMap { entry -> RankedArtist? in
                let key = normalizedName(entry.value)
                guard !key.isEmpty, let owned = byName[key], owned.count == 1,
                      let artist = owned.first, seen.insert(artist.id).inserted else { return nil }
                return RankedArtist(artist: artist, plays: entry.count, share: entry.share)
            }

        if !matches.isEmpty {
            return Ranking(
                artists: Array(matches.prefix(7)),
                playedArtistIDs: seen,
                lowSample: window?.lowSample == true || window?.isLowSample("artist") == true
            )
        }

        let biggest = artists.sorted {
            if $0.albumCount != $1.albumCount { return $0.albumCount > $1.albumCount }
            let left = normalizedName($0.name)
            let right = normalizedName($1.name)
            return left == right ? $0.id < $1.id : left < right
        }
        return Ranking(
            artists: biggest.prefix(7).map { RankedArtist(artist: $0, plays: nil, share: nil) },
            playedArtistIDs: [],
            lowSample: false
        )
    }

    static func recent(_ insights: ArtistInsightsResponse?) -> [RecentArtistListen] {
        Array((insights?.recent ?? []).prefix(12))
    }

    static func rediscover(_ insights: ArtistInsightsResponse?, now: Date = .now) -> [RediscoverArtist] {
        let cutoff = now.addingTimeInterval(-180 * 86_400)
        let eligible = (insights?.rediscover ?? []).lazy.filter { artist in
            guard let lastListen = date(artist.lastListenedAt) else { return false }
            return lastListen < cutoff
        }
        return Array(eligible.prefix(6))
    }

    static func relativeTime(_ timestamp: String, now: Date = .now, calendar: Calendar = .current) -> String? {
        guard let listenedAt = date(timestamp) else { return nil }
        let elapsed = max(0, now.timeIntervalSince(listenedAt))
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: listenedAt),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<1:
            let hours = Int(elapsed / 3_600)
            return hours > 0 ? "\(hours)h ago" : "today"
        case 1: return "yesterday"
        case 2...6: return "\(days) days"
        case 7...13: return "last week"
        default:
            let formatter = RelativeDateTimeFormatter()
            return formatter.localizedString(for: listenedAt, relativeTo: now)
        }
    }

    private static func date(_ timestamp: String) -> Date? {
        try? Date.ISO8601FormatStyle().parse(timestamp)
    }

    private static func normalizedName(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
