import DiscairAudio
import DiscairCore
import DiscairLibrarian
import DiscairNavidrome
import Foundation
import Observation

/// What the screens show. Without a session it holds the mockup's sample data (previews, screenshot tests); after
/// a connect it holds the owner's real library (contract M5). Themes only read this; the clients stay behind it.
@MainActor
@Observable
public final class LibraryModel {
    public enum Phase: Equatable { case sample, loading, loaded, failed(String) }

    public private(set) var phase: Phase = .sample
    public var isLive: Bool { phase != .sample }

    /// Newest albums (Home "Recently added").
    public private(set) var recent: [AlbumItem] = Fixtures.albums([2, 3, 4, 5, 6])
    /// Librarian picks the library does not hold (Home "Missing from your library"). The first is the lead story.
    public private(set) var missing: [AlbumItem] = Fixtures.albums([7, 8, 9, 10, 11])
    /// The first page of the library alphabetically (Albums grid).
    public private(set) var albums: [AlbumItem] = Fixtures.albums([0, 1, 2, 3, 4, 5, 6, 13, 12, 11])
    public private(set) var artists: [ArtistItem] = LibraryModel.sampleArtists {
        didSet { rebuildArtistIndex() }
    }
    @ObservationIgnored private var artistsByLowercasedName: [String: ArtistItem] = Dictionary(
        LibraryModel.sampleArtists.map { ($0.name.lowercased(), $0) },
        uniquingKeysWith: { first, _ in first }
    )
    public private(set) var totalAlbumsText = "Library 4,812 albums"

    /// Songs of the album last opened.
    public private(set) var tracks: [TrackItem] = Fixtures.tracks
    public private(set) var tracksLoading = false
    /// Navidrome songs of the currently open owned album, kept so the Librarian's full tracklist can merge missing tracks beside them.
    @ObservationIgnored private var ownedAlbumSongs: [NavidromeSong] = [] {
        didSet { ownedAlbumSongsByID = Dictionary(ownedAlbumSongs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    }
    @ObservationIgnored private var ownedAlbumSongsByID: [String: NavidromeSong] = [:]
    @ObservationIgnored private var ownedAlbumQueueItems: [QueueItem] = [] {
        didSet { ownedAlbumQueueItemsByID = Dictionary(ownedAlbumQueueItems.map { ($0.songID, $0) }, uniquingKeysWith: { first, _ in first }) }
    }
    @ObservationIgnored private var ownedAlbumQueueItemsByID: [String: QueueItem] = [:]
    /// Albums of the artist last opened: owned ones from Navidrome, then picks by that artist.
    public private(set) var artistAlbums: [AlbumItem] = Fixtures.albums([12, 13, 11, 1, 0])
    public private(set) var artistOwnedCount = 3
    public private(set) var artistMissingCount = 2

    private func rebuildArtistIndex() {
        artistsByLowercasedName = Dictionary(artists.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The Gap radar: artists with albums missing from the library (sample data until live).
    public private(set) var gapRadar: [GapArtist] = LibraryModel.sampleGap
    public private(set) var gapLoading = false
    static var sampleGap: [GapArtist] {
        let sample = Fixtures.albums([12, 13, 11, 1, 0])
        return GapRadar.build(owned: sample.filter(\.owned), missing: sample.filter { !$0.owned })
    }
    /// Most artists the radar reads from Navidrome (one request each).
    static let gapArtistLimit = 12

    /// Why the Missing shelf is empty, when it is: no Librarian login, a failed read, or nothing to recommend.
    public private(set) var picksNote: String?

    private var allPicks: [AlbumItem] = []
    /// True while the picks are the ones the last library read fetched, so the first visit to Home does not fetch them again.
    private var picksAreFresh = false

    /// Set while the screens show a saved copy because the server could not be reached: when the copy was saved and why
    /// the server was not used. Cleared by the next good read.
    public private(set) var savedCopyDate: Date?
    public private(set) var savedCopyReason: String?
    @ObservationIgnored private var cache: PageCache?

    /// Home data as saved: what `apply` needs.
    struct HomeSnapshot: Codable {
        var newest: [NavidromeAlbum]; var first: [NavidromeAlbum]; var artists: [NavidromeArtist]
        var picks: [DashboardPick]; var picksNote: String?
    }

    /// The Songs table: sample rows until live, then pages of the whole library read from Navidrome.
    public private(set) var songs: [SongRow] = Fixtures.songs
    /// Raw Navidrome songs matching the loaded pages (dates and play counts preserved for Home rediscovery).
    public private(set) var allNavidromeSongs: [NavidromeSong] = []
    /// Random song pulls from `getRandomSongs` for Home's back-catalog section.
    public private(set) var randomSongs: [NavidromeSong] = []
    public private(set) var songsLoading = false
    public private(set) var songsHaveMore = false
    public private(set) var songsError: String?
    private var songsLoaded = false
    /// Server-side paths of the first Songs page (for the SMB path check only; never shown).
    public private(set) var songServerPaths: [String] = []
    static let songPage = 200

    public init() {}

    /// Points the saved pages at one server and user (nil: none are kept or read).
    func configureCache(scope: String?, root: URL = PageCache.defaultRoot, now: @escaping () -> Date = { .now }) {
        cache = scope.map { PageCache(root: root, scope: $0, now: now) }
    }

    /// Settings "Reset saved data": deletes the saved pages but keeps saving new ones.
    func resetSavedPages() { cache?.clear() }

    /// Sign-out: delete every saved page.
    func clearSavedPages() { cache?.clear(); cache = nil; savedCopyDate = nil; savedCopyReason = nil }

    /// Shows the saved Home data when there is some. Used when the connection failed before any read was tried.
    @discardableResult
    func showSavedCopy(reason: String) -> Bool {
        guard let hit = cache?.get("home", as: HomeSnapshot.self) else { return false }
        apply(hit.value)
        markSaved(hit.savedAt, reason: reason)
        return true
    }

    private func markSaved(_ date: Date, reason: String) {
        if savedCopyDate == nil || date < savedCopyDate! { savedCopyDate = date }
        savedCopyReason = reason
    }

    private func apply(_ h: HomeSnapshot) {
        apply(newest: h.newest, first: h.first, artists: h.artists, picks: h.picks, picksNote: h.picksNote)
    }

    /// Test hook: shows these songs on the album page without a server.
    func showTracks(_ songs: [TrackItem]) { ownedAlbumSongs = []; ownedAlbumQueueItems = []; tracks = songs }

    private static let sampleArtistIndex: [(String, Int)] = [
        ("Talk Talk", 3), ("Tangerine Dream", 2), ("Television", 1), ("Tindersticks", 4), ("Tony Allen", 3), ("Tortoise", 5),
        ("Toots & the Maytals", 2), ("Tom Waits", 9), ("Tricky", 3), ("Trentemøller", 2), ("T. Rex", 4), ("Throbbing Gristle", 1),
        ("The Tallest Man on Earth", 2), ("The The", 2), ("Thievery Corporation", 3), ("Tom Tom Club", 1), ("Tame Impala", 4),
        ("Tinariwen", 3), ("Todd Rundgren", 6), ("Tori Amos", 5), ("Toro y Moi", 3), ("Tune-Yards", 2), ("Talking Heads", 8),
        ("Tangerine", 1), ("Tori", 2), ("Tortoise II", 1), ("Trio", 2), ("Tuxedomoon", 3), ("Twin Shadow", 2), ("Tycho", 4),
        ("Tyondai Braxton", 1),
    ]

    static let sampleArtists: [ArtistItem] = sampleArtistIndex.enumerated().map {
        ArtistItem(id: $0.offset, name: $0.element.0, albumCount: $0.element.1)
    }

    // MARK: Loading

    /// Every album in the library (the home page holds only the first 120 by name and the newest 24, so a search over those
    /// missed most of the library). Empty until it has been read.
    public private(set) var allAlbums: [AlbumItem] = []
    /// The same list as Navidrome sent it (dates and play counts included), read once and shared with the Home figures.
    public private(set) var allNavidromeAlbums: [NavidromeAlbum] = []
    /// Lookup index for `allNavidromeAlbums`, built once in `setAllAlbums` so views never rebuild it per render.
    public private(set) var navidromeAlbumsByID: [String: NavidromeAlbum] = [:]
    /// What a search or the Albums tab covers: the whole library once read, else what the home page holds.
    public var searchableAlbums: [AlbumItem] { allAlbums.isEmpty ? albums + recent : allAlbums }

    /// Albums with no plays, by the rule Home's Never played count uses, so the tile's number equals the number listed.
    public var neverPlayedAlbums: [AlbumItem] {
        HomeDashboard.neverPlayedIndices(allNavidromeAlbums).map { Self.item(allNavidromeAlbums[$0], index: 1000 + $0) }
    }

    /// Sets the album list (`loadAllAlbums` reads it from the server; tests and previews pass it in).
    func setAllAlbums(_ list: [NavidromeAlbum]) {
        allNavidromeAlbums = list
        navidromeAlbumsByID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        allAlbums = list.enumerated().map { Self.item($0.element, index: 1000 + $0.offset) }
    }

    public func loadAllAlbums(navidrome: NavidromeClient?) async {
        guard isLive, let navidrome, let list = try? await navidrome.allAlbums() else { return }
        setAllAlbums(list)
    }

    /// Reads the home data. Picks are optional: without a Librarian login the library still shows.
    public func load(navidrome: NavidromeClient, librarian: LibrarianClient?) async {
        phase = .loading
        do {
            async let newest = navidrome.albumList(.newest, size: 24)
            async let first = navidrome.albumList(.alphabeticalByName, size: 120)
            async let artistList = navidrome.artists()
            let (n, f, a) = try await (newest, first, artistList)
            var picks: [DashboardPick] = []
            var note: String?
            if let librarian {
                do { picks = try await librarian.dashboardPicks(count: 12) }
                catch let e as DiscairError { note = "Recommendations are unavailable: " + e.summary }
                catch { note = "Recommendations are unavailable." }
            } else {
                note = "Add your Librarian login in Settings to see recommendations."
            }
            let snap = HomeSnapshot(newest: n, first: f, artists: a, picks: picks, picksNote: note)
            apply(snap)
            picksAreFresh = librarian != nil
            savedCopyDate = nil; savedCopyReason = nil
            cache?.put("home", snap)
        } catch let e as DiscairError {
            fallBack(e)
        } catch {
            fallBack(ErrorMapping.map(error))
        }
    }

    /// After a Get was imported: reads only the newest albums (`getAlbumList2` newest, the list Android refreshes) and replaces
    /// Recently Added. Nothing else is re-read; a failed read leaves the list as it was.
    public func reloadNewest(navidrome: NavidromeClient) async {
        guard isLive, phase == .loaded, let list = try? await navidrome.albumList(.newest, size: 24) else { return }
        recent = list.enumerated().map { Self.item($0.element, index: $0.offset) }
    }

    /// Today's picks rotate on every visit to Home: the server shuffles the week's Current tastes lists on each read, so a visit
    /// after the first asks again. A failed read leaves the picks on screen as they were. Gap Radar keeps its own set.
    public func reshufflePicks(librarian: LibrarianClient?) async {
        guard isLive, phase == .loaded, let librarian else { return }
        if picksAreFresh { picksAreFresh = false; return }
        guard let fresh = try? await librarian.dashboardPicks(count: 12) else { return }
        let owned = Set((recent + albums).map { Self.key($0.artist, $0.title) })
        let items = fresh.enumerated().map { Self.item($0.element, index: 5000 + $0.offset) }
            .filter { !owned.contains(Self.key($0.artist, $0.title)) }
        guard !items.isEmpty else { return }
        missing = items
        picksNote = nil
    }

    /// A failed read keeps the owner's library on screen from the saved copy when there is one. A refused login is not
    /// "offline", so it still fails (the Settings screen says what to do).
    func fallBackForTest(_ e: DiscairError) { fallBack(e) }

    private func fallBack(_ e: DiscairError) {
        if case .unauthorised = e { fail(e.summary); return }
        if !showSavedCopy(reason: e.summary) { fail(e.summary) }
    }

    private func fail(_ message: String) {
        recent = []; missing = []; albums = []; allAlbums = []; allNavidromeAlbums = []; navidromeAlbumsByID = [:]; artists = []; allPicks = []; picksNote = nil; gapRadar = []
        songs = []; allNavidromeSongs = []; randomSongs = []; songsLoaded = false; songsHaveMore = false; songsError = nil
        phase = .failed(message)
    }

    func apply(newest: [NavidromeAlbum], first: [NavidromeAlbum], artists a: [NavidromeArtist], picks: [DashboardPick], picksNote: String? = nil) {
        songs = []; allNavidromeSongs = []; randomSongs = []; songsLoaded = false; songsHaveMore = false; songsError = nil   // never show sample songs next to a live library
        recent = newest.enumerated().map { Self.item($0.element, index: $0.offset) }
        albums = first.enumerated().map { Self.item($0.element, index: 1000 + $0.offset) }
        artists = a.enumerated().map { ArtistItem(id: $0.offset, remoteID: $0.element.id, name: $0.element.name, albumCount: $0.element.albumCount ?? 0, musicBrainzID: $0.element.musicBrainzId) }
        let owned = Set((newest + first).map { Self.key($0.artist ?? "", $0.name) })
        allPicks = picks.enumerated().map { Self.item($0.element, index: 5000 + $0.offset) }
            .filter { !owned.contains(Self.key($0.artist, $0.title)) }
        missing = allPicks
        self.picksNote = !missing.isEmpty ? nil : (picksNote ?? "The Librarian has no recommendations for you right now.")
        totalAlbumsText = "Library \(a.reduce(0) { $0 + ($1.albumCount ?? 0) }.formatted()) albums"
        phase = .loaded
    }

    /// Songs for an album. A live album reads Librarian's fast local detail first (falling back to Navidrome) and merges
    /// any full tracklist the Librarian streams so missing songs of a partly owned album still appear.
    public func loadTracks(for album: AlbumItem, navidrome: NavidromeClient?, librarian: LibrarianClient? = nil, related: RelatedModel? = nil) async {
        guard isLive else { tracks = Fixtures.tracks; return }
        if album.owned, let librarian {
            tracksLoading = true
            let keys = album.albumPageKeys ?? LibrarianClient.albumRouteKeys(artist: album.artist, album: album.title)
            if let detail = try? await librarian.libraryAlbumDetail(keys: keys, id: album.remoteID),
               let listed = detail.sections.tracks?.items {
                let items = listed.compactMap {
                    PlayerModel.item($0, fallbackAlbum: album.title, fallbackArtist: album.artist, fallbackAlbumID: album.remoteID)
                }
                if !items.isEmpty {
                    ownedAlbumSongs = []
                    ownedAlbumQueueItems = items
                    tracks = (related?.tracks.isEmpty == false) ? Self.mergeTracks(owned: items, listed: related!.tracks) : Self.tracks(items)
                    tracksLoading = false
                    return
                }
            }
            tracksLoading = false
        }
        if let id = album.remoteID, let navidrome {
            tracksLoading = true
            defer { tracksLoading = false }
            if let detail = try? await navidrome.album(id: id) {
                ownedAlbumSongs = detail.songs
                ownedAlbumQueueItems = []
                cache?.put("album-\(id)", detail.songs)
                tracks = (related?.tracks.isEmpty == false) ? Self.mergeTracks(owned: detail.songs, listed: related!.tracks) : Self.tracks(detail.songs)
                return
            }
            if let hit = cache?.get("album-\(id)", as: [NavidromeSong].self) {
                ownedAlbumSongs = hit.value
                ownedAlbumQueueItems = []
                tracks = (related?.tracks.isEmpty == false) ? Self.mergeTracks(owned: hit.value, listed: related!.tracks) : Self.tracks(hit.value)
                markSaved(hit.savedAt, reason: "The server did not answer.")
                return
            }
            ownedAlbumSongs = []
            ownedAlbumQueueItems = []
            tracks = []
        } else {
            ownedAlbumSongs = []
            ownedAlbumQueueItems = []
            tracks = album.suggestedTracks.enumerated().map {
                TrackItem(id: $0.offset, title: $0.element, duration: "", format: "", owned: false, playing: false)
            }
            // A pick (or a similar album) with no suggested songs: the server lists the album's songs from public sources.
            if let related, !related.tracks.isEmpty {
                showRelatedTracks(related.tracks)
            } else if related == nil, tracks.isEmpty, let librarian {
                let year: Int? = album.year > 0 ? album.year : nil
                let listed = (try? await librarian.albumPage(artist: album.artist, album: album.title, year: year, mbid: album.releaseGroupMBID, keys: album.albumPageKeys))?.tracks ?? []
                showRelatedTracks(listed)
            }
        }
    }

    public func showRelatedTracks(_ listed: [RelatedTrack]) {
        guard !listed.isEmpty else { return }
        tracks = listed.enumerated().map {
            TrackItem(id: $0.offset, title: $0.element.title, duration: Self.clock($0.element.durationSeconds), format: "", owned: false, playing: false, trackNumber: $0.element.number, artist: $0.element.artist)
        }
    }

    /// Resolves an owned album track to its loaded Navidrome song (nil for missing or sample tracks).
    public func ownedSong(for track: TrackItem) -> NavidromeSong? {
        guard track.owned, let id = track.songID else { return nil }
        return ownedAlbumSongsByID[id]
    }

    /// Resolves an owned album track to a playable `QueueItem` (Librarian-loaded first, then Navidrome fallback).
    public func queueItem(for track: TrackItem) -> QueueItem? {
        guard track.owned, let id = track.songID else { return nil }
        if let item = ownedAlbumQueueItemsByID[id] { return item }
        return ownedAlbumSongsByID[id].map(PlayerModel.item)
    }

    public func clearArtistAlbums() {
        guard isLive else { return }
        artistAlbums = []
        artistOwnedCount = 0
        artistMissingCount = 0
    }

    func setOwnedAlbumSongsForTesting(_ songs: [NavidromeSong]) { ownedAlbumSongs = songs; ownedAlbumQueueItems = [] }
    func setLiveForTesting() { phase = .loaded }

    /// Merges the Librarian's full tracklist with the owned songs currently loaded for an album.
    /// Preserves each owned song's Navidrome ID and quality while exposing missing songs as not owned.
    public func mergeRelatedTracks(_ listed: [RelatedTrack]) {
        guard !listed.isEmpty else { return }
        if !ownedAlbumQueueItems.isEmpty {
            tracks = Self.mergeTracks(owned: ownedAlbumQueueItems, listed: listed)
            return
        }
        guard !ownedAlbumSongs.isEmpty else {
            if tracks.isEmpty { showRelatedTracks(listed) }
            return
        }
        tracks = Self.mergeTracks(owned: ownedAlbumSongs, listed: listed)
    }

    static func tracks(_ items: [QueueItem]) -> [TrackItem] {
        items.enumerated().map {
            TrackItem(id: $0.offset, title: $0.element.title, duration: clock(Int($0.element.duration)),
                      format: $0.element.quality ?? "", owned: true, playing: false,
                      songID: $0.element.songID, trackNumber: $0.element.track, artist: $0.element.artist)
        }
    }

    static func mergeTracks(owned items: [QueueItem], listed: [RelatedTrack]) -> [TrackItem] {
        guard !listed.isEmpty else { return tracks(items) }
        guard !items.isEmpty else {
            return listed.enumerated().map {
                TrackItem(id: $0.offset, title: $0.element.title, duration: clock($0.element.durationSeconds), format: "", owned: false, playing: false, trackNumber: $0.element.number, artist: $0.element.artist)
            }
        }
        var unmatched = items
        var matched: [Int: QueueItem] = [:]
        for (i, t) in listed.enumerated() {
            let key = LibrarySearch.fold(t.title)
            if !key.isEmpty, let idx = unmatched.firstIndex(where: { LibrarySearch.fold($0.title) == key }) {
                matched[i] = unmatched.remove(at: idx)
            }
        }
        for (i, t) in listed.enumerated() where matched[i] == nil {
            guard let num = t.number, let dur = t.durationSeconds, dur > 0 else { continue }
            if let idx = unmatched.firstIndex(where: { s in
                s.track == num && s.duration > 0 && abs(Int(s.duration) - dur) <= 3
            }) {
                matched[i] = unmatched.remove(at: idx)
            }
        }
        for (i, t) in listed.enumerated() where matched[i] == nil && t.owned == true {
            guard let num = t.number else { continue }
            if let idx = unmatched.firstIndex(where: { $0.track == num }) {
                matched[i] = unmatched.remove(at: idx)
            }
        }
        var out: [TrackItem] = listed.enumerated().map { i, t in
            if let s = matched[i] {
                return TrackItem(id: i, title: s.title, duration: clock(Int(s.duration)), format: s.quality ?? "",
                                 owned: true, playing: false, songID: s.songID, trackNumber: s.track ?? t.number, artist: individualTrackArtist(s.artist) ?? t.artist)
            }
            return TrackItem(id: i, title: t.title, duration: clock(t.durationSeconds), format: "", owned: false, playing: false, songID: nil, trackNumber: t.number, artist: t.artist)
        }
        for s in unmatched {
            out.append(TrackItem(id: out.count, title: s.title, duration: clock(Int(s.duration)), format: s.quality ?? "",
                                 owned: true, playing: false, songID: s.songID, trackNumber: s.track, artist: s.artist))
        }
        return out
    }

    /// Pure merge of Navidrome owned songs with the Librarian's album tracklist (tested).
    static func mergeTracks(owned songs: [NavidromeSong], listed: [RelatedTrack]) -> [TrackItem] {
        guard !listed.isEmpty else { return tracks(songs) }
        guard !songs.isEmpty else {
            return listed.enumerated().map {
                TrackItem(id: $0.offset, title: $0.element.title, duration: clock($0.element.durationSeconds), format: "", owned: false, playing: false, trackNumber: $0.element.number, artist: $0.element.artist)
            }
        }
        var unmatched = songs
        var matched: [Int: NavidromeSong] = [:]
        // Pass 1: exact normalized title match.
        for (i, t) in listed.enumerated() {
            let key = LibrarySearch.fold(t.title)
            if !key.isEmpty, let idx = unmatched.firstIndex(where: { LibrarySearch.fold($0.title) == key }) {
                matched[i] = unmatched.remove(at: idx)
            }
        }
        // Pass 2: same track number and duration within 3 seconds (remasters/renamed tracks).
        for (i, t) in listed.enumerated() where matched[i] == nil {
            guard let num = t.number, let dur = t.durationSeconds, dur > 0 else { continue }
            if let idx = unmatched.firstIndex(where: { s in
                s.track == num && (s.duration ?? 0) > 0 && abs((s.duration ?? 0) - dur) <= 3
            }) {
                matched[i] = unmatched.remove(at: idx)
            }
        }
        // Pass 3: server marked track owned with matching track number.
        for (i, t) in listed.enumerated() where matched[i] == nil && t.owned == true {
            guard let num = t.number else { continue }
            if let idx = unmatched.firstIndex(where: { $0.track == num }) {
                matched[i] = unmatched.remove(at: idx)
            }
        }
        var out: [TrackItem] = listed.enumerated().map { i, t in
            if let s = matched[i] {
                return TrackItem(id: i, title: s.title, duration: clock(s.duration), format: quality(s), owned: true, playing: false, songID: s.id, trackNumber: s.track ?? t.number, artist: individualTrackArtist(s.artist) ?? t.artist)
            }
            return TrackItem(id: i, title: t.title, duration: clock(t.durationSeconds), format: "", owned: false, playing: false, songID: nil, trackNumber: t.number, artist: t.artist)
        }
        for s in unmatched {
            out.append(TrackItem(id: out.count, title: s.title, duration: clock(s.duration), format: quality(s), owned: true, playing: false, songID: s.id, trackNumber: s.track, artist: s.artist))
        }
        return out
    }

    /// Albums for an artist: the ones in the library (Librarian fast local detail first, falling back to Navidrome),
    /// then picks by the same artist (dashed, with Get).
    public func loadArtist(_ artist: ArtistItem, navidrome: NavidromeClient?, librarian: LibrarianClient? = nil) async {
        guard isLive else {
            artistAlbums = Fixtures.albums([12, 13, 11, 1, 0]); artistOwnedCount = 3; artistMissingCount = 2; return
        }
        var owned: [AlbumItem]?
        if let librarian {
            let key = artist.artistKey ?? LibrarianClient.artistRouteKey(artist.name)
            if let detail = try? await librarian.libraryArtistDetail(key: key, id: artist.remoteID),
               let section = detail.sections.ownedAlbums, section.available {
                owned = section.items.enumerated().map {
                    LibraryBrowse.artistAlbum($0.element, artist: artist.name, index: 2000 + $0.offset)
                }.sorted { $0.year < $1.year }
            }
        }
        if owned == nil, let id = artist.remoteID, let navidrome {
            var albums: [NavidromeAlbum]?
            if let detail = try? await navidrome.artist(id: id) { albums = detail.albums; cache?.put("artist-\(id)", detail.albums) }
            else if let hit = cache?.get("artist-\(id)", as: [NavidromeAlbum].self) {
                albums = hit.value; markSaved(hit.savedAt, reason: "The server did not answer.")
            }
            owned = (albums ?? []).enumerated().map { Self.item($0.element, index: 2000 + $0.offset) }
                .sorted { $0.year < $1.year }
        }
        let ownedList = owned ?? []
        let missingByArtist = allPicks.filter { $0.artist.caseInsensitiveCompare(artist.name) == .orderedSame }
        artistAlbums = ownedList + missingByArtist
        artistOwnedCount = ownedList.count
        artistMissingCount = missingByArtist.count
    }

    /// Reads the Gap radar: for each artist the Librarian has picks of that the library also holds, the artist's
    /// albums from Navidrome (or the saved copy). Safe to call from `.task`.
    public func loadGapRadar(navidrome: NavidromeClient?) async {
        guard isLive, !gapLoading else { return }
        gapLoading = true
        defer { gapLoading = false }
        var owned = albums + recent
        let names = allPicks.reduce(into: [String]()) { acc, p in
            if !acc.contains(where: { $0.caseInsensitiveCompare(p.artist) == .orderedSame }) { acc.append(p.artist) }
        }
        for name in names.prefix(Self.gapArtistLimit) {
            guard let id = artist(named: name)?.remoteID, let navidrome else { continue }
            var list: [NavidromeAlbum]?
            if let detail = try? await navidrome.artist(id: id) { list = detail.albums; cache?.put("artist-\(id)", detail.albums) }
            else if let hit = cache?.get("artist-\(id)", as: [NavidromeAlbum].self) { list = hit.value }
            owned += (list ?? []).enumerated().map { Self.item($0.element, index: 3000 + $0.offset) }
        }
        gapRadar = GapRadar.build(owned: owned, missing: allPicks)
    }

    /// Other albums by the same artist among those already loaded.
    public func more(by album: AlbumItem) -> [AlbumItem] {
        guard !isVariousArtists(album.artist) else { return [] }
        guard isLive else { return Fixtures.albums([1, 13, 11]) }
        var matches: [AlbumItem] = []
        var titles: Set<String> = []
        for collection in [albums, recent] {
            for candidate in collection where candidate.artist == album.artist && candidate.id != album.id && candidate.title != album.title {
                if titles.insert(candidate.title).inserted {
                    matches.append(candidate)
                    if matches.count == 5 { return matches }
                }
            }
        }
        return matches
    }

    public func artist(named name: String) -> ArtistItem? {
        artistsByLowercasedName[name.lowercased()]
    }

    // MARK: Mapping (pure, tested)

    static func key(_ artist: String, _ title: String) -> String { "\(artist.lowercased())|\(title.lowercased())" }

    /// A stable colour per title, so placeholder covers do not change between launches.
    nonisolated static func hue(for text: String) -> Double {
        var h: UInt32 = 5381
        for b in text.lowercased().utf8 { h = (h &* 33) &+ UInt32(b) }
        return Double(h % 360)
    }

    static func item(_ a: NavidromeAlbum, index: Int) -> AlbumItem {
        AlbumItem(id: index, title: a.name, artist: a.artist ?? "Unknown artist", year: a.year ?? 0, genre: a.genre ?? "",
                  format: "", owned: true, hue: hue(for: a.name), remoteID: a.id, coverArt: a.coverArt,
                  artistRemoteID: a.artistId, songCount: a.songCount, durationSeconds: a.duration)
    }

    static func item(_ p: DashboardPick, index: Int) -> AlbumItem {
        AlbumItem(id: index, title: p.album, artist: p.artist, year: 0, genre: p.genres?.first ?? "", format: "", owned: false,
                  hue: hue(for: p.album), reason: p.reason, reasonLine: p.reasonLine, suggestedTracks: p.suggestedTracks ?? [],
                  releaseGroupMBID: p.releaseGroupMBID)
    }

    /// Reads the first page of songs, or the next one. Safe to call from `.task`; a loaded first page is not re-read.
    public func loadSongs(navidrome: NavidromeClient?, more: Bool = false) async {
        guard isLive, let navidrome, !songsLoading else { return }
        if !more && songsLoaded { return }
        songsLoading = true; songsError = nil
        defer { songsLoading = false }
        do {
            let offset = more ? songs.count : 0
            let page = try await navidrome.songs(offset: offset, count: Self.songPage)
            let rows = page.enumerated().map { Self.row($0.element, id: offset + $0.offset) }
            songs = more ? songs + rows : rows
            allNavidromeSongs = more ? allNavidromeSongs + page : page
            songsHaveMore = page.count == Self.songPage
            songsLoaded = true
            if !more { songServerPaths = page.compactMap(\.path); cache?.put("songs-first", page) }
        } catch {
            let e = (error as? DiscairError) ?? ErrorMapping.map(error)
            if !more, let hit = cache?.get("songs-first", as: [NavidromeSong].self) {
                songs = hit.value.enumerated().map { Self.row($0.element, id: $0.offset) }
                allNavidromeSongs = hit.value
                songsHaveMore = false; songsLoaded = false      // the next visit tries the server again
                markSaved(hit.savedAt, reason: e.summary)
            } else { songsError = (error as? DiscairError).map(AcquisitionModel.text) ?? e.summary }
        }
    }

    /// Reads the whole library: the first page as before (so the saved copy and the offline fallback still work), then
    /// 500-song pages, four requests at a time, appended in order as each group arrives. Stops at the first short page.
    /// An error keeps what is loaded and leaves `songsHaveMore` true, so "Load more songs" / "Try again" continue it.
    public func loadAllSongs(navidrome: NavidromeClient?) async {
        guard isLive, let navidrome else { return }
        if !songsLoaded { await loadSongs(navidrome: navidrome) }
        guard songsLoaded, songsHaveMore, !songsLoading else { return }
        songsLoading = true; songsError = nil
        defer { songsLoading = false }
        let size = Self.bulkPage, width = Self.bulkWidth
        do {
            while songsHaveMore {
                let start = songs.count
                let pages = try await withThrowingTaskGroup(of: (Int, [NavidromeSong]).self) { group in
                    for i in 0..<width { group.addTask { (i, try await navidrome.songs(offset: start + i * size, count: size)) } }
                    var out: [Int: [NavidromeSong]] = [:]
                    for try await (i, page) in group { out[i] = page }
                    return out
                }
                var added: [SongRow] = []
                var addedRaw: [NavidromeSong] = []
                var ended = false
                for i in 0..<width {
                    let page = pages[i] ?? []
                    added += page.enumerated().map { Self.row($0.element, id: start + i * size + $0.offset) }
                    addedRaw += page
                    songServerPaths += page.compactMap(\.path)
                    if page.count < size { ended = true; break }
                }
                songs += added
                allNavidromeSongs += addedRaw
                if ended || added.isEmpty { songsHaveMore = false }
            }
        } catch {
            let e = (error as? DiscairError) ?? ErrorMapping.map(error)
            songsError = (error as? DiscairError).map(AcquisitionModel.text) ?? e.summary
        }
    }
    static let bulkPage = 500
    static let bulkWidth = 4

    /// Test hook: shows these song rows without a server.
    func showSongs(_ rows: [SongRow], more: Bool = false) { songs = rows; songsHaveMore = more; songsLoaded = true }

    /// Sets random song pulls for Home's back-catalog section.
    func setRandomSongs(_ list: [NavidromeSong]) { randomSongs = list }

    /// Sets raw Navidrome songs (used by tests and previews).
    func setAllNavidromeSongs(_ list: [NavidromeSong]) { allNavidromeSongs = list }

    static func row(_ s: NavidromeSong, id: Int) -> SongRow {
        let album = AlbumItem(id: id, title: s.album ?? "", artist: s.artist ?? "Unknown artist", year: s.year ?? 0, genre: s.genre ?? "",
                              format: "", owned: true, hue: hue(for: s.album ?? s.title), remoteID: s.albumId, coverArt: s.coverArt ?? "")
        return SongRow(id: id, album: 0, title: s.title, artist: s.artist ?? "Unknown artist", genre: s.genre ?? "",
                       format: rowFormat(s), bitrate: s.bitRate.map { "\($0) kb" } ?? "", lastPlayed: shortDate(s.played),
                       added: shortDate(s.created), year: s.year ?? 0, plays: s.playCount ?? 0, remoteID: s.id, cover: album,
                       suffix: s.suffix, seconds: Double(s.duration ?? 0), track: s.track, disc: s.discNumber, path: s.path,
                       rating: min(max(s.userRating ?? 0, 0), 5), bitrateKbps: s.bitRate ?? 0,
                       addedAt: date(s.created), playedAt: date(s.played), hasMBID: !(s.musicBrainzId ?? "").isEmpty)
    }

    /// An ISO time as a date; nil when absent or Navidrome's "never" (year 0001).
    static func date(_ iso: String?) -> Date? {
        guard let iso, !iso.hasPrefix("0001") else { return nil }
        return isoDate(iso)
    }

    /// One formatter pair for every row: making them per row cost seconds on a 12,000-song library.
    private static let isoFractional: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    private static let isoPlain = ISO8601DateFormatter()
    static func isoDate(_ iso: String) -> Date? { isoFractional.date(from: iso) ?? isoPlain.date(from: iso) }

    /// "FLAC 16/44" when the bit depth and sample rate are known, else the short form ("MP3 320").
    static func rowFormat(_ s: NavidromeSong) -> String {
        let base = quality(s)
        guard let depth = s.bitDepth, depth > 0, let rate = s.samplingRate, rate > 0 else { return base }
        return "\((s.suffix ?? "").uppercased()) \(depth)/\(rate / 1000)"   // 44100 reads 44, as in the mockup
    }

    /// "Today", "Yesterday", else "Oct 30" (with the year when it is not this year); empty when unknown.
    static func shortDate(_ iso: String?, now: Date = .now) -> String {
        guard let iso, !iso.hasPrefix("0001") else { return "" }
        guard let d = isoDate(iso) else { return "" }
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: now) { return "Today" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) { return "Yesterday" }
        return cal.isDate(d, equalTo: now, toGranularity: .year) ? d.formatted(.dateTime.month(.abbreviated).day()) : d.formatted(.dateTime.month(.abbreviated).year())
    }

    static func tracks(_ songs: [NavidromeSong]) -> [TrackItem] {
        songs.enumerated().map { i, s in
            TrackItem(id: i, title: s.title, duration: clock(s.duration), format: quality(s), owned: true, playing: false, songID: s.id, trackNumber: s.track, artist: s.artist)
        }
    }

    static func clock(_ seconds: Int?) -> String {
        guard let seconds, seconds >= 0 else { return "" }
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }

    /// "FLAC" for lossless, "MP3 320" for lossy (the bit depth and sample rate are not in the Subsonic song).
    static func quality(_ s: NavidromeSong) -> String {
        let fmt = (s.suffix ?? "").uppercased()
        let lossless: Set<String> = ["FLAC", "ALAC", "WAV", "AIFF", "APE", "WV"]
        if fmt.isEmpty { return "" }
        if lossless.contains(fmt) { return fmt }
        return s.bitRate.map { "\(fmt) \($0)" } ?? fmt
    }
}

func isVariousArtists(_ name: String) -> Bool {
    switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "various artists", "various", "va", "v/a", "v.a.": true
    default: false
    }
}

func individualTrackArtist(_ artist: String?) -> String? {
    guard let name = artist?.trimmingCharacters(in: .whitespacesAndNewlines),
          !name.isEmpty, !isVariousArtists(name) else { return nil }
    return name
}
