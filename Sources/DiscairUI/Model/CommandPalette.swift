import DiscairAudio
import DiscairLibrarian
import Foundation
import Observation

/// One line in the ⌘K palette: what it is called, a small line under it, and what it does. Albums, artists and songs carry
/// the item so the row can show its artwork; an album or a song also carries a second, quieter action (a play icon).
struct PaletteCommand: Identifiable, Sendable {
    enum Kind: Int, Sendable { case artist, album, song, screen, playback }
    enum Action: Equatable, Sendable {
        case go(Screen)
        case playPause, next, previous, toggleShuffle, cycleRepeat
        case openAlbum(AlbumItem), play(AlbumItem), get(AlbumItem)
        case openArtist(ArtistItem)
        case openSong(SongRow), playSong(SongRow)
    }
    let id: String
    /// "Open Dummy · Portishead" / "Go to Settings": what VoiceOver reads and what older callers match.
    let title: String
    let hint: String
    let kind: Kind
    let action: Action
    /// What the row shows: the name, with the artist (or the page group) under it.
    var name = ""
    var detail = ""
    var album: AlbumItem?
    var artist: ArtistItem?
    var song: SongRow?
    /// The play icon next to the row (Get for an album that is not owned).
    var secondary: Action?
    var secondaryLabel = ""
    /// The words the query is matched against.
    var searchText = ""
    /// True for a row the Librarian's search found beyond the library; they are listed together under their own heading.
    var notInLibrary = false

    static let notInLibraryHeading = "Not in your library"

    /// The section the row is listed under.
    var section: String {
        if notInLibrary { return Self.notInLibraryHeading }
        return switch kind {
        case .artist, .album, .song: "In your library"
        case .screen, .playback: "Pages and settings"
        }
    }
}

/// Works out what the palette lists and in what order. Pure: no window, no player, so a test can drive it.
enum PaletteCatalog {
    static let screens: [(Screen, String)] = [
        (.home, "Home"), (.recent, "Recently Added"), (.artists, "Artists"), (.albums, "Albums"), (.library, "Tracks"), (.queue, "Queue"), (.nowPlaying, "Now Playing"),
        (.discover, "Discover"), (.mixes, "Mixes"), (.gapRadar, "Gap Radar"), (.connections, "Connections"), (.timeline, "Timeline"), (.atlas, "Atlas"), (.smartPlaylists, "Smart Playlists"), (.history, "History"), (.insights, "Insights"), (.downloads, "Downloads"), (.equalizer, "Equalizer"), (.settings, "Settings"),
    ]

    /// Commands that exist whatever you type.
    static func fixed(playing: Bool) -> [PaletteCommand] {
        var list = screens.map { s in
            PaletteCommand(id: "go-\(s.0.rawValue)", title: "Go to \(s.1)", hint: "Screen", kind: .screen, action: .go(s.0), name: s.1, detail: "Page", searchText: "Go to \(s.1)")
        }
        func play(_ id: String, _ title: String, _ a: PaletteCommand.Action) -> PaletteCommand {
            PaletteCommand(id: id, title: title, hint: "Playback", kind: .playback, action: a, name: title, detail: "Playback", searchText: title)
        }
        list += [
            play("playpause", playing ? "Pause" : "Play", .playPause),
            play("next", "Next track", .next),
            play("previous", "Previous track", .previous),
            play("shuffle", "Toggle shuffle", .toggleShuffle),
            play("repeat", "Change repeat mode", .cycleRepeat),
        ]
        return list
    }

    /// Albums and artists the library knows about. An album has one line, "Open"; a play icon beside it plays an owned
    /// album, or gets one that is not owned.
    static func library(albums: [AlbumItem], artists: [ArtistItem]) -> [PaletteCommand] {
        var seen = Set<String>()
        var list: [PaletteCommand] = []
        for a in albums {
            if Task.isCancelled { return [] }
            guard seen.insert("\(a.artist.lowercased())|\(a.title.lowercased())").inserted else { continue }
            list.append(PaletteCommand(id: "open-album-\(a.id)-\(a.title)", title: "Open \(a.title) · \(a.artist)", hint: "Album", kind: .album, action: .openAlbum(a),
                                       name: a.title, detail: [a.artist, a.year > 0 ? String(a.year) : ""].filter { !$0.isEmpty }.joined(separator: " · "), album: a,
                                       secondary: a.owned ? .play(a) : .get(a), secondaryLabel: a.owned ? "Play" : "Get",
                                       searchText: "\(a.title) \(a.artist)", notInLibrary: !a.owned))
        }
        for a in artists {
            list.append(PaletteCommand(id: "artist-\(a.id)-\(a.name)", title: "Open \(a.name)", hint: "Artist", kind: .artist, action: .openArtist(a),
                                       name: a.name, detail: a.albumCount == 1 ? "1 album" : "\(a.albumCount) albums", artist: a, searchText: a.name))
        }
        return list
    }

    /// Songs the server found: open the album at the song, or play the song with the icon.
    static func songs(_ rows: [SongRow]) -> [PaletteCommand] {
        rows.compactMap { s in
            guard let id = s.remoteID else { return nil }
            return PaletteCommand(id: "song-\(id)", title: "Open \(s.title) · \(s.artist)", hint: "Track", kind: .song, action: .openSong(s),
                                  name: s.title, detail: "\(s.artist) — \(s.albumItem.title)", song: s, secondary: .playSong(s), secondaryLabel: "Play",
                                  searchText: "\(s.title) \(s.artist) \(s.albumItem.title)")
        }
    }

    /// What the Librarian found beyond the library, as rows. An album can be opened or fetched (the icon); an artist is opened;
    /// a song opens its album, which is not owned either. Nothing here can be played, so no row offers Play.
    /// Anything the library already lists (`ownedKeys`, from `ownedKey`) is left out.
    static func notInLibrary(_ hits: CatalogHits, excluding ownedKeys: Set<String> = []) -> [PaletteCommand] {
        func albumItem(_ h: CatalogHit, title: String) -> AlbumItem {
            AlbumItem(id: 3_000_000 + abs("\(h.artist.lowercased())|\(title.lowercased())".hashValue % 800_000), title: title, artist: h.artist, year: h.year ?? 0,
                      genre: "", format: "", owned: false, hue: LibraryModel.hue(for: title), releaseGroupMBID: h.releaseGroupMBID)
        }
        var out: [PaletteCommand] = []
        var artistsSeen = Set<String>()
        var artistCount = 0
        let artistLimit = notInLibraryLimit[.artist] ?? 3
        for h in hits.artists {
            let key = ownedKey(h.name)
            guard !ownedKeys.contains(key), artistsSeen.insert(key).inserted else { continue }
            let a = ArtistItem.catalogArtist(named: h.name)
            out.append(PaletteCommand(id: "cat-artist-\(key)", title: "Open \(h.name)", hint: "Artist", kind: .artist, action: .openArtist(a),
                                      name: h.name, detail: "Artist", artist: a, searchText: h.name, notInLibrary: true))
            artistCount += 1
            if artistCount >= artistLimit { break }
        }
        var albumsSeen = Set<String>()
        var albumCount = 0
        let albumLimit = notInLibraryLimit[.album] ?? 4
        for h in hits.albums {
            let key = ownedKey(h.artist, h.name)
            guard !ownedKeys.contains(key), albumsSeen.insert(key).inserted else { continue }
            let a = albumItem(h, title: h.name)
            out.append(PaletteCommand(id: "cat-album-\(key)", title: "Open \(h.name) · \(h.artist)", hint: "Album", kind: .album, action: .openAlbum(a),
                                      name: h.name, detail: [h.artist, h.year.map(String.init) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), album: a,
                                      secondary: .get(a), secondaryLabel: "Get", searchText: "\(h.name) \(h.artist)", notInLibrary: true))
            albumCount += 1
            if albumCount >= albumLimit { break }
        }
        var songsSeen = Set<String>()
        var songCount = 0
        let songLimit = notInLibraryLimit[.song] ?? 3
        for h in hits.songs where !h.album.isEmpty && !ownedKeys.contains(ownedKey(h.artist, h.album)) {
            let key = ownedKey(h.artist, h.album, h.name)
            guard songsSeen.insert(key).inserted else { continue }
            let a = albumItem(h, title: h.album)
            out.append(PaletteCommand(id: "cat-song-\(key)", title: "Open \(h.name) · \(h.artist)", hint: "Track", kind: .song, action: .openAlbum(a),
                                      name: h.name, detail: "\(h.artist) — \(h.album)", album: a, searchText: "\(h.name) \(h.artist) \(h.album)", notInLibrary: true))
            songCount += 1
            if songCount >= songLimit { break }
        }
        return out
    }

    /// Most rows of each kind under "Not in your library".
    static let notInLibraryLimit = [PaletteCommand.Kind.artist: 3, .album: 4, .song: 3]

    /// Names compared without case, accents or punctuation, so a server spelling still matches the library's.
    static func ownedKey(_ parts: String...) -> String { parts.map(fold).joined(separator: "|") }

    static func fold(_ s: String) -> String { LibrarySearch.fold(s) }

    /// 0 = no match. Higher is better: exact match, then starts with the query (ignoring leading "the "), then a word
    /// starts with it, then it appears inside, then its letters appear in order. Every word of the query must match somewhere.
    static func score(_ title: String, query: String) -> Int {
        let folded = fold(query)
        return score(foldedTitle: fold(title), fullQuery: folded, words: folded.split(separator: " "))
    }

    private static func score(foldedTitle t: String, fullQuery: String, words query: [Substring]) -> Int {
        guard !query.isEmpty else { return 1 }
        let stripped = t.hasPrefix("the ") ? String(t.dropFirst(4)) : t
        let words = t.split(separator: " ")
        var total = 0
        if t == fullQuery || stripped == fullQuery { total += 20 }
        for part in query {
            if t.hasPrefix(part) || stripped.hasPrefix(part) || words.first?.hasPrefix(part) == true { total += 40 }
            else if words.contains(where: { $0.hasPrefix(part) }) { total += 30 }
            else if t.contains(part) { total += 20 }
            else if t.count <= 20, isSubsequence(part, of: t) { total += 5 }      // letters in order: short names only, or everything matches
            else { return 0 }
        }
        return total
    }

    private static func isSubsequence(_ small: Substring, of big: String) -> Bool {
        var it = big.makeIterator()
        return small.allSatisfy { ch in while let c = it.next() { if c == ch { return true } }; return false }
    }

    /// Most rows listed under each heading.
    static let perSection = [PaletteCommand.Kind.artist: 4, .album: 5, .song: 5, .screen: 4, .playback: 4]

    /// With no query: screens and playback. With one: the best matches, grouped as artists, albums, songs, then pages and
    /// settings (playback commands count with pages), then what the Librarian found beyond the library.
    static func results(query: String, playing: Bool, albums: [AlbumItem], artists: [ArtistItem], songs rows: [SongRow] = [], catalog: CatalogHits = CatalogHits(), server: LibrarySearchResults = LibrarySearchResults(), limit: Int = 9) -> [PaletteCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let fixed = fixed(playing: playing)
        if trimmed.isEmpty { return Array(fixed.prefix(limit)) }
        let foldedQuery = fold(trimmed)
        let queryWords = foldedQuery.split(separator: " ")
        guard !queryWords.isEmpty else { return Array(fixed.prefix(limit)) }

        var scored: [(Int, Int, PaletteCommand)] = []
        var order = 0
        var seenAlbums = Set<String>()
        var seenAlbumIDs = Set<String>()
        var seenArtistIDs = Set<String>()
        var seenSongIDs = Set<String>()
        var known = Set<String>()
        known.reserveCapacity(artists.count + albums.count)

        for (index, a) in (server.albums + albums).enumerated() {
            if Task.isCancelled { return [] }
            let artistFold = fold(a.artist)
            let titleFold = fold(a.title)
            let key = "\(artistFold)|\(titleFold)"
            known.insert(key)
            let fromServer = index < server.albums.count
            if let id = a.remoteID, !seenAlbumIDs.insert(id).inserted { continue }
            let newName = seenAlbums.insert("\(a.artist.lowercased())|\(a.title.lowercased())").inserted
            guard fromServer || newName else { continue }
            let foldedText = titleFold.isEmpty ? artistFold : (artistFold.isEmpty ? titleFold : "\(titleFold) \(artistFold)")
            let s = fromServer ? Int.max - index : score(foldedTitle: foldedText, fullQuery: foldedQuery, words: queryWords)
            if s > 0 {
                let cmd = PaletteCommand(
                    id: "open-album-\(a.remoteID ?? "\(a.id)-\(a.title)")", title: "Open \(a.title) · \(a.artist)", hint: "Album", kind: .album, action: .openAlbum(a),
                    name: a.title, detail: [a.artist, a.year > 0 ? String(a.year) : ""].filter { !$0.isEmpty }.joined(separator: " · "), album: a,
                    secondary: a.owned ? .play(a) : .get(a), secondaryLabel: a.owned ? "Play" : "Get",
                    searchText: "\(a.title) \(a.artist)", notInLibrary: !a.owned)
                scored.append((s, order, cmd))
            }
            order += 1
        }
        for (index, a) in (server.artists + artists).enumerated() {
            if Task.isCancelled { return [] }
            let nameFold = fold(a.name)
            known.insert(nameFold)
            if let id = a.remoteID, !seenArtistIDs.insert(id).inserted { continue }
            let s = index < server.artists.count ? Int.max - index : score(foldedTitle: nameFold, fullQuery: foldedQuery, words: queryWords)
            if s > 0 {
                let cmd = PaletteCommand(
                    id: "artist-\(a.remoteID ?? "\(a.id)-\(a.name)")", title: "Open \(a.name)", hint: "Artist", kind: .artist, action: .openArtist(a),
                    name: a.name, detail: a.albumCount == 1 ? "1 album" : "\(a.albumCount) albums", artist: a, searchText: a.name)
                scored.append((s, order, cmd))
            }
            order += 1
        }
        for (index, row) in (server.songs + rows).enumerated() {
            if Task.isCancelled { return [] }
            guard let id = row.remoteID, seenSongIDs.insert(id).inserted else { continue }
            let searchText = "\(row.title) \(row.artist) \(row.albumItem.title)"
            let s = index < server.songs.count ? Int.max - index : score(foldedTitle: fold(searchText), fullQuery: foldedQuery, words: queryWords)
            if s > 0 {
                let cmd = PaletteCommand(
                    id: "song-\(id)", title: "Open \(row.title) · \(row.artist)", hint: "Track", kind: .song, action: .openSong(row),
                    name: row.title, detail: "\(row.artist) — \(row.albumItem.title)", song: row, secondary: .playSong(row), secondaryLabel: "Play",
                    searchText: searchText)
                scored.append((s, order, cmd))
            }
            order += 1
        }
        for c in fixed {
            let s = score(foldedTitle: fold(c.searchText.isEmpty ? c.title : c.searchText), fullQuery: foldedQuery, words: queryWords)
            if s > 0 { scored.append((s, order, c)) }
            order += 1
        }

        let sorted = scored.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }.map(\.2)
        // Three blocks: what the library holds, then music it lacks (the Librarian's picks and what its search found), then pages.
        // An album or artist the library lists is never repeated from the search.
        let lacking = sorted.filter(\.notInLibrary) + notInLibrary(catalog, excluding: known)
        func top(_ rows: [PaletteCommand], _ kinds: [PaletteCommand.Kind], _ limit: (PaletteCommand.Kind) -> Int) -> [PaletteCommand] {
            kinds.flatMap { k in Array(rows.filter { $0.kind == k }.prefix(limit(k))) }
        }
        let owned = sorted.filter { !$0.notInLibrary && $0.kind != .screen && $0.kind != .playback }
        let pages = sorted.filter { $0.kind == .screen || $0.kind == .playback }
        return top(owned, [.artist, .album, .song]) { perSection[$0] ?? 4 }
            + top(lacking, [.artist, .album, .song]) { notInLibraryLimit[$0] ?? 3 }
            + Array(pages.prefix(perSection[.screen] ?? 4))
    }
}

struct PaletteRemoteHits: Equatable, Sendable {
    var owned = LibrarySearchResults()
    var catalog = CatalogHits()
    var status: String?
    var error: String?
    var indexUnavailable: String?
    var isComplete = false
}

struct PaletteSearchRequest: Equatable, Sendable {
    let query: String
    let playing: Bool
    var library = SearchLibrarySnapshot()
    var missing: [AlbumItem] = []
    var server = LibrarySearchResults()
    var catalog = CatalogHits()
    var waitingForRemote = false

    func results() async -> [PaletteCommand] {
        await LibrarySearch.inBackground {
            var visibleServer = server
            visibleServer.albums = server.albums.filter {
                !library.dismissed.contains(AcquisitionModel.key($0)) && !library.dismissedArtists.contains($0.artist.lowercased())
            }
            return PaletteCatalog.results(query: query, playing: playing, albums: library.visibleAlbums(including: missing),
                                   artists: library.artists, catalog: catalog, server: visibleServer)
        }
    }
}

/// The palette's open state, query and highlighted row.
@MainActor
@Observable
public final class PaletteModel {
    public var isOpen = false
    public var query = "" { didSet { highlight = 0 } }
    public var highlight = 0

    public init() {}

    public func toggle() { isOpen ? close() : open() }
    public func open() { query = ""; highlight = 0; isOpen = true }
    public func close() { isOpen = false }

    func move(_ delta: Int, count: Int) {
        guard count > 0 else { highlight = 0; return }
        highlight = (highlight + delta + count) % count
    }
}
