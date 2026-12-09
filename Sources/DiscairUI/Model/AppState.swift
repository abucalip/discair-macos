import DiscairAudio
import DiscairCore
import DiscairLibrarian
import DiscairNavidrome
import Observation
import SwiftUI

/// The six screens every theme must provide (contract section 9, M3 mockups).
public enum Screen: String, CaseIterable, Sendable {
    case home, album, nowPlaying, queue, library, artist, genre
    /// Profiles, logins and the connection (M5; no mockup exists, each theme draws it in its own language).
    case settings
    /// The Albums grid on its own (the queue screen shows the same grid under the Up Next inspector).
    case albums
    /// The job list: progress, retry, next source, dismiss (M5 slice 2b; no mockup, each theme draws it).
    case downloads
    /// Discover lists: For you, Classics, New releases, Saved (M5 slice 3a; no mockup).
    case discover
    /// The 10-band equalizer (M5 slice 5; no mockup, each theme draws it).
    case equalizer
    /// Artists with albums missing from the library, on a year axis (M6 slice 7; contract section 6.4).
    case mixes
    case gapRadar
    /// The connection graph around an artist (Server V2 Phase 7 client gate; mockup `docs/design/macos-graph/index.html`).
    case connections
    /// A map of the places recordings were made, with stated coordinates only (Server V2 Phase 7 client gate; mockup `docs/design/macos-graph/index.html`).
    case atlas
    /// One artist's albums and events by stated date (Server V2 Phase 7 client gate).
    case timeline
    /// Rule-built playlists, saved to Navidrome (M6 slice 8; contract section 6.7).
    case smartPlaylists
    case radioGems
    /// Days and a heatmap of when songs were last played (M6 slice 9; contract section 6.6).
    case history
    /// Server V2 Phase 3 insight cards, one section per lens (client gate; the mockups are `docs/design/macos-insights/mockups.html`).
    case insights
    /// The A-Z list of artists (the Artists tab). `.artist` is one artist's page.
    case artists
    /// Albums added to the library most recently (the Recently Added tab).
    case recent
    /// Internet radio: the station list and the On Air panel (macOS stage 2, S2-1; mockup A2).
    case stations
}

/// What a theme may ask the app to do. Themes call these; they never reach the network or the audio engine.
/// Get, Save and Not for me always exist as actions so every theme can show them with text labels.
@MainActor
public protocol DiscairActions: AnyObject {
    func play(album: AlbumItem)
    func get(album: AlbumItem)
    func getSong(album: AlbumItem, title: String, trackNumber: Int?)
    func save(album: AlbumItem)
    func notForMe(album: AlbumItem)
    func resume()
}

/// Do-nothing actions used by previews, screenshot tests and until the real engine lands (M5).
@MainActor
public final class NoopActions: DiscairActions {
    public init() {}
    public func play(album: AlbumItem) {}
    public func get(album: AlbumItem) {}
    public func getSong(album: AlbumItem, title: String, trackNumber: Int?) {}
    public func save(album: AlbumItem) {}
    public func notForMe(album: AlbumItem) {}
    public func resume() {}
}

/// Everything a theme reads. Themes own layout; this owns state.
@MainActor
@Observable
public final class AppState {
    public var themeID: ThemeID
    /// Day or Night and the accent colour (Settings > Appearance).
    public let appearance: AppearanceModel
    public var screen: Screen {
        didSet {
            // Now Playing remembers where it was opened from, so its chevron goes back there.
            if screen == .nowPlaying && oldValue != .nowPlaying { nowPlayingReturn = oldValue }
            // The station list and live titles are polled only while their page is open (request budget, S2.5).
            if (screen == .stations) != (oldValue == .stations) { stations.setPageVisible(screen == .stations) }
            // The Heard list is read on opening the Radio page (S2.5); no timer.
            if screen == .stations && oldValue != .stations { Task { await loadHeard() } }
        }
    }
    /// The screen the chevron on Now Playing returns to.
    public let albumCredits = AlbumCreditsModel()
    public private(set) var nowPlayingReturn: Screen = .home
    public var selectedAlbum: AlbumItem = Fixtures.albums[0]
    /// The live connection and logins. `nil` in previews and screenshot tests, which show the sample label.
    public let session: SessionModel?
    public var connectionLabel: String { session?.label ?? "Home network · http (local)" }
    public var connectionIsGood: Bool { session?.isGood ?? true }
    public let actions: DiscairActions
    /// Get, Save, Not for me and the job list. Live only once a session connects.
    public let acquisition: AcquisitionModel
    public let discovery = DiscoveryModel()
    let playlistInbox = PlaylistInboxModel()
    let radioMix = RadioMixModel()
    let radioExplore: RadioExploreModel
    /// Internet radio stations, their live titles and the tag filter.
    public let stations: StationsModel
    /// What Download sent for each heard song, shared by every place the live song is shown (S2-3 item 2).
    public let radioDownloads = RadioDownloads()
    let playlists: PlaylistsModel
    /// Settings › Radio: scrobbling, the app address and the logo overrides (S2-4 item 3).
    public let radioSettings = RadioSettingsModel()
    /// Settings › Worker: read-only background worker diagnostics (`/api/diagnostics/runtime`).
    public let workerDiagnostics = WorkerDiagnosticsModel()
    /// Settings › Blocklist and the album menu's More like this, Less like this and Block genre (Star Operation S2c).
    public let blocklist = BlocklistModel()
    /// Station logos, fetched once per station and size (S2.5).
    public let stationLogos: StationLogoStore
    /// The ⌘K command palette.
    public let palette = PaletteModel()
    public let lyrics = LyricsModel()
    /// Facts about the playing song, album and artist for the player bar, and the two switches that show them.
    public let facts = FactsModel()
    public let barOptions: PlayerBarOptions
    /// Playback: the queue, the audio engine and the controls.
    public let player: PlayerModel
    /// Saved skip events; nil without a session (previews and tests).
    @ObservationIgnored private var feedback: FeedbackOutbox?
    private let systemMedia: AnyObject?
    /// Sample data until a session connects, then the owner's library.
    public let library = LibraryModel()
    let libraryBrowse = LibraryBrowse()
    /// The figures behind the Cupertino Home (redesign M5). Rebuilt by `refreshHomeDashboard()`; never read from the network.
    public private(set) var homeDashboard = HomeDashboard.notLoaded
    /// Precomputed state for the five Home library-rediscovery modules. Built off the main thread alongside `homeDashboard`.
    internal private(set) var homeRediscovery = HomeRediscovery.Snapshot.empty
    /// What the server reports it can do (graph coverage, ListenBrainz), read once per connection for Home's Server activity.
    public private(set) var serverCapabilities: ServerCapabilities?
    /// The feeds behind Home's arrivals, activity and handoff notice. Each is nil or empty until the server answers, and stays so
    /// when a route is not served yet (D2, D3): a missing answer is "not available", never a zero.
    public private(set) var radioPlays: [RadioPlay] = []
    public internal(set) var fadedFavorites: [FadedFavoriteItem] = []
    public private(set) var popularityStatus: JobStatus?
    public private(set) var insightsJobStatus: JobStatus?
    public private(set) var phoneQueue: NavidromePlayQueue?
    @ObservationIgnored private var homeBuildCount = 0
    @ObservationIgnored private var backCatalogSongSeed = 0
    @ObservationIgnored private var crateDiggerSeed = 0
    @ObservationIgnored private var songRerollCount = 0
    @ObservationIgnored private var crateRerollCount = 0
    @ObservationIgnored private let homeDefaults: UserDefaults
    private static let neverPlayedKey = "discair.home.neverPlayedReadings"
    public let smart = SmartPlaylistModel()
    /// Saved queues and Radio from this (M6 slice 12).
    public let savedQueues: SavedQueueStore
    public let radio: RadioModel
    public let spread = AlbumSpreadModel()
    /// Similar artists and albums from the Librarian, for the album and artist pages.
    public let related = RelatedModel()
    public let insights = InsightsModel()
    /// "Your taste" cards inside Insights; refreshed once per launch from the connected session.
    public let taste = TasteModel()
    /// Settings > ListenBrainz: the server-side account taste and popularity read.
    public let listenBrainz = ListenBrainzModel()
    public let graph = GraphExplorerModel()
    /// The connected-services screen's model and edit state (redesign M9); `refreshServices()` fills it.
    public let services: ServicesController
    /// The Cupertino Settings tab. "Fix <service>" and "Open Services" set it from other screens.
    public var settingsTab: SettingsTab = .services
    public let atlas = AtlasModel()
    public let timeline = TimelineModel()
    public let artwork: ArtworkStore
    /// The optional on-disk copy of played songs and covers (off by default; Settings).
    public let cache: CacheModel
    /// The optional SMB mount of the music folder (Settings; off by default).
    public let share: ShareModel
    public var selectedArtist: ArtistItem = ArtistItem(id: 0, name: "Talk Talk", albumCount: 5) {
        didSet { selectedArtistOwnership = nil }
    }
    private var selectedArtistOwnership: Bool?
    private(set) var selectedGenre: LibraryGenre?
    private(set) var genreModel: GenreModel?
    /// Cupertino's Up Next inspector. It sits over whatever screen is showing, so opening it never changes the screen.
    public var queueOpen = false
    /// The Library page's tab, and the text in its search field (it stays when the tab changes).
    public var libraryTab: LibraryTab = .overview
    public var librarySearch = ""
    /// A genre or decade a taste card asked the Songs tab to show (slice 7); the owner clears it with the chip on the tab.
    public var tasteFilter: TasteAction?
    /// Home's Never played tile asked the Albums tab to show only albums with no plays; the chip on the tab clears it.
    public var neverPlayedOnly = false
    /// The song to mark on the album page after a Library search result opened it (matched by title).
    public var highlightedSong: String?
    /// The Discover group of the Cupertino sidebar is folded or open.
    public var discoverOpen = true
    public var sidebarCompact = false

    public init(themeID: ThemeID = .cupertino, screen: Screen = .home, actions: DiscairActions? = nil, session: SessionModel? = nil, output: AudioOutput? = nil) {
        // Previews and screenshot tests get their own throwaway settings, so they never read or write the real ones.
        let defaults = session == nil ? (UserDefaults(suiteName: "discair-preview-\(UUID().uuidString)") ?? .standard) : UserDefaults.standard
        let acquisition = AcquisitionModel(defaults: defaults)
        self.acquisition = acquisition
        self.playlists = PlaylistsModel(defaults: defaults)
        self.stations = StationsModel(defaults: defaults)
        self.radioExplore = RadioExploreModel(stations: stations)
        self.homeDefaults = defaults
        self.appearance = AppearanceModel(defaults: defaults)
        self.services = ServicesController(defaults: defaults)
        self.session = session
        self.themeID = themeID
        self.screen = screen
        // Previews and tests keep their cache in a throwaway folder, so they never touch the real one.
        let media = MediaCache(root: session == nil ? FileManager.default.temporaryDirectory.appending(path: "discair-preview-media-\(UUID().uuidString)") : MediaCache.defaultRoot)
        self.cache = CacheModel(media: media, defaults: defaults)
        // Previews and tests never touch the Keychain or mount anything.
        self.share = session == nil ? ShareModel(defaults: defaults, secrets: InMemorySecretStore(), mounter: NoMounter()) : ShareModel(defaults: defaults, secrets: session?.secrets ?? InMemorySecretStore())
        self.artwork = ArtworkStore(media: media)
        self.stationLogos = StationLogoStore(media: media)
        self.barOptions = PlayerBarOptions(defaults: defaults)
        let player = PlayerModel(output: output ?? EngineOutput(), fetcher: CachingFetcher(cache: media), defaults: defaults)
        self.player = player
        if session != nil { player.observeSystemSleep() }   // the running app only: nothing is tried while the Mac sleeps
        self.savedQueues = SavedQueueStore(defaults: defaults)
        self.radio = RadioModel(defaults: defaults)
        self.systemMedia = session != nil ? SystemMedia(player, artwork: artwork, widget: WidgetPublisher(), logos: stationLogos) : nil   // media keys only in the running app
        if let actions { self.actions = actions }
        else if session != nil {
            let live = AcquisitionActions(acquisition)
            self.actions = live
            live.onPlay = { [weak self] album in self?.playAlbum(album) }
            live.onResume = { [weak self] in self?.player.togglePlayPause() }
            let notifier = SystemGetNotifier()
            notifier.onOpen = { [weak self] in self?.screen = .downloads }
            acquisition.notifier = notifier
        } else { self.actions = NoopActions() }
        // Skip events wait in a file until the Librarian takes them. Previews and tests have no session, so they record none.
        if let session {
            let outbox = FeedbackOutbox(fileURL: FeedbackOutbox.defaultURL, send: { [weak session] events in
                guard let librarian = await MainActor.run(body: { session?.librarian }) else { throw FeedbackUnavailable() }
                return try await librarian.reportFeedback(events)
            })
            player.configureFeedback(outbox)
            insights.configureFeedback(outbox)
            feedback = outbox
        }
        player.onUpNextLow = { [weak self] in if self?.radio.autoplay == true { self?.startRadio() } }
        player.waveformFetch = { [weak session] songID in
            guard let librarian = await MainActor.run(body: { session?.librarian }) else { return .unavailable }
            return (try? await librarian.songPeaks(id: songID)) ?? .unavailable
        }
        session?.onConnectionReset = { [weak self] in
            self?.player.stopPreview()
            self?.radioDownloads.configure(source: nil)
            self?.playlists.configure(source: nil)
            self?.radioExplore.configure(librarian: nil)
            self?.radioMix.configure(librarian: nil)
            self?.discovery.configure(librarian: nil)
            self?.libraryBrowse.configure(nil)
        }
        session?.onConnected = { [weak self] in
            self?.radioExplore.configure(librarian: self?.session?.librarian)
            self?.share.startIfNeeded()
            // The refresh can take about a minute on a long history, so it never holds up the library load.
            Task { [weak self] in await self?.refreshTaste() }
            Task { [weak self] in await self?.refreshServices() }
            await self?.refreshLibrary()
        }
        session?.onNavidromeSignOut = { [weak self] in self?.lyrics.clearAll(); self?.facts.reset(); self?.library.clearSavedPages(); self?.cache.media.clear(); self?.player.waveformCache.clear() }
        session?.onConnectFailed = { [weak self] e in
            guard let self, session != nil, !self.library.isLive else { return }
            self.configureSavedPages()
            self.library.showSavedCopy(reason: e.summary)
        }
    }

    // MARK: Library

    /// Points artwork at the active profile and loads the home data.
    public func refreshLibrary() async {
        guard let session, let navidrome = session.navidrome else { return }
        configureSavedPages()
        artwork.configure(navidrome.urls)
        artwork.configure(librarian: session.librarian)
        libraryBrowse.configure(session.librarian)
        acquisition.configure(librarian: session.librarian)
        discovery.configure(librarian: session.librarian)
        playlistInbox.configure(librarian: session.librarian)
        radioMix.configure(librarian: session.librarian)
        let stationHistoryScope = session.activeProfile.map { "\($0.id.uuidString)|\(session.navidromeUsername ?? "")" }
        stations.configure(source: session.librarian, historyScope: stationHistoryScope)
        if !radioDownloads.isConfigured, let librarian = session.librarian {
            radioDownloads.configure(source: librarian)
        }
        if !playlists.connected {
            let playlistScope = session.activeProfile.map { "\($0.id)|\($0.navidromeURL.absoluteString)|\(session.navidromeUsername ?? "")" }
            playlists.configure(source: session.librarian, scope: playlistScope, username: session.navidromeUsername)
        }
        Task { await playlists.load() }
        acquisition.onImported = { [weak self] in await self?.reloadLibraryAfterImport() }
        radioDownloads.onSuccess = { [weak self] in await self?.loadHeard() }
        player.onLivePlay = { [weak self] in Task { await self?.loadHeard() } }
        player.onStationPlayed = { [weak self] stationID in
            guard let self, let session = self.session, let startedAt = self.player.live?.startedAt,
                  session.activeProfile.map({ "\($0.id.uuidString)|\(session.navidromeUsername ?? "")" }) == stationHistoryScope else { return }
            self.stations.recordPlayback(stationID: stationID, startedAt: startedAt)
        }
        player.liveNowSource = session.librarian
        stationLogos.configure(source: session.librarian)
        radioSettings.configure(source: session.librarian)
        workerDiagnostics.configure(source: session.librarian)
        blocklist.configure(source: session.librarian)
        blocklist.onNotice = { [weak self] text in self?.acquisition.report(text) }
        blocklist.onBlocked = { [weak self] in
            guard let self else { return }
            Task { await self.discovery.load(self.discovery.selected, force: true) }
        }
        radioSettings.onLogoChanged = { [weak self] id in
            self?.stationLogos.forget(station: id)
            Task { await self?.stations.reload() }
        }
        player.configure(urls: navidrome.urls, scrobbler: navidrome)
        player.liveBase = session.activeProfile?.librarianURL
        player.favouriteStations = { [weak self] in self?.stations.favourites ?? [] }
        // Skips saved while the Librarian was unreachable go out now that it is connected (in the background).
        Task { await feedback?.flush() }
        Task { await loadStationsForShortcuts() }
        lyrics.configure(navidrome: navidrome, scope: "\(session.activeProfile?.navidromeURL.absoluteString ?? "")|\(session.navidromeUsername ?? "")")
        if let librarian = session.librarian {
            radio.setSonicAvailable(await librarian.sonicAvailable())
            pathsAvailable = await librarian.pathsAvailable()
            serverCapabilities = try? await librarian.capabilities()
        }
        await library.load(navidrome: navidrome, librarian: session.librarian)
        await library.loadSongs(navidrome: navidrome)
        Task { await library.loadAllAlbums(navidrome: navidrome); await refreshHomeDashboard() }
        share.noteServerPaths(library.songServerPaths)
        if library.isLive { selectedArtist = library.artists.first ?? selectedArtist }
        if library.isLive, let first = library.recent.first ?? library.albums.first { selectedAlbum = first }
    }

    /// A Get finished importing. The Librarian waits 10 s for Navidrome's scan, then drops its library snapshot and rebuilds
    /// (server option `library_resync_after_import`, default on; Android only shows its switch). Reading the newest albums
    /// before that scan would miss the new one, so this waits 15 s, in its own task so the poll is not held up.
    public func reloadLibraryAfterImport() async {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, let navidrome = self.session?.navidrome else { return }
            self.libraryBrowse.configure(self.session?.librarian)
            await self.library.reloadNewest(navidrome: navidrome)
        }
    }

    /// Recomputes the Home figures from what the app already holds (the shared album list, the Gets, the saved taste) off the main
    /// thread. The album list is read once, by `library.loadAllAlbums`; this makes no request.
    public func refreshHomeDashboard(now: Date = Date()) async {
        let all = library.allNavidromeAlbums
        // An empty list is "not read" unless the home read finished on a library with no artists.
        let albums: [NavidromeAlbum]? = !all.isEmpty ? all : (library.phase == .loaded && library.artists.isEmpty ? [] : nil)
        // The Librarian counts as unreachable only when it is set up and its recommendations failed to read (M6 adds a real check).
        let librarianUp = session?.librarian == nil || library.picksNote?.hasPrefix("Recommendations are unavailable") != true
        // The never-played count is compared with the first reading since the first of last month; one reading is kept per day.
        let calendar = Calendar(identifier: .gregorian)
        let readings = storedNeverPlayedReadings()
        let input = HomeDashboard.Inputs(
            albums: albums, jobs: acquisition.visibleJobs, taste: taste.profiles,
            librarianReachable: librarianUp, neverPlayedBaseline: HomeScreen.baseline(readings, now: now, calendar: calendar),
            radioPlays: radioPlays, keptRadioPlays: Set(radioDownloads.attempts.keys), listensByDay: taste.listensByDay,
            handoff: HomeScreen.handoff(queue: phoneQueue, now: now, clientName: SubsonicAuth.clientName, playingSongID: player.current?.songID),
            now: now, calendar: calendar)
        // Builds run off the main thread and can finish out of order; an older build must not replace a newer one (it would
        // drop what the feeds added meanwhile, such as the phone handoff).
        homeBuildCount += 1
        let mine = homeBuildCount
        let songs = library.allNavidromeSongs
        let randomSongs = library.randomSongs
        let serverFaded = fadedFavorites
        let songSeed = backCatalogSongSeed
        let crateSeed = crateDiggerSeed
        let rediscoveryCalendar = Calendar.current
        let (built, rediscovery) = await Task.detached(priority: .userInitiated) {
            let dashboard = HomeDashboard.build(input)
            let snap = HomeRediscovery.buildSnapshot(
                HomeRediscovery.SnapshotInputs(
                    albums: all,
                    dashboard: dashboard,
                    songs: songs,
                    randomSongs: randomSongs,
                    serverFadedFavorites: serverFaded,
                    songSeed: songSeed,
                    crateSeed: crateSeed,
                    now: now,
                    calendar: rediscoveryCalendar
                )
            )
            return (dashboard, snap)
        }.value
        guard mine == homeBuildCount else { return }
        homeDashboard = built
        homeRediscovery = rediscovery
        if let never = homeDashboard.neverPlayed {
            let next = HomeScreen.recording(readings, count: never, now: now, calendar: calendar)
            if next != readings, let data = try? JSONEncoder().encode(next) { homeDefaults.set(data, forKey: Self.neverPlayedKey) }
        }
    }

    /// Re-rolls "Songs from the back catalog" off the main thread so the UI never stalls.
    func rerollBackCatalogSongs(now: Date = Date()) {
        backCatalogSongSeed &+= 1
        songRerollCount += 1
        let mine = songRerollCount
        let seed = backCatalogSongSeed
        let songs = library.allNavidromeSongs
        let randomSongs = library.randomSongs
        let calendar = Calendar.current
        Task { [weak self] in
            let next = await Task.detached(priority: .userInitiated) {
                HomeRediscovery.backCatalogSongs(
                    songs: songs,
                    randomSongs: randomSongs,
                    seed: seed,
                    now: now,
                    calendar: calendar
                )
            }.value
            guard let self, mine == self.songRerollCount else { return }
            self.homeRediscovery = self.homeRediscovery.with(backCatalogSongs: next)
        }
    }

    /// Re-rolls "Crate digger" off the main thread so the UI never stalls.
    func rerollCrateDigger(now: Date = Date()) {
        crateDiggerSeed &+= 1
        crateRerollCount += 1
        let mine = crateRerollCount
        let seed = crateDiggerSeed
        let albums = library.allNavidromeAlbums
        let albumsByID = library.navidromeAlbumsByID
        let dashboard = homeDashboard
        let promptCards = homeRediscovery.promptCards
        let calendar = Calendar.current
        Task { [weak self] in
            let next = await Task.detached(priority: .userInitiated) {
                let excludingNewOnShelf = HomeRediscovery.newOnShelfAlbumIDs(dashboard: dashboard, albumsByID: albumsByID)
                return HomeRediscovery.crateDiggerByPromptID(
                    albums: albums,
                    promptCards: promptCards,
                    excludingNewOnShelf: excludingNewOnShelf,
                    seed: seed,
                    now: now,
                    calendar: calendar
                )
            }.value
            guard let self, mine == self.crateRerollCount else { return }
            self.homeRediscovery = self.homeRediscovery.with(crateDiggerByPromptID: next)
        }
    }

    /// Reads the feeds Home shows besides the album list: radio plays, the popularity and insight job states and the play queue
    /// another client saved. Four small reads, each failing on its own; then the figures are rebuilt.
    public func loadHomeFeeds() async {
        guard let session else { return }
        async let plays = Self.attempt { try await session.librarian?.radioPlays(limit: Self.heardLimit) }
        async let faded = Self.attempt { try await session.librarian?.fadedFavorites(limit: HomeRediscovery.fadedFavoritesLimit) }
        async let popularity = Self.attempt { try await session.librarian?.popularityStatus() }
        async let insightsJob = Self.attempt { try await session.librarian?.insightsRefreshStatus() }
        async let queue = Self.attempt { try await session.navidrome?.playQueue() }
        async let random = Self.attempt { try await session.navidrome?.randomSongs(count: 50) }
        radioPlays = await plays ?? []
        fadedFavorites = await faded?.items ?? []
        popularityStatus = await popularity
        insightsJobStatus = await insightsJob
        phoneQueue = await queue ?? nil
        if let random = await random { library.setRandomSongs(random) }
        await refreshHomeDashboard()
    }

    private static func attempt<T: Sendable>(_ work: @Sendable () async throws -> T?) async -> T? { try? await work() }

    /// How many heard songs are read. One list serves Home's heard rows, the On Air panel, Now Playing and the Heard tab.
    public static let heardLimit = 200
    /// The server's sentence when the Heard list could not be read; nil after a good read.
    public private(set) var heardNote: String?
    @ObservationIgnored private var heardBusy = false

    /// Reads the station list once for Home's radio card when it is not loaded and a station was played before (E7). No timer.
    public func loadStationsForHome() async {
        guard session != nil, stations.stations.isEmpty, stations.phase != .loading, player.lastStationID != nil else { return }
        await stations.reload()
    }

    /// ⌘1 to ⌘9 work from any screen, so the list must be known before the Radio page is opened (S2-4 item 4). One read after
    /// connecting, only when nothing has read it yet; the page's own budget (S2.5) is unchanged.
    public func loadStationsForShortcuts() async {
        guard session != nil, stations.stations.isEmpty, stations.phase == .idle else { return }
        await stations.reload()
    }

    /// One line of Controls › Stations: the key (⌘ and this number) and the station's name.
    public struct StationShortcut: Identifiable, Equatable, Sendable {
        public let number: Int
        public let name: String
        public var id: Int { number }
    }

    /// The first nine favourites, numbered from 1 (`StationRules.shortcutStations`).
    public var stationShortcuts: [StationShortcut] {
        StationRules.shortcutStations(stations.stations).enumerated().map { StationShortcut(number: $0.offset + 1, name: $0.element.name) }
    }

    /// Controls › Stations: tunes to the favourite with this number (1 to 9). The station that is already playing is left alone,
    /// as a click on its row is; one that gave up ("Station unreachable") is tried afresh.
    public func tuneShortcut(_ number: Int) {
        guard let station = StationRules.shortcutTarget(number: number, in: stations.stations, live: player.live) else { return }
        player.playStation(station)
    }

    /// Reads the Heard list (`GET /api/radio/plays`). One read at a time; a failure keeps the list on screen and says so. Home's
    /// rows are rebuilt from the same list.
    public func loadHeard() async {
        guard let librarian = session?.librarian, !heardBusy else { return }
        heardBusy = true; defer { heardBusy = false }
        do {
            radioPlays = try await librarian.radioPlays(limit: Self.heardLimit)
            heardNote = nil
        } catch {
            heardNote = StationsModel.message(error)
        }
        await refreshHomeDashboard()
    }

    /// Heard › Clear list: empties the list on the server, then reads it again. A refusal is kept as `heardNote`.
    public func clearHeard() async {
        guard let librarian = session?.librarian else { return }
        do {
            try await librarian.clearRadioPlays()
            radioPlays = []
            heardNote = nil
        } catch {
            heardNote = StationsModel.message(error)
        }
        await loadHeard()
    }

    /// Stations › Add station: adds the station in Navidrome, then reads the list again. Returns the sentence to show when it failed.
    func addStation(_ draft: StationRules.NewStation) async -> String? {
        guard let navidrome = session?.navidrome else { return "Not connected to Navidrome." }
        do {
            try await navidrome.createInternetRadioStation(name: draft.name, streamURL: draft.streamURL, homepageURL: draft.homepageURL)
        } catch {
            return StationsModel.message(error)
        }
        await stations.reload()
        return nil
    }

    func editStation(_ station: RadioStation, draft: StationRules.NewStation) async -> String? {
        guard let librarian = session?.librarian else { return "Not connected to Librarian." }
        do {
            try await librarian.updateRadioStation(station: station.id, name: draft.name,
                                                   streamURL: draft.streamURL, homepageURL: draft.homepageURL,
                                                   metadataURL: draft.metadataURL)
        } catch {
            return StationsModel.message(error)
        }
        await stations.reload(afterWrite: true)
        return nil
    }

    func deleteStation(_ station: RadioStation) async -> String? {
        guard let librarian = session?.librarian else { return "Not connected to Librarian." }
        do {
            try await librarian.deleteRadioStation(station: station.id)
        } catch {
            return StationsModel.message(error)
        }
        player.stationDeleted(station.id)
        await stations.reload(afterWrite: true)
        return nil
    }

    func downloadLiveRadio() {
        guard let now = player.liveNow, let id = now.playID else { return }
        downloadRadio(playID: id, artist: now.artist, title: now.title)
    }

    func downloadRadio(playID: Int, artist: String?, title: String?) {
        Task {
            await radioDownloads.get(playID: playID) { result in
                guard let artist, let title else { return }
                playlists.remember(.init(artist: artist, title: title, album: result.album))
            }
        }
    }

    func addToPlaylist(songID: String, playlist: LibraryPlaylist?) {
        Task {
            if !(await playlists.add(songID: songID, to: playlist)) {
                acquisition.report("Could not add the track to the playlist. Try again.")
            }
        }
    }

    /// The Download control's state for a heard song: what the server says, then what this window sent.
    func downloadState(playID: Int) -> DownloadState {
        guard let play = radioPlays.first(where: { $0.id == playID }) else {
            return DownloadState.resolved(playID: playID, attempt: radioDownloads.attempt(for: playID))
        }
        return DownloadState.of(play: play, attempt: radioDownloads.attempt(for: playID))
    }

    /// Runs one bounded batch of the artist popularity fill (the owner's button; the server has no scheduler).
    public func fillPopularity() async {
        guard let librarian = session?.librarian else { return }
        do {
            let result = try await librarian.fillPopularity()
            if result.state == "failed" { acquisition.report("The popularity fill failed" + (result.error.map { ": \($0)" } ?? ".")) }
        } catch {
            acquisition.report((error as? LocalizedError)?.errorDescription ?? "The popularity fill could not run.")
        }
        await loadHomeFeeds()
    }

    /// "Continue on this Mac": plays the phone's queue from the song it was on, at the position it reached.
    public func continueFromPhone() {
        Task {
            // The phone saves its queue every 30 s while it plays, so the copy Home read earlier can be old: read it again.
            let fresh = await Self.attempt { try await self.session?.navidrome?.playQueue() }
            guard let queue = fresh ?? phoneQueue else {
                acquisition.report("Could not read the queue saved by your phone. Try again in a moment.")
                return
            }
            phoneQueue = queue
            let start = HomeScreen.handoffStart(queue: queue)
            let items = start.songs.map(PlayerModel.item)
            guard !items.isEmpty else { acquisition.report("The phone's queue is empty."); return }
            player.play(items, startAt: start.startAt, position: Double(queue.positionMs) / 1000)
            await refreshHomeDashboard()
        }
    }

    private func storedNeverPlayedReadings() -> [HomeScreen.Reading] {
        guard let data = homeDefaults.data(forKey: Self.neverPlayedKey) else { return [] }
        return (try? JSONDecoder().decode([HomeScreen.Reading].self, from: data)) ?? []
    }

    /// Saved pages are kept per Navidrome user. (They are not tied to the server address, so the LAN and Tailscale
    /// profiles of one library share them.)
    /// Settings "Reset saved data": drops what this Mac kept (lyrics, saved pages, covers, waveforms, the media cache) and
    /// everything remembered as failed. Nothing on the servers changes; screens fill again as they are opened.
    public func resetSavedData() async {
        lyrics.reset(); library.resetSavedPages(); artwork.resetAll(); stationLogos.resetAll(); player.waveformCache.clear()
        await cache.clear()
    }

    private func configureSavedPages() {
        let scope = session?.navidromeUsername.map { "navidrome|\($0)" }
        library.configureCache(scope: scope)
        cache.media.setScope(scope)
        player.waveformCache.setScope(scope)
    }

    /// One line for the offline banner, or nil when the screens show fresh data.
    public var offlineNotice: String? {
        guard let date = library.savedCopyDate else { return nil }
        let when = date.formatted(.relative(presentation: .named, unitsStyle: .wide))
        let why = library.savedCopyReason.map { $0 + " " } ?? ""
        return "Offline. \(why)Showing your library as saved \(when). Get, Save and Not for me need the server."
    }

    /// The banner's Retry: connect again, or read the library again when the connection itself is fine.
    public func retryConnection() async {
        guard let session else { return }
        if session.isGood { await refreshLibrary() } else { await session.connect() }
    }

    public func loadAllSongs() async { await library.loadAllSongs(navidrome: session?.navidrome) }

    public func loadSongs(more: Bool = false) async {
        await library.loadSongs(navidrome: session?.navidrome, more: more)
    }

    // MARK: Playback

    /// Resolves an owned album's playable queue items via Librarian fast local detail first, falling back to Navidrome.
    private func resolveAlbumQueueItems(_ album: AlbumItem) async -> [QueueItem] {
        if let librarian = session?.librarian {
            let keys = album.albumPageKeys ?? LibrarianClient.albumRouteKeys(artist: album.artist, album: album.title)
            if let detail = try? await librarian.libraryAlbumDetail(keys: keys, id: album.remoteID),
               let listed = detail.sections.tracks?.items {
                let items = listed.compactMap {
                    PlayerModel.item($0, fallbackAlbum: album.title, fallbackArtist: album.artist, fallbackAlbumID: album.remoteID)
                }
                if !items.isEmpty { return items }
            }
        }
        guard let id = album.remoteID, let navidrome = session?.navidrome,
              let detail = try? await navidrome.album(id: id), !detail.songs.isEmpty else { return [] }
        return detail.songs.map(PlayerModel.item)
    }

    /// Plays an owned album from its first song (or a specific owned song when `songID` is given). A recommendation the library does not hold cannot be played.
    public func playAlbum(_ album: AlbumItem, startAt: Int = 0, songID: String? = nil) {
        guard album.owned, session?.librarian != nil || (album.remoteID != nil && session?.navidrome != nil) else { return }
        Task {
            let items = await resolveAlbumQueueItems(album)
            guard !items.isEmpty else { return }
            let resolvedStart = songID.flatMap { sid in items.firstIndex { $0.songID == sid } } ?? startAt
            player.play(items, startAt: min(max(resolvedStart, 0), items.count - 1))
        }
    }

    /// Appends an owned album's songs to the playback queue.
    public func queueAlbum(_ album: AlbumItem) {
        guard album.owned, session?.librarian != nil || (album.remoteID != nil && session?.navidrome != nil) else { return }
        Task {
            let items = await resolveAlbumQueueItems(album)
            guard !items.isEmpty else { return }
            player.addToQueue(items)
        }
    }

    /// Plays a collection of owned albums (optionally shuffled across their tracks).
    public func playAlbums(_ albums: [AlbumItem], shuffle: Bool = true) {
        let targets = albums.filter(\.owned)
        guard !targets.isEmpty, session?.librarian != nil || session?.navidrome != nil else { return }
        Task {
            var collected: [QueueItem] = []
            for album in targets {
                let items = await resolveAlbumQueueItems(album)
                collected.append(contentsOf: items)
            }
            guard !collected.isEmpty else { return }
            player.play(shuffle ? collected.shuffled() : collected, startAt: 0)
        }
    }

    /// Resolves an owned album track on the current album screen to a playable `QueueItem`.
    public func queueItem(for track: TrackItem) -> QueueItem? {
        library.queueItem(for: track)
    }

    /// True when this track of the album on screen is the song loaded in the player.
    public func isCurrent(_ track: TrackItem) -> Bool {
        guard let c = player.current else { return false }
        // The song id tells two versions of one title on an album apart; sample and suggested tracks have none.
        if let id = track.songID { return c.songID == id }
        guard c.title == track.title else { return false }
        return c.albumID == selectedAlbum.remoteID || c.album == selectedAlbum.title
    }

    // MARK: Queue workspace

    /// Radio from this: adds songs by similar artists after what is queued, seeded by the song playing now.
    public func startRadio() {
        guard let seed = player.current, let navidrome = session?.navidrome else { return }
        let queued = Set(player.queue.items.map(\.songID))
        let source = RadioModel.liveCandidates(navidrome: navidrome, artists: library.artists)
        Task {
            let songs = await radio.songs(like: seed, queued: queued, candidates: source)
            player.addToQueue(songs)
        }
    }

    /// Sounds like this: adds songs that sound like `seed` (default the song playing) after what is queued. A seed that is not
    /// the playing song is played first when nothing is queued. Needs the Librarian and `sonic_available`.
    public func startSonicRadio(seed: QueueItem? = nil) {
        guard radio.sonicAvailable, let librarian = session?.librarian, let seed = seed ?? player.current else { return }
        let queued = Set(player.queue.items.map(\.songID))
        Task {
            let songs = await radio.sonicSongs(like: seed, queued: queued) { id, count in try await librarian.sonicSimilar(songID: id, count: count) }
            if player.current == nil || player.queue.isEmpty { player.play([seed] + songs) } else { player.addToQueue(songs) }
        }
    }

    /// Whether the server reports the paths feature (`features.paths`); the album Paths button shows whenever it does.
    public private(set) var pathsAvailable = false

    /// The album Paths sheet, when one is open.
    public var paths: PathsSheetModel?

    /// The server builds album paths from an album in the library, by its Navidrome id, so an album outside it has none.
    public var canShowAlbumPaths: Bool { pathsAvailable && library.isLive && selectedAlbum.owned && selectedAlbum.remoteID != nil }

    /// Opens the Paths sheet for the album on screen and reads its first tab.
    public func showAlbumPaths() {
        guard canShowAlbumPaths, let id = selectedAlbum.remoteID else { return }
        let a = selectedAlbum
        let model = PathsSheetModel(albumTitle: a.title, artist: a.artist, albumID: id, year: a.year, sonicAvailable: radio.sonicAvailable)
        paths = model
        let librarian = session?.librarian
        Task { await model.load(librarian: librarian) }
    }

    /// The artist's Paths button: the server builds artist paths by MusicBrainz id, which Navidrome holds on the artist record.
    public var canShowArtistPaths: Bool { pathsAvailable && library.isLive && selectedArtist.remoteID != nil }

    /// Opens the Paths sheet for the artist on screen and reads its first tab.
    public func showArtistPaths() {
        guard canShowArtistPaths, let id = selectedArtist.remoteID, let navidrome = session?.navidrome else { return }
        let model = PathsSheetModel(artistName: selectedArtist.name) { try await navidrome.artist(id: id).artist.musicBrainzId }
        model.subjectID = id
        paths = model
        let librarian = session?.librarian
        Task { await model.load(librarian: librarian) }
    }

    /// Reads the chosen tab of the open Paths sheet (once; `retry` asks again after a failure).
    public func loadPathsTab(retry: Bool = false) {
        guard let model = paths else { return }
        let librarian = session?.librarian
        Task { await model.load(librarian: librarian, retry: retry) }
    }

    /// The sonic path sheet, when one is open.
    public var sonicPath: SonicPathModel?

    /// Opens the sonic path from the playing song to `target`. Needs the Librarian, `sonic_available` and a different playing song.
    public func showSonicPath(to target: QueueItem) {
        guard radio.sonicAvailable, let librarian = session?.librarian, let start = player.current, start.songID != target.songID else { return }
        let model = SonicPathModel(start: start, target: target)
        sonicPath = model
        Task { await model.load { s, e, n in try await librarian.sonicPath(start: s, end: e, count: n) } }
    }

    /// Adds the path's steps after the queue (the start song is already playing), or plays the whole path now.
    public func useSonicPath(_ steps: [QueueItem], playNow: Bool) {
        if playNow { player.play(steps) } else { player.addToQueue(Array(steps.dropFirst())) }
        sonicPath = nil
    }

    /// Saves the whole queue under `name` (a used name is replaced).
    public func saveQueue(named name: String) {
        savedQueues.save(name: name, items: player.queue.items)
    }

    /// Replaces the queue with a saved one and plays it from the top.
    public func playSavedQueue(_ id: UUID) {
        let songs = savedQueues.songs(of: id)
        guard !songs.isEmpty else { return }
        player.play(songs, startAt: 0)
    }

    /// Adds a saved queue after what is queued.
    public func addSavedQueue(_ id: UUID) { player.addToQueue(savedQueues.songs(of: id)) }

    /// Plays the Songs table from a row; the queue is the table in the order shown.
    public func play(rows: [SongRow], startAt index: Int) {
        let items = rows.compactMap(PlayerModel.item)
        guard !items.isEmpty else { return }
        let id = rows.indices.contains(index) ? rows[index].remoteID : nil
        player.play(items, startAt: items.firstIndex { $0.songID == id } ?? 0)
    }

    public func loadSelectedAlbum() async {
        let album = selectedAlbum
        let navidrome = session?.navidrome
        let librarian = session?.librarian
        let libraryArtists = library.artists.map(\.name)
        let initialRGID = album.releaseGroupMBID
        async let relatedLoad: Void = related.loadAlbum(album, librarian: librarian) { [weak self] listed in
            guard let self,
                  self.selectedAlbum.remoteID == album.remoteID,
                  self.selectedAlbum.artist == album.artist,
                  self.selectedAlbum.title == album.title else { return }
            if self.selectedAlbum.remoteID == nil {
                self.library.showRelatedTracks(listed)
            } else {
                self.library.mergeRelatedTracks(listed)
            }
        }
        async let tracksLoad: Void = library.loadTracks(for: album, navidrome: navidrome, librarian: librarian, related: related)
        async let spreadLoad: Void = spread.load(album: album, navidrome: navidrome, librarian: librarian, libraryArtists: libraryArtists, releaseGroupMBID: initialRGID)
        async let creditsLoad: Void = albumCredits.load(navidromeID: album.remoteID, rgid: initialRGID, librarian: librarian)
        _ = await (tracksLoad, relatedLoad, spreadLoad, creditsLoad)
        guard !Task.isCancelled,
              selectedAlbum.remoteID == album.remoteID,
              selectedAlbum.artist == album.artist,
              selectedAlbum.title == album.title else { return }
        let resolvedRGID = related.releaseGroupMBID
        if resolvedRGID != initialRGID {
            async let reviewRefresh: Void = spread.load(album: album, navidrome: navidrome, librarian: librarian, libraryArtists: libraryArtists, releaseGroupMBID: resolvedRGID)
            async let creditsRefresh: Void = albumCredits.load(navidromeID: album.remoteID, rgid: resolvedRGID, librarian: librarian)
            _ = await (reviewRefresh, creditsRefresh)
        }
    }

    public func retrySpreadReviews() async { await spread.loadReviews(album: selectedAlbum, librarian: session?.librarian) }

    public func loadSelectedArtist() async {
        async let relatedLoad: Void = related.loadArtist(name: selectedArtist.name, remoteID: selectedArtist.remoteID, artistKey: selectedArtist.artistKey, librarian: session?.librarian)
        // Catalog pages use the public discography. Keep local picks available for the backdrop.
        let ownedSession = selectedArtistIsUnowned ? nil : session
        await library.loadArtist(selectedArtist, navidrome: ownedSession?.navidrome, librarian: ownedSession?.librarian)
        await relatedLoad
    }

    public func loadInsights() async { await insights.load(librarian: session?.librarian) }
    /// Taste card action: starts a smart playlist from a listed genre or decade and opens it for editing. Nothing is saved to
    /// Navidrome until the owner saves it, and no ranking is touched.
    public func makeSmartPlaylist(from action: TasteAction) {
        smart.add(action.playlist)
        screen = .smartPlaylists
    }
    /// Home's Never played tile: opens the Albums tab showing the albums with no plays, the same set the tile counts.
    public func openNeverPlayedAlbums() {
        librarySearch = ""; neverPlayedOnly = true; libraryTab = .albums; screen = .library
    }

    /// Home's "Play something unplayed": plays a random album with no plays. Does nothing when there is none.
    public func playSomethingUnplayed() {
        let unplayed = library.allNavidromeAlbums.filter { ($0.playCount ?? 0) == 0 && $0.played == nil }
        guard let pick = unplayed.randomElement() else { return }
        playAlbum(LibraryModel.item(pick, index: 0))
    }

    /// Preview and test seam: shows a prepared set of Home figures without a library behind it.
    func showHome(_ dashboard: HomeDashboard, now: Date = Date()) {
        homeDashboard = dashboard
        homeRediscovery = HomeRediscovery.buildSnapshot(
            HomeRediscovery.SnapshotInputs(
                albums: library.allNavidromeAlbums,
                dashboard: dashboard,
                songs: library.allNavidromeSongs,
                randomSongs: library.randomSongs,
                serverFadedFavorites: fadedFavorites,
                songSeed: backCatalogSongSeed,
                crateSeed: crateDiggerSeed,
                now: now
            )
        )
    }

    /// Preview and test seam: sets the feeds Home reads from the server.
    func showHomeFeeds(radio: [RadioPlay] = [], popularity: JobStatus? = nil, insightsJob: JobStatus? = nil, queue: NavidromePlayQueue? = nil) {
        radioPlays = radio; popularityStatus = popularity; insightsJobStatus = insightsJob; phoneQueue = queue
    }

    /// Taste card action: opens the Library's Songs tab showing only that genre or decade.
    public func openLibrary(filteredBy action: TasteAction) {
        librarySearch = ""; tasteFilter = action; libraryTab = .songs; screen = .library
    }
    public func refreshTaste() async { await taste.refreshOnLaunch(librarian: session?.librarian) }
    /// Saves the ListenBrainz account on the server, then reloads taste so "connect ListenBrainz" clears without a relaunch.
    public func connectListenBrainz() async {
        let librarian = session?.librarian
        let accepted = await listenBrainz.connect(librarian: librarian) { [taste] in
            await taste.refreshNow(librarian: librarian)
        }
        // Kept with the other logins so every launch sends it to the server again.
        if let accepted, let id = session?.activeProfile?.id { try? session?.setListenBrainzUsername(accepted.username, forProfile: id) }
        if let accepted { try? session?.saveLogin(.listenbrainz, username: accepted.username, password: accepted.token) }
    }

    /// Starts the connection explorer from the artist the owner picked in its search field.
    public func loadConnections(for a: ArtistItem) async {
        await graph.start(artistRemoteID: library.isLive ? a.remoteID : nil, name: a.name, navidrome: session?.navidrome, librarian: session?.librarian)
    }

    /// Reads the timeline of the artist the owner picked in its search field.
    public func loadTimeline(for a: ArtistItem) async {
        await timeline.start(artistRemoteID: library.isLive ? a.remoteID : nil, name: a.name, navidrome: session?.navidrome, librarian: session?.librarian)
    }

    public func loadAtlas() async { await atlas.load(librarian: session?.librarian) }

    public func loadGapRadar() async { await library.loadGapRadar(navidrome: session?.navidrome) }

    /// Reads every song so rules see the whole library, then the playlists already on Navidrome.
    public func loadSmartPlaylists() async {
        let nav = session?.navidrome
        await library.loadAllSongs(navidrome: nav)
        await smart.loadRemote(librarian: session?.librarian)
        await smart.sync(librarian: session?.librarian)
    }

    /// Reads every song so the history sees each song's latest play.
    public func loadHistory() async {
        let nav = session?.navidrome
        await library.loadAllSongs(navidrome: nav)
    }

    /// The songs a smart playlist holds right now.
    public func smartSongs(_ p: SmartPlaylist) -> [SongRow] { SmartEngine.run(p, over: library.songs) }

    public func saveSmart(_ p: SmartPlaylist, songs: [SongRow]) {
        Task { await smart.save(p, songs: songs, librarian: session?.librarian) }
    }

    /// Gets every missing album of one Gap radar artist that can be fetched now.
    public func getAllMissing(_ artist: GapArtist) {
        for a in artist.missing where acquisition.canGet(a) { actions.get(album: a) }
    }

    /// Gets every missing song of a partly owned album that can be fetched now.
    public func getMissingSongs(of album: AlbumItem, tracks: [TrackItem]) {
        for (i, t) in tracks.enumerated() where !t.owned && acquisition.canGet(album, song: t.title) {
            actions.getSong(album: album, title: t.title, trackNumber: t.trackNumber ?? (i + 1))
        }
    }

    /// Library lists without the albums the owner dismissed.
    public func visible(_ albums: [AlbumItem]) -> [AlbumItem] { albums.filter { !acquisition.isHidden($0) } }

    /// Where the Back button on an album page goes: the screen the album was opened from (Albums by default).
    public private(set) var albumBack: Screen = .albums
    /// Where the Back button on an artist page goes: the screen the artist was opened from (Artists by default).
    public private(set) var artistBack: Screen = .artists

    /// The 20 songs played most recently, from what Navidrome keeps per song.
    public var recentlyPlayed: [SongRow] { LibrarySearch.recentlyPlayed(library.songs) }

    /// Opens an album and marks one of its songs (a Library search result for a song).
    public func open(album: AlbumItem, highlighting song: String) {
        open(album: album)
        highlightedSong = song
    }

    public func open(album: AlbumItem) {
        highlightedSong = nil
        if screen != .album && screen != .nowPlaying { albumBack = Self.listScreen(screen) }
        // The previous album's songs, notes and similar lists are cleared at once, so the page never shows them under the new title.
        if album.id != selectedAlbum.id || album.remoteID != selectedAlbum.remoteID || album.title != selectedAlbum.title || album.artist != selectedAlbum.artist {
            library.showTracks([]); related.clear(); spread.startNewAlbum(); albumCredits.forget()
        }
        selectedAlbum = album; screen = .album
    }

    /// Leaves Now Playing for the screen it was opened from.
    public func closeNowPlaying() {
        screen = nowPlayingReturn == .nowPlaying ? .home : nowPlayingReturn
    }

    public func open(artist: ArtistItem) {
        open(artist: artist, owned: nil)
    }

    func open(artist: ArtistItem, owned: Bool?) {
        if screen != .artist { artistBack = Self.listScreen(screen) }
        if artist.id != selectedArtist.id || artist.remoteID != selectedArtist.remoteID || artist.name != selectedArtist.name {
            library.clearArtistAlbums()
            related.clear()
        }
        selectedArtist = artist
        selectedArtistOwnership = owned
        screen = .artist
    }

    func open(genre: LibraryGenre) {
        selectedGenre = genre
        genreModel = GenreModel { [weak self] tag in
            guard let client = self?.libraryBrowse.client else { throw DiscairError.serverUnreachable }
            return try await client.genre(tag: tag)
        }
        screen = .genre
    }

    func closeGenre() {
        libraryTab = .genres
        screen = .library
    }

    func closeArtist() {
        let previousNowPlayingReturn = nowPlayingReturn
        screen = artistBack
        if artistBack == .nowPlaying { nowPlayingReturn = previousNowPlayingReturn }
    }

    /// Goes to a screen. Up Next in Cupertino opens the inspector over the current screen instead.
    public func go(_ s: Screen) {
        if s == .queue && themeID == .cupertino {
            queueOpen.toggle()
            if screen == .nowPlaying { screen = .albums }
        } else { screen = s }
    }

    /// Opens the album of the song playing now.
    public func openCurrentAlbum() {
        guard let c = player.current, !c.album.isEmpty else { return }
        if let known = (library.albums + library.recent).first(where: { c.albumID != nil && $0.remoteID == c.albumID }) { open(album: known); return }
        open(album: AlbumItem(id: 8000, title: c.album, artist: c.artist, year: 0, genre: "", format: "", owned: true,
                              hue: LibraryModel.hue(for: c.album), remoteID: c.albumID, coverArt: c.coverArt))
    }

    /// Opens the artist of the song playing now.
    public func openCurrentArtist() {
        guard let c = player.current else { return }
        openArtist(named: c.artist)
    }

    /// Opens the album of the live radio song playing now — preferring an owned library match,
    /// then the album reported by the station's metadata feed, and falling back to the artist page.
    public func openLiveAlbum() {
        let line = player.liveLine
        guard line.hasSong else { return }
        let title = line.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let artist = line.artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let liveAlbum = player.liveNow?.album?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty || !artist.isEmpty else { return }

        let allAlbums = library.allAlbums.isEmpty ? (library.albums + library.recent) : library.allAlbums
        if let song = library.songs.first(where: {
            $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame &&
            (artist.isEmpty || $0.artist.localizedCaseInsensitiveCompare(artist) == .orderedSame)
        }), let known = allAlbums.first(where: { $0.id == song.album }) {
            open(album: known, highlighting: song.title)
            return
        }

        func openMetadataAlbumOrArtist() {
            if !liveAlbum.isEmpty, !artist.isEmpty {
                if let known = allAlbums.first(where: {
                    $0.title.localizedCaseInsensitiveCompare(liveAlbum) == .orderedSame &&
                    $0.artist.localizedCaseInsensitiveCompare(artist) == .orderedSame
                }) {
                    open(album: known, highlighting: title)
                } else {
                    open(album: AlbumItem(id: 8002, title: liveAlbum, artist: artist, year: 0,
                                          genre: "", format: "", owned: false,
                                          hue: LibraryModel.hue(for: liveAlbum)),
                         highlighting: title)
                }
            } else if !artist.isEmpty {
                openArtist(named: artist)
            }
        }

        if !title.isEmpty, let librarian = session?.librarian {
            let query = artist.isEmpty ? title : "\(artist) \(title)"
            Task {
                var hits: [LibrarySearchResult] = []
                do {
                    for try await event in librarian.librarySearch(query, types: [.song], ownedOnly: true, limit: 5) {
                        if case .result(let r) = event, r.type == .song, r.owned { hits.append(r) }
                    }
                } catch {}
                if let match = hits.first(where: {
                    $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame &&
                    (artist.isEmpty || ($0.artist ?? "").localizedCaseInsensitiveCompare(artist) == .orderedSame)
                }) ?? hits.first,
                   let albumTitle = match.album, !albumTitle.isEmpty {
                    let matchArtist = match.artist ?? artist
                    if let known = allAlbums.first(where: { match.albumID != nil && $0.remoteID == match.albumID }) {
                        open(album: known, highlighting: match.name)
                    } else {
                        open(album: AlbumItem(id: 8002, title: albumTitle, artist: matchArtist, year: match.year ?? 0,
                                              genre: match.genre ?? "", format: match.suffix?.uppercased() ?? "", owned: true,
                                              hue: LibraryModel.hue(for: albumTitle), remoteID: match.albumID,
                                              ownedArtworkURL: match.artworkURL),
                             highlighting: match.name)
                    }
                } else {
                    openMetadataAlbumOrArtist()
                }
            }
            return
        }

        if let nav = session?.navidrome, !title.isEmpty {
            let query = artist.isEmpty ? title : "\(artist) \(title)"
            Task {
                if let found = try? await nav.searchSongs(query, count: 5),
                   let match = found.first(where: {
                       $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame &&
                       (artist.isEmpty || ($0.artist ?? "").localizedCaseInsensitiveCompare(artist) == .orderedSame)
                   }) ?? found.first,
                   let albumTitle = match.album, !albumTitle.isEmpty {
                    let matchArtist = match.artist ?? artist
                    if let known = allAlbums.first(where: { match.albumId != nil && $0.remoteID == match.albumId }) {
                        open(album: known, highlighting: match.title)
                    } else {
                        open(album: AlbumItem(id: 8002, title: albumTitle, artist: matchArtist, year: match.year ?? 0,
                                              genre: match.genre ?? "", format: match.suffix?.uppercased() ?? "", owned: true,
                                              hue: LibraryModel.hue(for: albumTitle), remoteID: match.albumId, coverArt: match.coverArt),
                             highlighting: match.title)
                    }
                } else {
                    openMetadataAlbumOrArtist()
                }
            }
            return
        }

        openMetadataAlbumOrArtist()
    }

    /// The Up Next view is the Albums grid with the inspector open, so going back from it lands on Albums.
    static func listScreen(_ s: Screen) -> Screen { s == .queue ? .albums : s }

    /// Name of a screen as the sidebar and Back buttons call it.
    public static func title(of screen: Screen) -> String {
        switch screen {
        case .home: "Home"
        case .album: "Album"
        case .nowPlaying: "Now Playing"
        case .queue: "Queue"
        case .library: "Library"
        case .artist: "Artist"
        case .genre: "Genre"
        case .settings: "Settings"
        case .albums: "Albums"
        case .downloads: "Downloads"
        case .discover: "New"
        case .mixes: "Mixes"
        case .equalizer: "Equalizer"
        case .gapRadar: "Gap Radar"
        case .connections: "Connections"
        case .atlas: "Atlas"
        case .timeline: "Timeline"
        case .smartPlaylists: "Smart Playlists"
        case .radioGems: PlaylistsModel.radioGemsName
        case .history: "History"
        case .insights: "Insights"
        case .artists: "Artists"
        case .recent: "Recently Added"
        case .stations: "Radio"
        }
    }

    /// True when the artist on screen is one the library does not hold (reached from a similar-artists row).
    public var selectedArtistIsUnowned: Bool {
        if let selectedArtistOwnership { return !selectedArtistOwnership }
        return library.isLive && library.artist(named: selectedArtist.name) == nil
    }

    /// The albums the artist page lists: the library's own, or for an artist it lacks, the Librarian's list.
    public var shownArtistAlbums: [AlbumItem] {
        if selectedArtistIsUnowned { return related.artistAlbums }
        guard library.isLive else { return library.artistAlbums }
        // A partly owned artist: the library's albums, then every album the Librarian lists that the library lacks
        // (picks by the artist included), each once, with essential albums placed first.
        let essentialKeys = related.essentialAlbumTitles
        var seen = Set<String>()
        seen.reserveCapacity(library.artistAlbums.count + related.artistAlbums.count)
        let owned = library.artistAlbums.map { album -> AlbumItem in
            let key = Self.albumTitleKey(album.title)
            seen.insert(key)
            var copy = album
            copy.essential = essentialKeys.contains(key)
            return copy
        }
        let lacking = related.artistAlbums.filter { seen.insert(Self.albumTitleKey($0.title)).inserted }
        let combined = owned + lacking
        guard !essentialKeys.isEmpty else { return combined }
        return combined.filter(\.essential) + combined.filter { !$0.essential }
    }
    public var shownArtistOwnedCount: Int { library.isLive ? shownArtistAlbums.filter(\.owned).count : library.artistOwnedCount }
    public var shownArtistMissingCount: Int { library.isLive ? shownArtistAlbums.filter { !$0.owned }.count : library.artistMissingCount }

    private static let trailingYearRegex = try! NSRegularExpression(pattern: #"\s*[\(\[]\s*(19|20)\d{2}\s*[\)\]]\s*$"#)

    /// Titles compared without case, punctuation or one trailing "(year)", as the server does.
    static func albumTitleKey(_ title: String) -> String {
        var t = title.lowercased()
        let fullRange = NSRange(t.startIndex..<t.endIndex, in: t)
        if let match = trailingYearRegex.firstMatch(in: t, range: fullRange),
           let range = Range(match.range, in: t) {
            t.removeSubrange(range)
        }
        return String(t.filter { $0.isLetter || $0.isNumber })
    }

    /// Opens a similar artist: their library page when owned, otherwise a page built from the Librarian's data.
    public func open(similar a: SimilarArtistEntry) {
        openArtist(named: a.name)
    }

    /// Prefer the library identity, then use the Librarian's artist page.
    public func openArtist(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        open(artist: library.artist(named: name) ?? .catalogArtist(named: name))
    }
}

/// A mounter that does nothing: previews and screenshot tests.
struct NoMounter: ShareMounter {
    func mount(_ address: URL, credential: Credential?) async -> ShareMountOutcome { .failed(.unreachable) }
}

// MARK: Command palette

extension AppState {
    func searchLibrarySnapshot() -> SearchLibrarySnapshot {
        let all = library.allAlbums
        return SearchLibrarySnapshot(artists: library.artists, albums: all.isEmpty ? library.albums : all,
                                     recent: all.isEmpty ? library.recent : [],
                                     dismissed: acquisition.dismissed, dismissedArtists: acquisition.dismissedArtists)
    }

    /// Capture value snapshots here, without copying or ranking the album collection on the main actor.
    func paletteSearchRequest(query: String, remote: PaletteRemoteHits? = nil) -> PaletteSearchRequest {
        let playing = player.isPlaying
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return PaletteSearchRequest(query: query, playing: playing)
        }
        return PaletteSearchRequest(query: query, playing: playing, library: searchLibrarySnapshot(), missing: library.missing,
                                    server: remote?.owned ?? LibrarySearchResults(), catalog: remote?.catalog ?? CatalogHits(),
                                    waitingForRemote: canStreamPaletteSearch(query) && remote?.isComplete != true)
    }

    func canStreamPaletteSearch(_ query: String) -> Bool {
        library.isLive && (session?.librarian != nil || session?.navidrome != nil) && LibrarySearch.fold(query).count >= 2
    }

    /// Asks the server for owned songs matching `query` after a short pause; a newer query cancels this one (call it from `.task(id:)`).
    func searchSongHits(_ query: String) async -> [SongRow] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let q = LibrarySearch.fold(trimmed)
        guard q.count >= 2, library.isLive else { return [] }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return [] }
        if let librarian = session?.librarian {
            var rows: [SongRow] = []
            do {
                for try await event in librarian.librarySearch(trimmed, types: [.song], ownedOnly: true, limit: 8) {
                    if Task.isCancelled { return [] }
                    if case .result(let hit) = event, hit.type == .song, hit.owned {
                        rows.append(LibraryBrowse.searchSong(hit, index: 2_000_000 + rows.count))
                    }
                }
            } catch {
                return []
            }
            return Task.isCancelled ? [] : rows
        }
        guard let nav = session?.navidrome, let found = try? await nav.searchSongs(q, count: 8), !Task.isCancelled else { return [] }
        return found.enumerated().map { LibraryModel.row($0.element, id: 2_000_000 + $0.offset) }
    }

    /// Streams owned songs and catalog hits beyond the library from one `/api/search` request after a short pause,
    /// delivering incremental updates as events arrive so results appear immediately instead of waiting for the full stream.
    func streamPaletteSearch(_ query: String, onUpdate: @MainActor @escaping (PaletteRemoteHits) -> Void) async {
        let trimmed = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard canStreamPaletteSearch(trimmed) else {
            onUpdate(PaletteRemoteHits(isComplete: true))
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(250))
        } catch {
            return
        }

        if let librarian = session?.librarian {
            var snapshot = PaletteRemoteHits()
            var sourceProblem = false
            var sawOwned = false
            var sawCatalog = false
            var flushTask: Task<Void, Never>?
            defer { flushTask?.cancel() }
            func flush() {
                flushTask?.cancel()
                flushTask = nil
                if !Task.isCancelled { onUpdate(snapshot) }
            }
            do {
                for try await event in librarian.librarySearch(trimmed, types: [.artist, .album, .song], ownedOnly: false, limit: 8) {
                    if Task.isCancelled { return }
                    switch event {
                    case .capabilities(let caps):
                        if !caps.ownedIndex.available {
                            snapshot.indexUnavailable = caps.ownedIndex.state == .building
                                ? "Library index is building…"
                                : "Library index is unavailable."
                            flush()
                        }
                    case .result(let hit):
                        if hit.owned {
                            let index = 2_000_000 + snapshot.owned.artists.count + snapshot.owned.albums.count + snapshot.owned.songs.count
                            switch hit.type {
                            case .artist: snapshot.owned.artists.append(LibraryBrowse.searchArtist(hit, index: index))
                            case .album: snapshot.owned.albums.append(LibraryBrowse.searchAlbum(hit, index: index))
                            case .song: snapshot.owned.songs.append(LibraryBrowse.searchSong(hit, index: index))
                            case .genre: continue
                            }
                            if !sawOwned { sawOwned = true; flush(); continue }
                        } else {
                            guard snapshot.catalog.append(hit) else { continue }
                            if !sawCatalog { sawCatalog = true; flush(); continue }
                        }
                        if flushTask == nil {
                            flushTask = Task { @MainActor in
                                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                                flushTask = nil
                                flush()
                            }
                        }
                    case .source(let src):
                        if ["failed", "timeout", "rate_limited"].contains(src.state) {
                            sourceProblem = true
                        }
                    case .done(let done):
                        if done.partial || sourceProblem {
                            snapshot.status = "Some sources did not answer, so results may be incomplete."
                        }
                        snapshot.isComplete = true
                        flush()
                        return
                    }
                }
                snapshot.status = "Search ended early, so results may be incomplete."
            } catch {
                snapshot.error = ErrorMapping.map(error).summary
            }
            snapshot.isComplete = true
            flush()
            return
        }

        let q = LibrarySearch.fold(trimmed)
        let found = (try? await session?.navidrome?.searchSongs(q, count: 8)) ?? []
        guard !Task.isCancelled else { return }
        let rows = found.enumerated().map { LibraryModel.row($0.element, id: 2_000_000 + $0.offset) }
        onUpdate(PaletteRemoteHits(owned: LibrarySearchResults(songs: rows), isComplete: true))
    }

    /// Asks the Librarian for music beyond the library matching `query`, after a pause longer than the song search's, because the
    /// server asks outside services. A newer query cancels this one (call it from `.task(id:)`).
    func searchCatalogHits(_ query: String) async -> CatalogHits {
        let q = LibrarySearch.fold(query)
        guard q.count >= 2, library.isLive, let librarian = session?.librarian else { return CatalogHits() }
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return CatalogHits() }
        return (try? await librarian.searchCatalog(query.trimmingCharacters(in: .whitespaces))) ?? CatalogHits()
    }

    /// Runs one palette line and closes the palette.
    func perform(_ command: PaletteCommand) {
        palette.close()
        switch command.action {
        case .go(let s): go(s)
        case .playPause: player.togglePlayPause()
        case .next: player.next()
        case .previous: player.previous()
        case .toggleShuffle: player.toggleShuffle()
        case .cycleRepeat: player.cycleRepeat()
        case .openAlbum(let a): open(album: a)
        case .play(let a): actions.play(album: a)
        case .get(let a): actions.get(album: a)
        case .openArtist(let a): open(artist: a)
        case .openSong(let s): open(album: s.albumItem, highlighting: s.title)
        case .playSong(let s): play(rows: [s], startAt: 0)
        }
    }
}
