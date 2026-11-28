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
}
