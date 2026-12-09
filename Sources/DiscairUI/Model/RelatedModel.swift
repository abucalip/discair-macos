import DiscairCore
import DiscairLibrarian
import Foundation
import Observation

/// What the Librarian knows about the album or artist on screen: similar artists (marked owned or not) and similar
/// albums the library lacks. Loaded beside the Navidrome data; a failure leaves the section out, never a guess.
@MainActor
@Observable
public final class RelatedModel {
    public private(set) var albumArtists: [SimilarArtistEntry] = []
    public private(set) var artists: [SimilarArtistEntry] = []
    public private(set) var albums: [AlbumItem] = []
    public private(set) var loading = false
    /// Artist page: the biography and the most listened songs.
    public private(set) var bio: String?
    public private(set) var bioSource: String?
    public private(set) var topSongs: [TopSongEntry] = []
    /// Unified artist identity, credited spellings, localized bios, neighbors, portrait attribution, and archive/label links.
    public private(set) var artistIdentity: ArtistIdentityMetadata?
    /// Tracks the server lists for an album the library lacks (used when the pick came with none).
    public private(set) var tracks: [RelatedTrack] = []
    /// The album's MusicBrainz release group (album pages), which keys its artwork index; nil until the page says.
    public private(set) var releaseGroupMBID: String?
    /// Cached edition, recording, and musical work verification metadata for an owned album.
    public private(set) var editionIdentity: EditionIdentity?
    /// The artist's owned albums that have a MusicBrainz release group, in the server's order: what the artist collage looks up.
    public private(set) var ownedGroups: [CollageSource] = []
    @ObservationIgnored private var loadedFor: String?

    public init() {}

    public var ownedArtists: [SimilarArtistEntry] { artists.filter(\.owned) }
    public var otherArtists: [SimilarArtistEntry] { artists.filter { !$0.owned } }

    /// Pauses between asks. The server ends a slow page at its deadline and keeps what finished in its cache, so asking
    /// again a little later fills what was missing. Tests shorten it.
    @ObservationIgnored var retryPause: Duration = .seconds(2)
    static let attempts = 4
    /// Set while a page is still partial after every ask.
    public private(set) var incomplete = false
    /// Albums of an artist the library does not hold (unowned artist page).
    public private(set) var artistAlbums: [AlbumItem] = []
    public private(set) var essentialAlbumTitles: Set<String> = []

    public func loadAlbum(_ album: AlbumItem, librarian: LibrarianClient?, onTracks: (@MainActor ([RelatedTrack]) -> Void)? = nil) async {
        let key = "album|\(album.artist.lowercased())|\(album.title.lowercased())"
        guard let librarian else { clear(); return }
        if loadedFor == key, !incomplete { return }
        if loadedFor != key { clear() }
        loadedFor = key; loading = true; incomplete = false
        defer { loading = false; if Task.isCancelled { loadedFor = nil } }
        let year: Int? = album.year > 0 ? album.year : nil
        for attempt in 1...Self.attempts {
            var latest: AlbumPageRelated?
            var failed = false
            do {
                for try await page in librarian.albumPageStream(artist: album.artist, album: album.title, id: album.remoteID, year: year, mbid: album.releaseGroupMBID, keys: album.albumPageKeys) {
                    guard !Task.isCancelled, loadedFor == key else { return }
                    lastError = nil
                    latest = page
                    applyAlbumPage(page, onTracks: onTracks)
                }
            } catch {
                failed = true
                lastError = ((error as? DiscairError)?.summary) ?? "The Librarian did not answer."
            }
            if Task.isCancelled || loadedFor != key { return }
            if let page = latest, !failed, !page.partial {
                incomplete = false
                return
            }
            incomplete = true
            if attempt < Self.attempts {
                try? await Task.sleep(for: retryPause)
                if Task.isCancelled || loadedFor != key { return }
            }
        }
    }

    private func applyAlbumPage(_ page: AlbumPageRelated, onTracks: (@MainActor ([RelatedTrack]) -> Void)?) {
        if !page.albumArtists.isEmpty { albumArtists = Self.cleaned(page.albumArtists) }
        if !page.similarArtists.isEmpty { artists = Self.cleaned(page.similarArtists) }
        if !page.similarAlbums.isEmpty {
            albums = page.similarAlbums.enumerated().map { i, a in
                AlbumItem(id: 7000 + i, title: a.name, artist: a.artist, year: a.year ?? 0, genre: "", format: "", owned: false, hue: LibraryModel.hue(for: a.name), releaseGroupMBID: a.releaseGroupMBID)
            }
        }
        if !page.tracks.isEmpty, page.tracks != tracks {
            tracks = page.tracks
            onTracks?(page.tracks)
        }
        if let rg = page.releaseGroupMBID { releaseGroupMBID = rg }
        if let edition = page.editionIdentity { editionIdentity = edition }
    }

    public func loadArtist(name: String, remoteID: String?, artistKey: String? = nil, librarian: LibrarianClient?) async {
        let key = "artist|\(name.lowercased())"
        guard let librarian else { clear(); return }
        if loadedFor == key, !incomplete { return }
        if loadedFor != key { clear() }
        loadedFor = key; loading = true; incomplete = false
        defer { loading = false; if Task.isCancelled { loadedFor = nil } }
        var previousAlbums: [ArtistAlbumEntry] = []
        for attempt in 1...Self.attempts {
            guard let page = await ask({ try await librarian.artistPage(name: name, id: remoteID, key: artistKey) }) else {
                if attempt == Self.attempts { incomplete = true }
                else { try? await Task.sleep(for: retryPause) }
                if Task.isCancelled { return }
                continue
            }
            guard !Task.isCancelled, loadedFor == key else { return }
            // Keep what an earlier ask already brought; a later ask only adds.
            if !page.similar.isEmpty { artists = Self.cleaned(page.similar) }
            if let b = page.bio { bio = b; bioSource = page.bioSource }
            if !page.topSongs.isEmpty { topSongs = page.topSongs }
            if let idMeta = page.identity { artistIdentity = idMeta }
            if !page.albums.isEmpty, page.albums != previousAlbums {
                previousAlbums = page.albums
                let groups = page.albums.compactMap { a -> CollageSource? in
                    guard a.owned, let rg = a.releaseGroupMBID else { return nil }
                    return CollageSource(title: a.name, rgid: rg)
                }
                if !groups.isEmpty { ownedGroups = groups }
                let notHeld = page.albums.filter { !$0.owned }
                essentialAlbumTitles = Set(page.albums.filter(\.essential).map { AppState.albumTitleKey($0.name) })
                artistAlbums = notHeld.enumerated().map { i, a in
                    AlbumItem(id: 7500 + i, title: a.name, artist: name, year: a.year ?? 0, genre: "", format: "", owned: false, hue: LibraryModel.hue(for: a.name), releaseGroupMBID: a.releaseGroupMBID, essential: a.essential)
                }
            }
            if !page.partial { incomplete = false; return }
            incomplete = true
            if attempt < Self.attempts { try? await Task.sleep(for: retryPause); if Task.isCancelled { return } }
        }
    }

    /// What the Librarian said when the last ask failed (shown under the page so a missing section is explained).
    public private(set) var lastError: String?

    private func ask<T>(_ call: () async throws -> T) async -> T? {
        do { let v = try await call(); lastError = nil; return v }
        catch { lastError = ((error as? DiscairError)?.summary) ?? "The Librarian did not answer."; return nil }
    }

    public func clear() { releaseGroupMBID = nil; editionIdentity = nil; artistIdentity = nil; ownedGroups = []; albumArtists = []; artists = []; albums = []; tracks = []; bio = nil; bioSource = nil; topSongs = []; artistAlbums = []; essentialAlbumTitles = []; incomplete = false; loadedFor = nil }

    /// Test and preview seam for setting artist identity or edition identity directly.
    public func showIdentity(artist: ArtistIdentityMetadata? = nil, edition: EditionIdentity? = nil) {
        if let artist { artistIdentity = artist }
        if let edition { editionIdentity = edition }
    }

    /// Update an owner artist-identity decision (`same`, `different`, or `automatic`) and refresh the current artist page.
    public func updateArtistIdentity(
        artistID: String,
        otherID: String,
        action: ArtistIdentityDecisionAction,
        canonicalID: String? = nil,
        artistName: String,
        librarian: LibrarianClient?
    ) async throws -> ArtistIdentityDecisionResponse {
        guard let librarian else { throw DiscairError.unauthorised(message: "Sign in to Librarian first.") }
        let response = try await librarian.setArtistIdentity(
            artistID: artistID, otherID: otherID, action: action, canonicalID: canonicalID
        )
        loadedFor = nil
        await loadArtist(name: artistName, remoteID: response.canonicalID ?? artistID, librarian: librarian)
        return response
    }

    /// Update or clear the owner's Discogs artist ID anchor and refresh the current artist page.
    public func updateArtistDiscogsAnchor(
        artistID: String,
        discogsID: String?,
        artistName: String,
        librarian: LibrarianClient?
    ) async throws -> ArtistDiscogsAnchorResponse {
        guard let librarian else { throw DiscairError.unauthorised(message: "Sign in to Librarian first.") }
        let response = try await librarian.setArtistDiscogsAnchor(artistID: artistID, discogsID: discogsID)
        loadedFor = nil
        await loadArtist(name: artistName, remoteID: artistID, librarian: librarian)
        return response
    }

    /// Entries with a name, once each.
    static func cleaned(_ list: [SimilarArtistEntry]) -> [SimilarArtistEntry] {
        var seen = Set<String>()
        return list.filter { !$0.name.isEmpty && seen.insert($0.name.lowercased()).inserted }
    }
}
