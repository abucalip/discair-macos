import AppKit
import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
struct CommandPaletteTests {
    private func album(_ id: Int, _ title: String, _ artist: String, owned: Bool = true) -> AlbumItem {
        AlbumItem(id: id, title: title, artist: artist, year: 1986, genre: "", format: "", owned: owned, hue: 10)
    }
    private func titles(_ q: String, albums: [AlbumItem] = [], artists: [ArtistItem] = []) -> [String] {
        PaletteCatalog.results(query: q, playing: false, albums: albums, artists: artists).map(\.title)
    }

    @Test func emptyQueryListsScreensAndPlayback() {
        let t = titles("")
        #expect(t.first == "Go to Home")
        #expect(t.count == 9)
    }

    @Test func screenWordFindsItsScreen() {
        #expect(titles("down").first == "Go to Downloads")
        #expect(titles("eq").first == "Go to Equalizer")
    }

    @Test func playbackLabelFollowsPlayState() {
        let playing = PaletteCatalog.fixed(playing: true).first { $0.id == "playpause" }
        #expect(playing?.title == "Pause")
        #expect(PaletteCatalog.fixed(playing: false).first { $0.id == "playpause" }?.title == "Play")
    }

    @Test func anAlbumIsOneRowWithAPlayOrGetIconBeside() {
        let owned = album(1, "Spirit of Eden", "Talk Talk")
        let missing = album(2, "Dummy", "Portishead", owned: false)
        let rows = PaletteCatalog.results(query: "eden", playing: false, albums: [owned, missing], artists: [])
        #expect(rows.filter { $0.kind == .album }.count == 1)
        #expect(rows.first { $0.kind == .album }?.secondary == .play(owned))
        let dummy = PaletteCatalog.results(query: "dummy", playing: false, albums: [owned, missing], artists: [])
        #expect(dummy.first { $0.kind == .album }?.secondary == .get(missing))
        #expect(!rows.contains { $0.title.hasPrefix("Play ") || $0.title.hasPrefix("Get ") })
    }

    @Test func resultsAreGroupedArtistsThenAlbumsThenSongsThenPages() {
        let a = album(7, "Settings", "Some Band")
        let artist = ArtistItem(id: 1, name: "Setting Sun", albumCount: 2)
        let rows = PaletteCatalog.results(query: "setting", playing: false, albums: [a], artists: [artist])
        #expect(rows.map(\.kind) == [.artist, .album, .screen])
        #expect(rows.map(\.section) == ["In your library", "In your library", "Pages and settings"])
    }

    @Test func matchingIgnoresCaseAndAccents() {
        let a = album(3, "Mélodie", "Étienne")
        #expect(titles("melodie", albums: [a]).contains("Open Mélodie · Étienne"))
    }

    @Test func everyWordOfTheQueryMustMatch() {
        let a = album(4, "Dummy", "Portishead")
        #expect(titles("dummy portis", albums: [a]).contains("Open Dummy · Portishead"))
        #expect(!titles("dummy zzz", albums: [a]).contains("Open Dummy · Portishead"))
    }

    @Test func anApostropheInTheTitleDoesNotHideTheAlbum() {
        let a = album(8, "Somethin’ Else", "Cannonball Adderley")
        #expect(titles("somethin else", albums: [a]).contains("Open Somethin’ Else · Cannonball Adderley"))
        #expect(titles("somethin' else", albums: [a]).contains("Open Somethin’ Else · Cannonball Adderley"))
        #expect(titles("somethin’ else adderley", albums: [a]).contains("Open Somethin’ Else · Cannonball Adderley"))
    }

    @Test func noMatchGivesNothing() { #expect(titles("qqqqqq").isEmpty) }

    @Test func duplicateAlbumsAppearOnce() {
        let a = album(5, "Dummy", "Portishead"), b = album(6, "Dummy", "Portishead")
        #expect(titles("dummy", albums: [a, b]).filter { $0.hasPrefix("Open Dummy") }.count == 1)
    }

    @Test func performGoesToScreenAndCloses() async throws {
        let state = AppState(themeID: .cupertino, screen: .home)
        state.palette.open()
        state.palette.query = "settings"
        let request = state.paletteSearchRequest(query: state.palette.query)
        let results = await request.results()
        let first = try #require(results.first)
        state.perform(first)
        #expect(state.screen == .settings)
        #expect(!state.palette.isOpen)
    }

    @Test func backgroundSearchKeepsOwnedAndCatalogRowsAndHidesDismissedAlbums() async {
        let owned = album(1, "Portishead Live", "Portishead")
        let dismissed = album(2, "Portishead 2008", "Portishead")
        let library = SearchLibrarySnapshot(albums: [owned, dismissed], dismissed: [AcquisitionModel.key(dismissed)])
        let request = PaletteSearchRequest(query: "portis", playing: false, library: library, catalog: found)
        let rows = await request.results()
        #expect(rows.first?.action == .openAlbum(owned))
        #expect(!rows.contains { $0.action == .openAlbum(dismissed) })
        #expect(rows.contains { $0.name == "Third" && $0.notInLibrary })
    }

    @Test func serverMatchesKeepTheirRankAndStableIdentityWhenLocalRowsOverlap() async {
        var first = album(1, "Another title", "Miles Davis")
        first.remoteID = "a1"
        var second = album(2, "Best title", "Miles Davis")
        second.remoteID = "a2"
        let localCopy = AlbumItem(id: 99, title: second.title, artist: second.artist, year: second.year,
                              genre: "", format: "", owned: true, hue: 10, remoteID: second.remoteID)
        let artist = ArtistItem(id: 3, remoteID: "miles", name: "Miles Davis", albumCount: 1)
        let song = SongRow(id: 4, album: 1, title: "Blue in Green", artist: "Miles Davis", genre: "", format: "",
                           bitrate: "", lastPlayed: "", added: "", year: 1959, plays: 0, remoteID: "s1")
        let server = LibrarySearchResults(artists: [artist], albums: [first, second], songs: [song])
        let request = PaletteSearchRequest(query: "alias", playing: false, library: SearchLibrarySnapshot(albums: [localCopy]),
                                           server: server)
        let rows = await request.results()
        #expect(rows.map(\.name) == ["Miles Davis", "Another title", "Best title", "Blue in Green"])
        let local = PaletteCatalog.results(query: "best title", playing: false, albums: [localCopy], artists: [])
        #expect(rows.first { $0.name == second.title }?.id == local.first?.id)
    }

    @Test func aPendingQueryKeepsRowsVisibleWithoutMakingThemCurrent() {
        let oldRows = PaletteCatalog.results(query: "settings", playing: false, albums: [], artists: [])
        var matches = PaletteMatches()
        let didShowOldRows = matches.update(query: "settings", rows: oldRows, waitingForRemote: false)
        #expect(didShowOldRows)

        let didReplaceWhilePending = matches.update(query: "new query", rows: [], waitingForRemote: true)
        #expect(!didReplaceWhilePending)
        #expect(matches.rows.map(\.id) == oldRows.map(\.id))
        #expect(!matches.isCurrent("new query"))

        let didReplaceAfterCompletion = matches.update(query: "new query", rows: [], waitingForRemote: false)
        #expect(didReplaceAfterCompletion)
        #expect(matches.rows.isEmpty)
        #expect(matches.isCurrent("new query"))
    }

    @Test func highlightWrapsAndResetsOnTyping() {
        let p = PaletteModel()
        p.open()
        p.move(-1, count: 3)
        #expect(p.highlight == 2)
        p.move(1, count: 3)
        #expect(p.highlight == 0)
        p.highlight = 2
        p.query = "x"
        #expect(p.highlight == 0)
    }

    @Test(arguments: ThemeID.allCases)
    func rendersOpenPalette(theme: ThemeID) throws {
        RenderMode.offscreenScreenshot = true
        let state = AppState(themeID: theme, screen: .home)
        state.palette.open()
        state.palette.query = "a"
        let size = CGSize(width: 1100, height: 700)
        let host = NSHostingView(rootView: RootView(state: state))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DISCAIR_SCREENSHOT_DIR"] ?? NSTemporaryDirectory())
        try png.write(to: dir.appendingPathComponent("palette-\(theme.rawValue).png"))
    }

    // MARK: Not in your library

    private let found = CatalogHits(
        artists: [CatalogHit(kind: .artist, name: "Portishead")],
        albums: [CatalogHit(kind: .album, name: "Third", artist: "Portishead", year: 2008)],
        songs: [CatalogHit(kind: .song, name: "Machine Gun", artist: "Portishead", album: "Third", year: 2008)])

    @Test func foundMusicIsListedLastUnderNotInYourLibrary() {
        let rows = PaletteCatalog.results(query: "portis", playing: false, albums: [], artists: [], catalog: found)
        #expect(rows.map(\.section) == Array(repeating: "Not in your library", count: 3))
        #expect(rows.map(\.kind) == [.artist, .album, .song])
        #expect(rows.allSatisfy { $0.notInLibrary })
    }

    @Test func ownedRowsComeFirstAndKeepTheirOwnHeadings() {
        let owned = album(1, "Portishead Live", "Portishead")
        let rows = PaletteCatalog.results(query: "portis", playing: false, albums: [owned], artists: [], catalog: found)
        #expect(rows.first?.section == "In your library" && rows.last?.section == "Not in your library")
    }

    @Test func anAlbumNotInTheLibraryOffersGetAndASongOpensItsAlbum() {
        let rows = PaletteCatalog.results(query: "third", playing: false, albums: [], artists: [], catalog: found)
        let albumRow = rows.first { $0.kind == .album }
        #expect(albumRow?.secondaryLabel == "Get")
        if case .get(let a)? = albumRow?.secondary { #expect(!a.owned && a.title == "Third") } else { Issue.record("no Get action") }
        let songRow = rows.first { $0.kind == .song }
        if case .openAlbum(let a) = songRow?.action { #expect(!a.owned && a.title == "Third") } else { Issue.record("song does not open its album") }
        #expect(songRow?.secondary == nil)
    }

    @Test func whatTheLibraryAlreadyListsIsNotRepeated() {
        let ownedArtist = ArtistItem(id: 1, name: "portishead", albumCount: 2)
        let missingAlbum = album(2, "Third", "Portishead", owned: false)
        let rows = PaletteCatalog.results(query: "portis", playing: false, albums: [missingAlbum], artists: [ownedArtist], catalog: found)
        #expect(rows.filter(\.notInLibrary).map(\.kind) == [.album])   // the missing album itself, once; not the artist or the song again
    }

    @Test func noQueryNeverShowsFoundMusic() {
        #expect(PaletteCatalog.results(query: "", playing: false, albums: [], artists: [], catalog: found).allSatisfy { !$0.notInLibrary })
    }

    @Test func ownedComeFirstThenNotOwnedThenPages() {
        let owned = album(1, "Settings Live", "Some Band")
        let missing = album(2, "Setting Sun", "Other Band", owned: false)
        let found = CatalogHits(albums: [CatalogHit(kind: .album, name: "Settings Three", artist: "Third Band")])
        let rows = PaletteCatalog.results(query: "setting", playing: false, albums: [owned, missing], artists: [], catalog: found)
        #expect(rows.map(\.section) == ["In your library", "Not in your library", "Not in your library", "Pages and settings"])
        #expect(rows[1].secondaryLabel == "Get" && rows[2].secondaryLabel == "Get")
    }

    @Test func unownedArtistsAreFilteredBeforeApplyingLimitAndDeduplicated() {
        let ownedArtists = (1...3).map { ArtistItem(id: $0, name: "Band \($0)", albumCount: 1) }
        let catalog = CatalogHits(artists: [
            CatalogHit(kind: .artist, name: "Band 1"),
            CatalogHit(kind: .artist, name: "Band 2"),
            CatalogHit(kind: .artist, name: "Band 3"),
            CatalogHit(kind: .artist, name: "Band 4"),
            CatalogHit(kind: .artist, name: "band 4"),
            CatalogHit(kind: .artist, name: "Band 5"),
        ])
        let rows = PaletteCatalog.results(query: "band", playing: false, albums: [], artists: ownedArtists, catalog: catalog)
        let unownedNames = rows.filter { $0.notInLibrary && $0.kind == .artist }.map(\.name)
        #expect(unownedNames == ["Band 4", "Band 5"])
    }

    @Test func exactMatchOutranksPrefixAndLeadingTheIsIgnored() {
        let airborne = ArtistItem(id: 1, name: "Airborne", albumCount: 2)
        let air = ArtistItem(id: 2, name: "Air", albumCount: 4)
        let airRows = PaletteCatalog.results(query: "air", playing: false, albums: [], artists: [airborne, air])
        #expect(airRows.first?.name == "Air")

        let beatles = ArtistItem(id: 3, name: "The Beatles", albumCount: 10)
        let beatlesCover = ArtistItem(id: 4, name: "Beatles Tribute", albumCount: 1)
        let beatlesRows = PaletteCatalog.results(query: "beatles", playing: false, albums: [], artists: [beatlesCover, beatles])
        #expect(beatlesRows.first?.name == "The Beatles")
    }
}
