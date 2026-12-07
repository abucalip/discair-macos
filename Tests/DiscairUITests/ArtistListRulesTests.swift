import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

struct ArtistListRulesTests {
    @Test func ranksOwnedArtistsAndKeepsPlayedIDsBeyondTheHero() throws {
        let artists = try libraryArtists(["Aïwa"] + (1...7).map { "Artist \($0)" })
        let entries = [
            TasteEntry(value: "Outside the library", count: 100, share: 0.5),
            TasteEntry(value: "  AIWA ", count: 21, share: 0.105),
            TasteEntry(value: "Aïwa", count: 2, share: 0.01),
        ] + (1...7).map { TasteEntry(value: "artist\t\($0)", count: $0, share: 0) }
        let window = TasteWindow(listens: 200, lowSample: false, dimensionLowSample: ["artist": true],
                                 dimensions: ["artist": entries])
        let ranking = ArtistListRules.ranking(artists, window: window)
        #expect(ranking.title == "On repeat")
        #expect(ranking.caption == "Few listens in this period")
        #expect(ranking.artists.map(\.artist.id) == ["0", "7", "6", "5", "4", "3", "2"])
        #expect(ranking.artists.first?.plays == 21)
        #expect(ranking.artists.first?.share == 0.105)
        #expect(ranking.playedArtistIDs == Set(artists.map(\.id)))
    }

    @Test func fallsBackToAlbumCountsWithoutOwnedTasteMatches() throws {
        let artists = try libraryArtists(["Aïwa", "AIWA"] + (1...7).map { "Artist \($0)" })
        let ambiguous = TasteWindow(listens: 1, lowSample: true, dimensions: [
            "artist": [TasteEntry(value: "Aiwa", count: 1, share: 1)]
        ])
        for window in [nil, ambiguous] {
            let ranking = ArtistListRules.ranking(artists, window: window)
            #expect(ranking.title == "Most albums in your library")
            #expect(ranking.caption == nil)
            #expect(ranking.playedArtistIDs.isEmpty)
            #expect(ranking.artists.map(\.artist.albumCount) == [8, 7, 6, 5, 4, 3, 2])
            #expect(ranking.artists.allSatisfy { $0.plays == nil && $0.share == nil })
        }
    }

    @Test func mapsPeriodsAndDetectsArtistTasteIndependentlyOfTheSelectedWindow() throws {
        #expect(ArtistListRules.Period.allCases.map(\.rawValue) == ["recent", "mid", "all_time"])
        let profiles = try JSONDecoder().decode(TasteProfiles.self, from: Data("""
        {"windows":{"recent":{"dimensions":{}},"all_time":{"dimensions":{"artist":[
          {"value":"Adele","count":4,"share":0.8}
        ]}}}}
        """.utf8))
        #expect(ArtistListRules.hasTaste(profiles))
        #expect(!ArtistListRules.hasTaste(nil))
    }

    @Test func capsShelvesAndKeepsOnlyRediscoverArtistsBeyondTheCutoff() throws {
        let old = "2026-01-01T00:00:00Z"
        let cutoff = "2026-06-10T00:00:00Z"
        let recent = (0..<20).map {
            ["artist": "Artist \($0)", "artist_id": "\($0)", "last_listened_at": cutoff, "listens_7d": 0] as [String: Any]
        }
        let rediscover = (0..<8).map {
            ["artist": "Artist \($0)", "artist_id": "\($0)", "last_listened_at": $0 == 0 ? cutoff : old,
             "all_time_count": 20 - $0] as [String: Any]
        }
        let data = try JSONSerialization.data(withJSONObject: ["recent": recent, "rediscover": rediscover])
        let insights = try JSONDecoder().decode(ArtistInsightsResponse.self, from: data)
        let now = try Date.ISO8601FormatStyle().parse("2026-12-07T00:00:00Z")
        #expect(ArtistListRules.recent(insights).map(\.artistID) == (0..<12).map(String.init))
        #expect(ArtistListRules.rediscover(insights, now: now).map(\.artistID) == (1...6).map(String.init))
        #expect(ArtistListRules.recent(nil).isEmpty && ArtistListRules.rediscover(nil).isEmpty)
    }

    @Test(arguments: [
        ("2026-12-07T12:00:00Z", "2h ago"),
        ("2026-12-07T13:30:00Z", "today"),
        ("2026-12-06T23:59:00Z", "yesterday"),
        ("2026-12-04T00:00:00Z", "3 days"),
        ("2026-11-29T00:00:00Z", "last week"),
    ])
    func formatsRecentTimes(timestamp: String, label: String) throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-12-07T14:00:00Z")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        #expect(ArtistListRules.relativeTime(timestamp, now: now, calendar: calendar) == label)
    }

    private func libraryArtists(_ names: [String]) throws -> [LibraryArtist] {
        let rows = names.enumerated().map { index, name in
            ["id": "\(index)", "key": "\(index)", "name": name, "album_count": index] as [String: Any]
        }
        return try JSONDecoder().decode([LibraryArtist].self, from: JSONSerialization.data(withJSONObject: rows))
    }
}
