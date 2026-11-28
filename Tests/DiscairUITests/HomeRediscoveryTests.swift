import DiscairNavidrome
import Foundation
import Testing
@testable import DiscairUI

@Suite("Home rediscovery helpers") struct HomeRediscoveryTests {
    static var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    static let now = utc.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))!

    private static func daysAgo(_ days: Int) -> Date {
        utc.date(byAdding: .day, value: -days, to: now)!
    }

    // MARK: 1–3 months ago (30...105 days)

    @Test func addedOneToThreeMonthsAgoRespectsBoundaries() {
        #expect(!HomeRediscovery.isAddedOneToThreeMonthsAgo(created: nil, now: Self.now, calendar: Self.utc))
        #expect(!HomeRediscovery.isAddedOneToThreeMonthsAgo(created: Self.daysAgo(-1), now: Self.now, calendar: Self.utc))
        #expect(!HomeRediscovery.isAddedOneToThreeMonthsAgo(created: Self.daysAgo(29), now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isAddedOneToThreeMonthsAgo(created: Self.daysAgo(30), now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isAddedOneToThreeMonthsAgo(created: Self.daysAgo(60), now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isAddedOneToThreeMonthsAgo(created: Self.daysAgo(105), now: Self.now, calendar: Self.utc))
        #expect(!HomeRediscovery.isAddedOneToThreeMonthsAgo(created: Self.daysAgo(106), now: Self.now, calendar: Self.utc))
    }

    // MARK: 6+ months quiet (180+ days)

    @Test func sixMonthsQuietMatchesPlayedOrUnplayedThreshold() {
        // Played albums
        #expect(!HomeRediscovery.isSixMonthsQuiet(created: Self.daysAgo(400), played: Self.daysAgo(179), playCount: 4, now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isSixMonthsQuiet(created: Self.daysAgo(400), played: Self.daysAgo(180), playCount: 4, now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isSixMonthsQuiet(created: nil, played: Self.daysAgo(250), playCount: 1, now: Self.now, calendar: Self.utc))

        // Never-played albums
        #expect(!HomeRediscovery.isSixMonthsQuiet(created: Self.daysAgo(179), played: nil, playCount: 0, now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isSixMonthsQuiet(created: Self.daysAgo(180), played: nil, playCount: 0, now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isSixMonthsQuiet(created: Self.daysAgo(200), played: nil, playCount: nil, now: Self.now, calendar: Self.utc))

        // Missing timestamps or inconsistent playCount without played date
        #expect(!HomeRediscovery.isSixMonthsQuiet(created: nil, played: nil, playCount: 0, now: Self.now, calendar: Self.utc))
        #expect(!HomeRediscovery.isSixMonthsQuiet(created: Self.daysAgo(300), played: nil, playCount: 3, now: Self.now, calendar: Self.utc))
    }

    // MARK: Faded favorites (playCount >= 5, played 21...120 days ago)

    @Test func fadedFavoriteRespectsPlayCountAndWindow() {
        #expect(!HomeRediscovery.isFadedFavorite(playCount: 4, played: Self.daysAgo(45), now: Self.now, calendar: Self.utc))
        #expect(!HomeRediscovery.isFadedFavorite(playCount: 5, played: Self.daysAgo(20), now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isFadedFavorite(playCount: 5, played: Self.daysAgo(21), now: Self.now, calendar: Self.utc))
        #expect(HomeRediscovery.isFadedFavorite(playCount: 12, played: Self.daysAgo(120), now: Self.now, calendar: Self.utc))
        #expect(!HomeRediscovery.isFadedFavorite(playCount: 12, played: Self.daysAgo(121), now: Self.now, calendar: Self.utc))
        #expect(!HomeRediscovery.isFadedFavorite(playCount: 10, played: nil, now: Self.now, calendar: Self.utc))
    }

    // MARK: Deterministic RNG

    @Test func seededGeneratorIsDeterministic() {
        var a = HomeRediscovery.generator(seed: 42)
        var b = HomeRediscovery.generator(seed: 42)
        var c = HomeRediscovery.generator(seed: 43)

        let seqA = (0..<5).map { _ in a.next() }
        let seqB = (0..<5).map { _ in b.next() }
        let seqC = (0..<5).map { _ in c.next() }

        #expect(seqA == seqB)
        #expect(seqA != seqC)
    }

    // MARK: Slice 2 — Prompt cards & adaptive shelf

    private static func album(
        id: String,
        createdDaysAgo: Int? = nil,
        playedDaysAgo: Int? = nil,
        playCount: Int? = nil
    ) -> NavidromeAlbum {
        var fields = [
            #""id":"\#(id)""#,
            #""name":"Album \#(id)""#,
            #""artist":"Artist \#(id)""#,
            #""artistId":"ar-\#(id)""#,
            #""coverArt":"al-\#(id)""#,
            #""year":2020"#,
            #""genre":"Electronic""#,
        ]
        if let createdDaysAgo {
            fields.append(#""created":"\#(daysAgo(createdDaysAgo).ISO8601Format())""#)
        }
        if let playedDaysAgo {
            fields.append(#""played":"\#(daysAgo(playedDaysAgo).ISO8601Format())""#)
        }
        if let playCount {
            fields.append(#""playCount":\#(playCount)"#)
        }
        let json = "{\(fields.joined(separator: ","))}"
        return try! JSONDecoder().decode(NavidromeAlbum.self, from: Data(json.utf8))
    }

    @Test func promptCardsFilterSortAndCapEachBucket() {
        let albums: [NavidromeAlbum] = [
            // Excluded from 1-3 months (too recent / too old)
            Self.album(id: "too-new", createdDaysAgo: 10, playCount: 0),
            Self.album(id: "too-old-for-months", createdDaysAgo: 120, playCount: 0),
            // 7 albums in 1-3 months window (30...105), lowest playCount first
            Self.album(id: "m1", createdDaysAgo: 40, playedDaysAgo: 35, playCount: 2),
            Self.album(id: "m2", createdDaysAgo: 50, playCount: 0),
            Self.album(id: "m3", createdDaysAgo: 60, playedDaysAgo: 50, playCount: 1),
            Self.album(id: "m4", createdDaysAgo: 70, playCount: 0),
            Self.album(id: "m5", createdDaysAgo: 80, playedDaysAgo: 40, playCount: 1),
            Self.album(id: "m6", createdDaysAgo: 90, playCount: 0),
            Self.album(id: "m7", createdDaysAgo: 100, playedDaysAgo: 30, playCount: 3),
            // Faded favorites (playCount >= 5, played 21...120 days ago), sorted by playCount desc
            Self.album(id: "f1", createdDaysAgo: 200, playedDaysAgo: 30, playCount: 8),
            Self.album(id: "f2", createdDaysAgo: 200, playedDaysAgo: 40, playCount: 25),
            Self.album(id: "f-low", createdDaysAgo: 200, playedDaysAgo: 30, playCount: 4),
            Self.album(id: "f-recent", createdDaysAgo: 200, playedDaysAgo: 10, playCount: 30),
            // Dusty shelf (180+ days quiet)
            Self.album(id: "d1", createdDaysAgo: 300, playedDaysAgo: 200, playCount: 2),
            Self.album(id: "d2", createdDaysAgo: 250, playCount: 0),
        ]

        let cards = HomeRediscovery.promptCards(
            albums: albums,
            excludingNewOnShelf: ["too-new"],
            luckyDipSeed: 7,
            now: Self.now,
            calendar: Self.utc
        )

        #expect(cards.map(\.id) == ["months", "faded", "dusty", "random"])

        let months = cards[0]
        #expect(months.subtitle == "7 albums")
        #expect(months.albums.count == 6)
        #expect(months.covers.count == 4)
        // Lowest playCount (0) first: m2, m4, m6
        #expect(months.albums.prefix(3).map(\.id) == ["m2", "m4", "m6"])
        #expect(!months.albums.contains(where: { $0.id == "too-new" || $0.id == "too-old-for-months" }))

        let faded = cards[1]
        #expect(faded.subtitle == "2 albums")
        #expect(faded.albums.map(\.id) == ["f2", "f1"])

        let dusty = cards[2]
        #expect(dusty.subtitle == "2 albums")
        #expect(dusty.albums.map(\.id) == ["d2", "d1"])

        let random = cards[3]
        #expect(random.albums.count == 6)
        #expect(!random.albums.contains(where: { $0.id == "too-new" }))
    }

    @Test func promptCardsHandleEmptyBucketsHonestly() {
        let cards = HomeRediscovery.promptCards(
            albums: [],
            excludingNewOnShelf: [],
            luckyDipSeed: 0,
            now: Self.now,
            calendar: Self.utc
        )

        #expect(cards.count == 4)
        for card in cards {
            #expect(card.subtitle == "0 albums")
            #expect(card.covers.isEmpty)
            #expect(card.albums.isEmpty)
        }
    }

    @Test func luckyDipExcludesNewOnShelfAndIsSeedDeterministic() {
        let albums = (1...12).map { Self.album(id: "a\($0)", createdDaysAgo: $0 * 10) }
        let excluded: Set<String> = ["a1", "a2", "a3"]

        let first = HomeRediscovery.promptCards(albums: albums, excludingNewOnShelf: excluded, luckyDipSeed: 11, now: Self.now, calendar: Self.utc)[3]
        let second = HomeRediscovery.promptCards(albums: albums, excludingNewOnShelf: excluded, luckyDipSeed: 11, now: Self.now, calendar: Self.utc)[3]
        let third = HomeRediscovery.promptCards(albums: albums, excludingNewOnShelf: excluded, luckyDipSeed: 12, now: Self.now, calendar: Self.utc)[3]

        #expect(first.albums.map(\.id) == second.albums.map(\.id))
        #expect(first.albums.map(\.id) != third.albums.map(\.id))
        #expect(first.albums.allSatisfy { !excluded.contains($0.id) })
        #expect(first.subtitle == "9 albums")
    }

    @Test func shelfAlbumStatusFormatsEachLens() {
        let m = Self.album(id: "m", createdDaysAgo: 60, playCount: 0)
        #expect(HomeRediscovery.shelfAlbumStatus(m, promptID: "months", now: Self.now, calendar: Self.utc) == "Added 2 mo ago · unplayed")

        let f = Self.album(id: "f", createdDaysAgo: 200, playedDaysAgo: 35, playCount: 14)
        #expect(HomeRediscovery.shelfAlbumStatus(f, promptID: "faded", now: Self.now, calendar: Self.utc) == "14 plays · quiet 5 wk")

        let d = Self.album(id: "d", createdDaysAgo: 400, playedDaysAgo: 240, playCount: 3)
        #expect(HomeRediscovery.shelfAlbumStatus(d, promptID: "dusty", now: Self.now, calendar: Self.utc) == "Last played 8 mo ago")
    }
}
