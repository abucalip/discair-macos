import DiscairLibrarian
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
        artist: String? = nil,
        artistId: String? = nil,
        year: Int? = 2020,
        genre: String? = "Electronic",
        createdDaysAgo: Int? = nil,
        playedDaysAgo: Int? = nil,
        playCount: Int? = nil
    ) -> NavidromeAlbum {
        let artistName = artist ?? "Artist \(id)"
        let resolvedArtistId = artistId ?? "ar-\(id)"
        var fields = [
            #""id":"\#(id)""#,
            #""name":"Album \#(id)""#,
            #""artist":"\#(artistName)""#,
            #""artistId":"\#(resolvedArtistId)""#,
            #""coverArt":"al-\#(id)""#,
        ]
        if let year {
            fields.append(#""year":\#(year)"#)
        }
        if let genre {
            fields.append(#""genre":"\#(genre)""#)
        }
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

    // MARK: Slice 3 — Artists you haven't visited

    @Test func unvisitedArtistsAggregatesByArtistAndRespectsRecencyCutoff() {
        let albums: [NavidromeAlbum] = [
            // Recent artist (played 10 days ago on one album, 90 on another) -> excluded
            Self.album(id: "rec-1", artist: "Recent Artist", artistId: "ar-rec", createdDaysAgo: 200, playedDaysAgo: 90, playCount: 4),
            Self.album(id: "rec-2", artist: "Recent Artist", artistId: "ar-rec", createdDaysAgo: 200, playedDaysAgo: 10, playCount: 2),
            // Boundary: played 29 days ago -> excluded
            Self.album(id: "b29", artist: "Day 29 Artist", artistId: "ar-29", createdDaysAgo: 100, playedDaysAgo: 29, playCount: 3),
            // Boundary: played 30 days ago -> included
            Self.album(id: "b30", artist: "Day 30 Artist", artistId: "ar-30", createdDaysAgo: 100, playedDaysAgo: 30, playCount: 3),
            // Multi-album played 42 days ago (6 wk) -> included and preferred over single-album artists
            Self.album(id: "m-1", artist: "Boards of Canada", artistId: "ar-boc", createdDaysAgo: 300, playedDaysAgo: 90, playCount: 5),
            Self.album(id: "m-2", artist: "Boards of Canada", artistId: "ar-boc", createdDaysAgo: 250, playedDaysAgo: 42, playCount: 12),
            // Multi-album unplayed, added 90 days ago (3 mo) -> included with Added status
            Self.album(id: "u-1", artist: "Grouper", artistId: "ar-grp", createdDaysAgo: 120, playCount: 0),
            Self.album(id: "u-2", artist: "Grouper", artistId: "ar-grp", createdDaysAgo: 90, playCount: 0),
            Self.album(id: "u-3", artist: "Grouper", artistId: "ar-grp", createdDaysAgo: 150, playCount: 0),
            // Unplayed, added 20 days ago -> excluded
            Self.album(id: "new-1", artist: "Too New", artistId: "ar-new", createdDaysAgo: 20, playCount: 0),
            // Plays > 0 but missing played timestamp -> excluded honestly
            Self.album(id: "nodate-1", artist: "No Date", artistId: "ar-nd", createdDaysAgo: 200, playCount: 4),
        ]

        let result = HomeRediscovery.unvisitedArtists(albums: albums, now: Self.now, calendar: Self.utc)

        #expect(result.map(\.name) == ["Grouper", "Boards of Canada", "Day 30 Artist"])

        let grouper = result[0]
        #expect(grouper.albumCount == 3)
        #expect(grouper.status == "Added 3 mo ago · 3 albums")

        let boc = result[1]
        #expect(boc.albumCount == 2)
        #expect(boc.representativeAlbum.id == "m-2")
        #expect(boc.status == "Quiet 6 wk · 2 albums")

        let day30 = result[2]
        #expect(day30.albumCount == 1)
        #expect(day30.status == "Quiet 4 wk · 1 album")
    }

    @Test func unvisitedArtistsCapsAtLimitAndPrefersMultiAlbumArtists() {
        var albums: [NavidromeAlbum] = [
            // Single-album artist quiet for 500 days
            Self.album(id: "single-old", artist: "Solo Old", artistId: "ar-solo", createdDaysAgo: 600, playedDaysAgo: 500, playCount: 2),
        ]
        // 6 multi-album artists quiet for 40..90 days
        for i in 1...6 {
            albums.append(Self.album(id: "ma-\(i)-a", artist: "Multi \(i)", artistId: "ar-m\(i)", createdDaysAgo: 200, playedDaysAgo: 35 + i, playCount: 2))
            albums.append(Self.album(id: "ma-\(i)-b", artist: "Multi \(i)", artistId: "ar-m\(i)", createdDaysAgo: 200, playedDaysAgo: 80 + i, playCount: 1))
        }

        let result = HomeRediscovery.unvisitedArtists(albums: albums, now: Self.now, calendar: Self.utc)

        #expect(result.count == 6)
        #expect(result.allSatisfy { $0.albumCount == 2 })
        #expect(!result.contains(where: { $0.name == "Solo Old" }))
    }

    // MARK: Slice 4 — Songs from the back catalog

    private static func song(
        id: String,
        title: String = "Track",
        album: String? = "Album",
        artist: String? = "Artist",
        createdDaysAgo: Int? = nil,
        playedDaysAgo: Int? = nil,
        playCount: Int? = nil
    ) -> NavidromeSong {
        var fields = [
            #""id":"\#(id)""#,
            #""title":"\#(title)""#,
            #""albumId":"al-\#(id)""#,
            #""artistId":"ar-\#(id)""#,
            #""coverArt":"mf-\#(id)""#,
            #""track":1"#,
            #""discNumber":1"#,
            #""year":2020"#,
            #""genre":"Electronic""#,
            #""duration":210"#,
            #""bitRate":320"#,
            #""suffix":"flac""#,
            #""contentType":"audio/flac""#,
        ]
        if let album { fields.append(#""album":"\#(album)""#) }
        if let artist { fields.append(#""artist":"\#(artist)""#) }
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
        return try! JSONDecoder().decode(NavidromeSong.self, from: Data(json.utf8))
    }

    @Test func backCatalogSongReasonTagsMatchRules() {
        let loved = Self.song(id: "s1", createdDaysAgo: 200, playedDaysAgo: 28, playCount: 4)
        let added = Self.song(id: "s2", createdDaysAgo: 60, playedDaysAgo: nil, playCount: 1)
        let recentPlay = Self.song(id: "s3", createdDaysAgo: 200, playedDaysAgo: 5, playCount: 10)
        let oldUnplayed = Self.song(id: "s4", createdDaysAgo: 200, playedDaysAgo: nil, playCount: 0)

        #expect(HomeRediscovery.backCatalogReason(for: loved, now: Self.now, calendar: Self.utc) == "Loved 4 wk ago")
        #expect(HomeRediscovery.backCatalogReason(for: added, now: Self.now, calendar: Self.utc) == "Added 2 mo ago")
        #expect(HomeRediscovery.backCatalogReason(for: recentPlay, now: Self.now, calendar: Self.utc) == "Random pull")
        #expect(HomeRediscovery.backCatalogReason(for: oldUnplayed, now: Self.now, calendar: Self.utc) == "Random pull")
    }

    @Test func backCatalogSongsDeduplicatesBalancesAndRerolls() {
        #expect(HomeRediscovery.backCatalogSongs(songs: [], randomSongs: [], now: Self.now, calendar: Self.utc).isEmpty)

        var librarySongs: [NavidromeSong] = []
        var randomPulls: [NavidromeSong] = []
        for i in 1...4 {
            librarySongs.append(Self.song(id: "loved-\(i)", title: "Loved \(i)", createdDaysAgo: 200, playedDaysAgo: 25 + i, playCount: 5))
            librarySongs.append(Self.song(id: "added-\(i)", title: "Added \(i)", createdDaysAgo: 45 + i, playCount: 1))
            randomPulls.append(Self.song(id: "rand-\(i)", title: "Rand \(i)", createdDaysAgo: 300, playCount: 0))
        }
        // Duplicate ID in randomPulls should be deduplicated
        randomPulls.append(Self.song(id: "loved-1", title: "Loved 1 Dup", createdDaysAgo: 200, playedDaysAgo: 26, playCount: 5))

        let pick0 = HomeRediscovery.backCatalogSongs(
            songs: librarySongs,
            randomSongs: randomPulls,
            seed: 0,
            now: Self.now,
            calendar: Self.utc
        )
        let pick0Repeat = HomeRediscovery.backCatalogSongs(
            songs: librarySongs,
            randomSongs: randomPulls,
            seed: 0,
            now: Self.now,
            calendar: Self.utc
        )
        let pick1 = HomeRediscovery.backCatalogSongs(
            songs: librarySongs,
            randomSongs: randomPulls,
            seed: 1,
            now: Self.now,
            calendar: Self.utc
        )

        #expect(pick0 == pick0Repeat)
        #expect(pick0.count == 6)
        #expect(Set(pick0.map(\.id)).count == 6)
        #expect(pick0.filter { $0.reason.hasPrefix("Loved ") }.count == 2)
        #expect(pick0.filter { $0.reason.hasPrefix("Added ") }.count == 2)
        #expect(pick0.filter { $0.reason == "Random pull" }.count == 2)
        #expect(pick0.map(\.id) != pick1.map(\.id))
    }

    // MARK: Slice 5 — Crate digger

    @Test func crateMetadataOmitsMissingFieldsCleanly() {
        let full = Self.album(id: "c1", year: 1998, genre: "Electronic", createdDaysAgo: 200, playedDaysAgo: 150)
        #expect(HomeRediscovery.crateMetadata(for: full, now: Self.now, calendar: Self.utc) == "1998 · Electronic · last played 5 mo ago")

        let unplayed = Self.album(id: "c2", year: 1993, genre: "Shoegaze", createdDaysAgo: 120)
        #expect(HomeRediscovery.crateMetadata(for: unplayed, now: Self.now, calendar: Self.utc) == "1993 · Shoegaze · added 4 mo ago")

        let partial = Self.album(id: "c3", year: nil, genre: "   ", playedDaysAgo: 0)
        #expect(HomeRediscovery.crateMetadata(for: partial, now: Self.now, calendar: Self.utc) == "last played today")

        let bare = Self.album(id: "c4", year: 0, genre: nil)
        #expect(HomeRediscovery.crateMetadata(for: bare, now: Self.now, calendar: Self.utc) == "")
    }

    @Test func crateDiggerExcludesOtherShelvesAndIsDeterministicBySeed() {
        let albums = (1...12).map { i in
            Self.album(id: "al-\(i)", createdDaysAgo: 200, playedDaysAgo: 90 + i)
        }
        let excluded: Set<String> = ["al-1", "al-2", "al-3", "al-4"]

        let roll0 = HomeRediscovery.crateDiggerAlbums(
            albums: albums,
            excluding: excluded,
            seed: 0,
            now: Self.now,
            calendar: Self.utc
        )
        let roll0Reordered = HomeRediscovery.crateDiggerAlbums(
            albums: albums.reversed(),
            excluding: excluded,
            seed: 0,
            now: Self.now,
            calendar: Self.utc
        )
        let roll1 = HomeRediscovery.crateDiggerAlbums(
            albums: albums,
            excluding: excluded,
            seed: 1,
            now: Self.now,
            calendar: Self.utc
        )

        #expect(roll0.count == 4)
        #expect(roll0 == roll0Reordered)
        #expect(Set(roll0.map(\.id)).isDisjoint(with: excluded))
        #expect(Set(roll0.map(\.id)).count == 4)
        #expect(roll0.map(\.id) != roll1.map(\.id))

        let emptyWhenAllExcluded = HomeRediscovery.crateDiggerAlbums(
            albums: Array(albums.prefix(4)),
            excluding: excluded,
            seed: 0,
            now: Self.now,
            calendar: Self.utc
        )
        #expect(emptyWhenAllExcluded.isEmpty)
    }

    // MARK: Slice 6 — Heavy rotation, gone quiet

    @Test func fadedFavoritesSelectsTopFourSortedByPlayCountAndFormatsSubtitles() {
        let albums = [
            Self.album(id: "too-few-plays", artist: "Artist A", year: 2010, playedDaysAgo: 40, playCount: 4),
            Self.album(id: "too-recent", artist: "Artist B", year: 2011, playedDaysAgo: 20, playCount: 50),
            Self.album(id: "too-old", artist: "Artist C", year: 2012, playedDaysAgo: 121, playCount: 40),
            Self.album(id: "spot", artist: "Radiohead", year: 2007, playedDaysAgo: 28, playCount: 28),
            Self.album(id: "run-1", artist: "Beach House", year: 2010, playedDaysAgo: 42, playCount: 18),
            Self.album(id: "run-2", artist: "LCD Soundsystem", year: nil, playedDaysAgo: 60, playCount: 14),
            Self.album(id: "run-3", artist: "Boards of Canada", year: 2002, playedDaysAgo: 90, playCount: 9),
            Self.album(id: "run-4", artist: "Four Tet", year: 2015, playedDaysAgo: 35, playCount: 5),
        ]

        let spots = HomeRediscovery.fadedFavorites(albums: albums, now: Self.now, calendar: Self.utc)
        #expect(spots.map(\.id) == ["spot", "run-1", "run-2", "run-3"])
        #expect(spots[0].quietAgo == "4 wk ago")
        #expect(spots[0].spotlightSubtitle == "Radiohead · 2007 · 28 plays · quiet 4 wk")
        #expect(spots[1].subtitle == "Beach House · 18 plays · quiet 6 wk")
        #expect(spots[2].spotlightSubtitle == "LCD Soundsystem · 14 plays · quiet 2 mo")
        #expect(spots[3].subtitle == "Boards of Canada · 9 plays · quiet 3 mo")

        let empty = HomeRediscovery.fadedFavorites(
            albums: [Self.album(id: "fresh", playedDaysAgo: 5, playCount: 10)],
            now: Self.now,
            calendar: Self.utc
        )
        #expect(empty.isEmpty)
    }

    // MARK: Slice 7 — True time-windowed Heavy rotation, gone quiet

    @Test func fadedFavoritesPrefersServerWindowedItemsAndFallsBackWhenUnmatched() {
        let albums = [
            Self.album(id: "alb-1", artist: "Radiohead", year: 2007, playedDaysAgo: 28, playCount: 40),
            Self.album(id: "alb-2", artist: "Portishead", year: 1994, playedDaysAgo: 45, playCount: 12),
        ]
        let serverItems = [
            FadedFavoriteItem(
                albumID: "alb-1",
                artist: "Radiohead",
                album: "In Rainbows",
                year: 2007,
                plays: 28,
                peakMonth: "October",
                peakMonthPlays: 28,
                daysQuiet: 28
            ),
            FadedFavoriteItem(
                albumID: "alb-2",
                artist: "Portishead",
                album: "Dummy",
                year: 1994,
                plays: 19,
                peakMonth: "September",
                peakMonthPlays: 14,
                daysQuiet: 48
            ),
        ]

        let spots = HomeRediscovery.fadedFavorites(
            albums: albums,
            serverItems: serverItems,
            now: Self.now,
            calendar: Self.utc
        )
        #expect(spots.map(\.id) == ["alb-1", "alb-2"])
        #expect(spots[0].quietAgo == "4 wk ago")
        #expect(spots[0].spotlightSubtitle == "Radiohead · 2007 · 28 plays in October · quiet 4 wk")
        #expect(spots[1].subtitle == "Portishead · 14 plays in September · quiet 1 mo")

        // Unmatched server IDs fall back to the Slice 6 Navidrome heuristic.
        let fallback = HomeRediscovery.fadedFavorites(
            albums: albums,
            serverItems: [FadedFavoriteItem(albumID: "missing", plays: 10, daysQuiet: 30)],
            now: Self.now,
            calendar: Self.utc
        )
        #expect(fallback.map(\.id) == ["alb-1", "alb-2"])
        #expect(fallback[0].spotlightSubtitle == "Radiohead · 2007 · 40 plays · quiet 4 wk")
    }

    // MARK: Fast ISO-8601 parsing & precomputed Snapshot

    @Test func parseDateMatchesISO8601DateFormatterAcrossVariants() {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let samples = [
            "2026-11-28T12:00:00Z",
            "2026-11-28T12:00:00.125Z",
            "2024-02-29T23:59:59.999999Z",
            "2026-06-15T08:30:45+02:00",
            "2026-06-15T08:30:45-05:30",
            "1970-01-01T00:00:00Z",
        ]
        for raw in samples {
            let expected = fractional.date(from: raw) ?? plain.date(from: raw)
            let actual = HomeScreen.parseDate(raw)
            #expect(expected != nil)
            #expect(actual != nil)
            if let expected, let actual {
                #expect(abs(actual.timeIntervalSince(expected)) < 0.001, "mismatch for \(raw)")
            }
        }
        #expect(HomeScreen.parseDate(nil) == nil)
        #expect(HomeScreen.parseDate("") == nil)
        #expect(HomeScreen.parseDate("2025-13-45T00:00:00Z") == nil)
        #expect(HomeScreen.parseDate("not-a-date") == nil)
    }

    @Test func buildSnapshotMatchesIndividualHelpersAndPrecomputesAllPrompts() {
        let albums: [NavidromeAlbum] = (0..<24).map { i in
            Self.album(
                id: String(format: "alb-%02d", i),
                artist: "Artist \(i % 6)",
                artistId: "ar-\(i % 6)",
                year: 1990 + i,
                genre: "Ambient",
                createdDaysAgo: 40 + i * 10,
                playedDaysAgo: i % 3 == 0 ? nil : 25 + i * 8,
                playCount: i % 3 == 0 ? 0 : (i % 7) + 3
            )
        }
        let dashboard = HomeDashboard.build(.init(albums: albums, now: Self.now, calendar: Self.utc))
        let songs = [
            Self.song(id: "s-1", createdDaysAgo: 50, playedDaysAgo: 30, playCount: 5),
            Self.song(id: "s-2", createdDaysAgo: 60, playedDaysAgo: nil, playCount: 0),
        ]

        let snap = HomeRediscovery.buildSnapshot(
            HomeRediscovery.SnapshotInputs(
                albums: albums,
                dashboard: dashboard,
                songs: songs,
                songSeed: 3,
                crateSeed: 7,
                now: Self.now,
                calendar: Self.utc
            )
        )

        let byID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let excluded = HomeRediscovery.newOnShelfAlbumIDs(dashboard: dashboard, albumsByID: byID)
        let expectedCards = HomeRediscovery.promptCards(
            albums: albums,
            excludingNewOnShelf: excluded,
            now: Self.now,
            calendar: Self.utc
        )
        #expect(snap.promptCards == expectedCards)
        #expect(snap.unvisitedArtists == HomeRediscovery.unvisitedArtists(albums: albums, now: Self.now, calendar: Self.utc))
        #expect(snap.backCatalogSongs == HomeRediscovery.backCatalogSongs(songs: songs, seed: 3, now: Self.now, calendar: Self.utc))
        #expect(snap.fadedFavorites == HomeRediscovery.fadedFavorites(albums: albums, now: Self.now, calendar: Self.utc))

        for card in expectedCards {
            let expectedCrates = HomeRediscovery.crateDiggerAlbums(
                albums: albums,
                excluding: excluded.union(card.albums.map(\.id)),
                seed: 7,
                now: Self.now,
                calendar: Self.utc
            )
            #expect(snap.crateDigger(for: card.id) == expectedCrates)
            for album in card.albums {
                #expect(snap.shelfStatus(promptID: card.id, albumID: album.id) == HomeRediscovery.shelfAlbumStatus(album, promptID: card.id, now: Self.now, calendar: Self.utc))
            }
        }
    }

    @Test func buildSnapshotHandlesLargeLibraryQuickly() {
        let albums: [NavidromeAlbum] = (0..<5000).map { i in
            Self.album(
                id: String(format: "bulk-%04d", i),
                artist: "Artist \(i % 400)",
                artistId: "ar-\(i % 400)",
                year: 1970 + (i % 55),
                genre: "Electronic",
                createdDaysAgo: 15 + (i % 600),
                playedDaysAgo: i % 4 == 0 ? nil : 10 + (i % 400),
                playCount: i % 4 == 0 ? 0 : (i % 15)
            )
        }
        let dashboard = HomeDashboard.build(.init(albums: albums, now: Self.now, calendar: Self.utc))
        let clock = ContinuousClock()
        var snap = HomeRediscovery.Snapshot.empty
        let elapsed = clock.measure {
            snap = HomeRediscovery.buildSnapshot(
                HomeRediscovery.SnapshotInputs(
                    albums: albums,
                    dashboard: dashboard,
                    now: Self.now,
                    calendar: Self.utc
                )
            )
        }
        #expect(snap.promptCards.count == 4)
        #expect(!snap.unvisitedArtists.isEmpty)
        #expect(!snap.fadedFavorites.isEmpty)
        #expect(!snap.crateDigger(for: "months").isEmpty)
        #expect(elapsed < .seconds(2), "5,000-album snapshot took \(elapsed)")
    }
}
