import DiscairLibrarian
import DiscairNavidrome
import Foundation

/// Pure selection, date-window, and formatting helpers for the Home library-rediscovery modules.
/// No SwiftUI, no network; views only render computed state.
enum HomeRediscovery {

    // MARK: Constants

    static let addedWindowDays = 30...105
    static let fadedPlayCountMinimum = 5
    static let fadedWindowDays = 21...120
    static let dustyQuietMinimumDays = 180
    static let unvisitedArtistMinimumDays = 30
    static let songLovedPlayCountMinimum = 3
    static let songAddedPlayCountMaximum = 2
    static let backCatalogLimit = 6
    static let crateDiggerLimit = 4
    static let fadedFavoritesLimit = 4
    static let shelfLimit = 6
    static let collageLimit = 4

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
        let shelfTitle: String
        let covers: [NavidromeAlbum]
        let albums: [NavidromeAlbum]
    }

    struct UnvisitedArtist: Equatable, Identifiable {
        let id: String
        let name: String
        let albumCount: Int
        let representativeAlbum: NavidromeAlbum
        let albums: [NavidromeAlbum]
        let status: String
    }

    struct BackCatalogSong: Equatable, Identifiable {
        let id: String
        let song: NavidromeSong
        let reason: String
    }

    struct CrateDiggerAlbum: Equatable, Identifiable {
        let id: String
        let album: NavidromeAlbum
        let metadata: String
    }

    struct FadedFavoriteSpot: Equatable, Identifiable {
        let id: String
        let album: NavidromeAlbum
        let quietAgo: String
        let spotlightSubtitle: String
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

    // MARK: Formatting helpers

    static func countLabel(_ count: Int, singular: String, plural: String) -> String {
        "\(count) \(count == 1 ? singular : plural)"
    }

    static func shortAge(days: Int) -> String {
        if days <= 0 { return "today" }
        if days < 7 { return "\(days) d" }
        if days < 45 { return "\(max(1, days / 7)) wk" }
        if days < 365 { return "\(max(1, days / 30)) mo" }
        return "\(days / 365) yr"
    }

    /// Honest status line under each album tile in the Rediscover adaptive shelf.
    static func shelfAlbumStatus(_ album: NavidromeAlbum, promptID: String, now: Date, calendar: Calendar = .current) -> String {
        let created = parseDate(album.created)
        let played = parseDate(album.played)
        let plays = album.playCount ?? 0

        switch promptID {
        case "months":
            let addedPart: String? = daysElapsed(since: created, relativeTo: now, calendar: calendar)
                .map { "Added \(shortAge(days: $0)) ago" }
            let playPart = plays == 0 ? "unplayed" : countLabel(plays, singular: "play", plural: "plays")
            return [addedPart, playPart].compactMap { $0 }.joined(separator: " · ")

        case "faded":
            let playPart = countLabel(plays, singular: "play", plural: "plays")
            let quietPart: String? = daysElapsed(since: played, relativeTo: now, calendar: calendar)
                .map { "quiet \(shortAge(days: $0))" }
            return [playPart, quietPart].compactMap { $0 }.joined(separator: " · ")

        case "dusty":
            if let days = daysElapsed(since: played, relativeTo: now, calendar: calendar) {
                return "Last played \(shortAge(days: days)) ago"
            }
            if let days = daysElapsed(since: created, relativeTo: now, calendar: calendar) {
                return "Added \(shortAge(days: days)) ago · unplayed"
            }
            return "Unplayed"

        default:
            if let days = daysElapsed(since: played, relativeTo: now, calendar: calendar), plays > 0 {
                return "\(countLabel(plays, singular: "play", plural: "plays")) · \(shortAge(days: days)) ago"
            }
            if let days = daysElapsed(since: created, relativeTo: now, calendar: calendar) {
                return "Added \(shortAge(days: days)) ago"
            }
            return album.year.map(String.init) ?? "In library"
        }
    }

    // MARK: Slice 2 — Rediscover your library

    /// Builds the 4 prompt cards (`months`, `faded`, `dusty`, `random`) from owned Navidrome albums.
    static func promptCards(
        albums: [NavidromeAlbum],
        excludingNewOnShelf: Set<String>,
        luckyDipSeed: Int = 0,
        now: Date,
        calendar: Calendar = .current
    ) -> [PromptCard] {
        let monthsMatches = albums
            .filter { isAddedOneToThreeMonthsAgo(created: parseDate($0.created), now: now, calendar: calendar) }
            .sorted { a, b in
                let pa = a.playCount ?? 0, pb = b.playCount ?? 0
                if pa != pb { return pa < pb }
                let da = parseDate(a.played) ?? .distantPast
                let db = parseDate(b.played) ?? .distantPast
                if da != db { return da < db }
                return a.id < b.id
            }
        let monthsShelf = Array(monthsMatches.prefix(shelfLimit))

        let fadedMatches = sortedFadedFavoriteAlbums(albums, now: now, calendar: calendar)
        let fadedShelf = Array(fadedMatches.prefix(shelfLimit))

        let dustyMatches = albums
            .filter { isSixMonthsQuiet(created: parseDate($0.created), played: parseDate($0.played), playCount: $0.playCount, now: now, calendar: calendar) }
            .sorted { a, b in
                let da = parseDate(a.played) ?? parseDate(a.created) ?? .distantPast
                let db = parseDate(b.played) ?? parseDate(b.created) ?? .distantPast
                if da != db { return da < db }
                return a.id < b.id
            }
        let dustyShelf = Array(dustyMatches.prefix(shelfLimit))

        var rng = generator(seed: luckyDipSeed)
        let randomPool = albums
            .filter { !excludingNewOnShelf.contains($0.id) }
            .sorted { $0.id < $1.id }
            .shuffled(using: &rng)
        let randomShelf = Array(randomPool.prefix(shelfLimit))

        return [
            PromptCard(
                id: "months",
                title: "1–3 months ago",
                subtitle: countLabel(monthsMatches.count, singular: "album", plural: "albums"),
                shelfTitle: "Added 1–3 months ago",
                covers: Array(monthsShelf.prefix(collageLimit)),
                albums: monthsShelf
            ),
            PromptCard(
                id: "faded",
                title: "Faded favorites",
                subtitle: countLabel(fadedMatches.count, singular: "album", plural: "albums"),
                shelfTitle: "Heavy rotation, gone quiet",
                covers: Array(fadedShelf.prefix(collageLimit)),
                albums: fadedShelf
            ),
            PromptCard(
                id: "dusty",
                title: "Dusty shelf",
                subtitle: countLabel(dustyMatches.count, singular: "album", plural: "albums"),
                shelfTitle: "Dusty shelf (6+ months quiet)",
                covers: Array(dustyShelf.prefix(collageLimit)),
                albums: dustyShelf
            ),
            PromptCard(
                id: "random",
                title: "Lucky dip",
                subtitle: countLabel(randomPool.count, singular: "album", plural: "albums"),
                shelfTitle: "Lucky dip from your library",
                covers: Array(randomShelf.prefix(collageLimit)),
                albums: randomShelf
            ),
        ]
    }

    // MARK: Slice 3 — Artists you haven't visited

    /// Aggregates owned albums by artist and selects up to `limit` artists unvisited for 30+ days,
    /// preferring artists with 2+ owned albums.
    static func unvisitedArtists(
        albums: [NavidromeAlbum],
        limit: Int = shelfLimit,
        now: Date,
        calendar: Calendar = .current
    ) -> [UnvisitedArtist] {
        struct Group {
            let id: String
            var name: String
            var albums: [NavidromeAlbum]
        }

        var groups: [String: Group] = [:]
        for album in albums {
            let trimmedID = album.artistId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let trimmedName = album.artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmedID.isEmpty || !trimmedName.isEmpty else { continue }

            let key = !trimmedID.isEmpty ? "id:\(trimmedID)" : "name:\(trimmedName.lowercased())"
            let displayName = !trimmedName.isEmpty ? trimmedName : "Unknown Artist"
            if var existing = groups[key] {
                if existing.name == "Unknown Artist", !trimmedName.isEmpty {
                    existing.name = trimmedName
                }
                existing.albums.append(album)
                groups[key] = existing
            } else {
                groups[key] = Group(id: key, name: displayName, albums: [album])
            }
        }

        struct Candidate {
            let artist: UnvisitedArtist
            let quietDays: Int
        }

        let candidates: [Candidate] = groups.values.compactMap { group in
            let sortedAlbums = group.albums.sorted { a, b in
                let aHasCover = !(a.coverArt ?? "").isEmpty
                let bHasCover = !(b.coverArt ?? "").isEmpty
                if aHasCover != bHasCover { return aHasCover }
                let pa = a.playCount ?? 0, pb = b.playCount ?? 0
                if pa != pb { return pa > pb }
                let ya = a.year ?? 0, yb = b.year ?? 0
                if ya != yb { return ya > yb }
                return a.id < b.id
            }
            guard let representative = sortedAlbums.first else { return nil }

            let mostRecentPlayed = sortedAlbums
                .compactMap { parseDate($0.played) }
                .filter { daysElapsed(since: $0, relativeTo: now, calendar: calendar) != nil }
                .max()

            let mostRecentCreated = sortedAlbums
                .compactMap { parseDate($0.created) }
                .filter { daysElapsed(since: $0, relativeTo: now, calendar: calendar) != nil }
                .max()

            let totalPlays = sortedAlbums.reduce(0) { $0 + ($1.playCount ?? 0) }
            let countText = countLabel(sortedAlbums.count, singular: "album", plural: "albums")

            let quietDays: Int
            let status: String
            if let played = mostRecentPlayed,
               let days = daysElapsed(since: played, relativeTo: now, calendar: calendar),
               days >= unvisitedArtistMinimumDays {
                quietDays = days
                status = "Quiet \(shortAge(days: days)) · \(countText)"
            } else if mostRecentPlayed == nil,
                      totalPlays == 0,
                      let created = mostRecentCreated,
                      let days = daysElapsed(since: created, relativeTo: now, calendar: calendar),
                      days >= unvisitedArtistMinimumDays {
                quietDays = days
                status = "Added \(shortAge(days: days)) ago · \(countText)"
            } else {
                return nil
            }

            let artist = UnvisitedArtist(
                id: group.id,
                name: group.name,
                albumCount: sortedAlbums.count,
                representativeAlbum: representative,
                albums: sortedAlbums,
                status: status
            )
            return Candidate(artist: artist, quietDays: quietDays)
        }

        return candidates
            .sorted { a, b in
                let aMulti = a.artist.albumCount >= 2
                let bMulti = b.artist.albumCount >= 2
                if aMulti != bMulti { return aMulti }
                if a.quietDays != b.quietDays { return a.quietDays > b.quietDays }
                if a.artist.albumCount != b.artist.albumCount { return a.artist.albumCount > b.artist.albumCount }
                return a.artist.id < b.artist.id
            }
            .prefix(max(0, limit))
            .map(\.artist)
    }

    // MARK: Slice 4 — Songs from the back catalog

    /// Honest reason pill for a back-catalog song.
    static func backCatalogReason(
        for song: NavidromeSong,
        now: Date,
        calendar: Calendar = .current
    ) -> String {
        let plays = song.playCount ?? 0
        if plays >= songLovedPlayCountMinimum,
           let days = daysElapsed(since: parseDate(song.played), relativeTo: now, calendar: calendar),
           fadedWindowDays.contains(days) {
            return "Loved \(shortAge(days: days)) ago"
        }
        if plays <= songAddedPlayCountMaximum,
           let days = daysElapsed(since: parseDate(song.created), relativeTo: now, calendar: calendar),
           addedWindowDays.contains(days) {
            return "Added \(shortAge(days: days)) ago"
        }
        return "Random pull"
    }

    /// Combines loaded library songs and `getRandomSongs` pulls into up to `limit` tracks
    /// tagged by why they surfaced, deterministically shuffled by `seed`.
    static func backCatalogSongs(
        songs: [NavidromeSong],
        randomSongs: [NavidromeSong] = [],
        seed: Int = 0,
        limit: Int = backCatalogLimit,
        now: Date,
        calendar: Calendar = .current
    ) -> [BackCatalogSong] {
        guard limit > 0 else { return [] }

        var seen = Set<String>()
        var unique: [NavidromeSong] = []
        for song in songs + randomSongs where seen.insert(song.id).inserted {
            unique.append(song)
        }
        guard !unique.isEmpty else { return [] }

        var rng = generator(seed: seed)
        let sorted = unique.sorted { $0.id < $1.id }

        var loved: [BackCatalogSong] = []
        var added: [BackCatalogSong] = []
        var random: [BackCatalogSong] = []

        for song in sorted {
            let reason = backCatalogReason(for: song, now: now, calendar: calendar)
            let entry = BackCatalogSong(id: song.id, song: song, reason: reason)
            if reason.hasPrefix("Loved ") {
                loved.append(entry)
            } else if reason.hasPrefix("Added ") {
                added.append(entry)
            } else {
                random.append(entry)
            }
        }

        loved.shuffle(using: &rng)
        added.shuffle(using: &rng)
        random.shuffle(using: &rng)

        let quota = max(1, limit / 3)
        var picked: [BackCatalogSong] = []
        var leftovers: [BackCatalogSong] = []

        for bucket in [loved, added, random] {
            let take = min(quota, bucket.count)
            picked.append(contentsOf: bucket.prefix(take))
            if take < bucket.count {
                leftovers.append(contentsOf: bucket.dropFirst(take))
            }
        }

        if picked.count < limit && !leftovers.isEmpty {
            picked.append(contentsOf: leftovers.prefix(limit - picked.count))
        }

        return Array(picked.prefix(limit))
    }

    // MARK: Slice 5 — Crate digger

    /// Formats `year · genre · last played N mo ago` (or `added N mo ago` when unplayed),
    /// omitting missing fields cleanly.
    static func crateMetadata(
        for album: NavidromeAlbum,
        now: Date,
        calendar: Calendar = .current
    ) -> String {
        var parts: [String] = []
        if let year = album.year, year > 0 {
            parts.append(String(year))
        }
        if let genre = album.genre?.trimmingCharacters(in: .whitespacesAndNewlines), !genre.isEmpty {
            parts.append(genre)
        }
        if let days = daysElapsed(since: parseDate(album.played), relativeTo: now, calendar: calendar) {
            parts.append(days == 0 ? "last played today" : "last played \(shortAge(days: days)) ago")
        } else if let days = daysElapsed(since: parseDate(album.created), relativeTo: now, calendar: calendar) {
            parts.append(days == 0 ? "added today" : "added \(shortAge(days: days)) ago")
        }
        return parts.joined(separator: " · ")
    }

    /// Picks up to `limit` random owned albums excluding `excluding`, deterministically shuffled by `seed`.
    static func crateDiggerAlbums(
        albums: [NavidromeAlbum],
        excluding: Set<String> = [],
        seed: Int = 0,
        limit: Int = crateDiggerLimit,
        now: Date,
        calendar: Calendar = .current
    ) -> [CrateDiggerAlbum] {
        guard limit > 0 else { return [] }
        var rng = generator(seed: seed)
        let pool = albums
            .filter { !excluding.contains($0.id) }
            .sorted { $0.id < $1.id }
            .shuffled(using: &rng)
        return pool.prefix(limit).map { album in
            CrateDiggerAlbum(
                id: album.id,
                album: album,
                metadata: crateMetadata(for: album, now: now, calendar: calendar)
            )
        }
    }

    // MARK: Slice 6 — Heavy rotation, gone quiet

    /// Owned albums matching the faded-favorite rule (`playCount >= 5`, last played 21–120 days ago),
    /// sorted by highest `playCount`, then oldest `played`, then `id`.
    static func sortedFadedFavoriteAlbums(
        _ albums: [NavidromeAlbum],
        now: Date,
        calendar: Calendar = .current
    ) -> [NavidromeAlbum] {
        albums
            .filter { isFadedFavorite(playCount: $0.playCount, played: parseDate($0.played), now: now, calendar: calendar) }
            .sorted { a, b in
                let pa = a.playCount ?? 0, pb = b.playCount ?? 0
                if pa != pb { return pa > pb }
                let da = parseDate(a.played) ?? .distantPast
                let db = parseDate(b.played) ?? .distantPast
                if da != db { return da < db }
                return a.id < b.id
            }
    }

    /// Picks up to `limit` faded-favorite albums for the spotlight card (index 0) and runners-up (indices 1–3).
    /// When `serverItems` from `GET /api/insights/faded-favorites` match owned albums in `albums`, prefers those
    /// true time-windowed counts (e.g. `"28 plays in October · quiet 4 wk"`), falling back seamlessly to the
    /// Navidrome lifetime heuristic when offline or empty.
    static func fadedFavorites(
        albums: [NavidromeAlbum],
        serverItems: [FadedFavoriteItem] = [],
        limit: Int = fadedFavoritesLimit,
        now: Date,
        calendar: Calendar = .current
    ) -> [FadedFavoriteSpot] {
        guard limit > 0 else { return [] }
        if !serverItems.isEmpty {
            let albumsByID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let matched = serverItems.compactMap { item -> FadedFavoriteSpot? in
                guard let album = albumsByID[item.albumID] else { return nil }
                return serverFadedSpot(item: item, album: album)
            }
            if !matched.isEmpty {
                return Array(matched.prefix(limit))
            }
        }
        return sortedFadedFavoriteAlbums(albums, now: now, calendar: calendar)
            .prefix(limit)
            .map { album in
                let artist = album.artist?.trimmingCharacters(in: .whitespacesAndNewlines)
                let artistName = (artist?.isEmpty == false) ? artist! : "Unknown Artist"
                let plays = album.playCount ?? 0
                let playPart = countLabel(plays, singular: "play", plural: "plays")
                let days = daysElapsed(since: parseDate(album.played), relativeTo: now, calendar: calendar)
                let quietAgo = days.map { $0 == 0 ? "today" : "\(shortAge(days: $0)) ago" } ?? ""
                let quietShort = days.map { "quiet \(shortAge(days: $0))" }

                var spotlightParts: [String] = [artistName]
                if let year = album.year, year > 0 {
                    spotlightParts.append(String(year))
                }
                spotlightParts.append([playPart, quietShort].compactMap { $0 }.joined(separator: " · "))

                let rowStatus = [playPart, quietShort].compactMap { $0 }.joined(separator: " · ")
                let rowSubtitle = "\(artistName) · \(rowStatus)"

                return FadedFavoriteSpot(
                    id: album.id,
                    album: album,
                    quietAgo: quietAgo,
                    spotlightSubtitle: spotlightParts.joined(separator: " · "),
                    subtitle: rowSubtitle
                )
            }
    }

    private static func serverFadedSpot(item: FadedFavoriteItem, album: NavidromeAlbum) -> FadedFavoriteSpot {
        let artist = album.artist?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackArtist = item.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let artistName = (artist?.isEmpty == false) ? artist! : (!fallbackArtist.isEmpty ? fallbackArtist : "Unknown Artist")

        let playPart: String
        let month = item.peakMonth.trimmingCharacters(in: .whitespacesAndNewlines)
        if !month.isEmpty, item.peakMonthPlays > 0 {
            playPart = "\(countLabel(item.peakMonthPlays, singular: "play", plural: "plays")) in \(month)"
        } else {
            playPart = countLabel(item.plays, singular: "play", plural: "plays")
        }

        let quietAgo = item.daysQuiet == 0 ? "today" : "\(shortAge(days: item.daysQuiet)) ago"
        let quietShort = "quiet \(shortAge(days: item.daysQuiet))"

        var spotlightParts: [String] = [artistName]
        let year = album.year ?? item.year
        if let year, year > 0 {
            spotlightParts.append(String(year))
        }
        spotlightParts.append("\(playPart) · \(quietShort)")

        return FadedFavoriteSpot(
            id: album.id,
            album: album,
            quietAgo: quietAgo,
            spotlightSubtitle: spotlightParts.joined(separator: " · "),
            subtitle: "\(artistName) · \(playPart) · \(quietShort)"
        )
    }
}
