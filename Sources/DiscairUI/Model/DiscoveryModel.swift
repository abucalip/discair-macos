import DiscairCore
import DiscairLibrarian
import Foundation
import Observation

/// The Discover lists. The Librarian ranks; this only fetches and shows them in the order received.
@MainActor
@Observable
public final class DiscoveryModel {
    public enum Kind: String, CaseIterable, Sendable, Identifiable {
        case personal, classics, newReleases = "new_releases", saved = "for_me"
        public var id: String { rawValue }
        public var title: String {
            switch self { case .personal: "For you"; case .classics: "Classics"; case .newReleases: "New releases"; case .saved: "Saved" }
        }
        var emptyText: String {
            switch self {
            case .saved: "Nothing saved yet. Save an album from any list and it appears here."
            default: "No saved list yet."
            }
        }
    }

    public enum Phase: Equatable, Sendable { case idle, loading, loaded, failed(String) }

    public struct Page: Equatable {
        public var phase: Phase = .idle
        public var albums: [AlbumItem] = []
        /// The server's words for an empty list.
        public var message: String?
        public var building = false
    }

    public private(set) var pages: [Kind: Page] = [:]
    public var selected: Kind = .personal
    // A nil Fresh Releases view selects the original MusicBrainz list.
    var freshView: FreshReleaseView?
    var freshType: FreshReleaseType?
    private(set) var connectionRevision = UUID()
    private var freshRevision = UUID()
    private var freshResult: (request: FreshRequest, page: FreshPage)?

    struct FreshRequest: Equatable {
        let view: FreshReleaseView
        let type: FreshReleaseType?
        let revision: UUID
    }

    enum FreshPage {
        case loading, loaded(FreshReleases), failed(String)
    }

    var freshRequest: FreshRequest? {
        freshView.map { FreshRequest(view: $0, type: freshType, revision: freshRevision) }
    }

    var freshPage: FreshPage {
        guard let freshResult, freshResult.request == freshRequest else { return .loading }
        return freshResult.page
    }

    /// The row under the pointer (Discover's covers peek opens while it is hovered).
    public var hoveredAlbum: Int?
    private var librarian: LibrarianClient?

    public init() {}

    public func configure(librarian: LibrarianClient?) {
        self.librarian = librarian
        connectionRevision = UUID()
        pages = [:]
        freshResult = nil
        reloadFreshReleases()
    }

    func reloadFreshReleases() { freshRevision = UUID() }

    func loadFreshReleases(_ request: FreshRequest) async {
        guard request == freshRequest, !Task.isCancelled else { return }
        guard let librarian else {
            freshResult = (request, .failed("Connect to Librarian in Settings to load Fresh Releases."))
            return
        }
        freshResult = (request, .loading)
        let page: FreshPage
        do {
            page = .loaded(try await librarian.freshReleases(view: request.view, releaseType: request.type))
        } catch DiscairError.server(status: 404, message: _) {
            page = .failed("Fresh Releases are unavailable on this server.")
        } catch let error as DiscairError {
            page = .failed(AcquisitionModel.text(error))
        } catch {
            page = .failed(ErrorMapping.map(error).summary)
        }
        guard request == freshRequest, !Task.isCancelled else { return }
        freshResult = (request, page)
    }

    static func album(for release: FreshRelease) -> AlbumItem {
        let albumID = release.owned == true ? release.albumID : nil
        return AlbumItem(
            id: release.id.hashValue & Int.max, title: release.album, artist: release.artist,
            year: Int(release.releaseDate.prefix(4)) ?? 0, genre: "", format: "",
            owned: albumID != nil, hue: LibraryModel.hue(for: release.album),
            remoteID: albumID, coverArt: albumID.map { "al-\($0)" }, releaseGroupMBID: release.releaseGroupMBID,
            acquisitionRestricted: release.upcoming || release.owned != false || !release.acquisitionAvailable
        )
    }

    public func page(_ k: Kind) -> Page { pages[k] ?? Page() }

    /// Screenshot tests and previews show sample lists without a server.
    func show(_ k: Kind, _ albums: [AlbumItem], message: String? = nil) {
        pages[k] = Page(phase: .loaded, albums: albums, message: message)
    }

    /// Loads a list once; `force` re-reads it (Try again, after building).
    public func load(_ k: Kind, force: Bool = false) async {
        guard let librarian else { return }
        if !force, page(k).phase == .loaded || page(k).phase == .loading { return }
        let revision = connectionRevision
        var p = page(k); p.phase = .loading; pages[k] = p
        do {
            let list = try await librarian.discoveryList(k.rawValue)
            guard revision == connectionRevision else { return }
            let albums = list.items.enumerated().map { entry -> AlbumItem in
                var album = LibraryModel.item(entry.element, index: 8000 + entry.offset)
                album.releaseGroupMBID = Self.peekReleaseGroup(k, entry.element)
                return album
            }
            pages[k] = Page(phase: .loaded, albums: albums, message: albums.isEmpty ? (list.message ?? k.emptyText) : nil)
        } catch let e as DiscairError {
            guard revision == connectionRevision else { return }
            pages[k] = Page(phase: .failed(AcquisitionModel.text(e)))
        } catch {
            guard revision == connectionRevision else { return }
            pages[k] = Page(phase: .failed(ErrorMapping.map(error).summary))
        }
    }

    /// The release group a row's covers are looked up by (idea 9): `mbid` on new releases, `release_group_mbid` elsewhere.
    /// Only a well-formed UUID is kept, so nothing else reaches the server.
    static func peekReleaseGroup(_ k: Kind, _ pick: DashboardPick) -> String? {
        let raw = pick.releaseGroupMBID ?? (k == .newReleases ? pick.mbid : nil)
        guard let raw, let id = UUID(uuidString: raw.trimmingCharacters(in: .whitespaces)) else { return nil }
        return id.uuidString.lowercased()
    }

    /// "Build this list": asks the Librarian to make it, then reads it. Not offered for Saved.
    public func build(_ k: Kind) async {
        guard let librarian, k != .saved else { return }
        let revision = connectionRevision
        var p = page(k); p.building = true; pages[k] = p
        do { try await librarian.refreshDiscoveryList(k.rawValue) }
        catch let e as DiscairError {
            guard revision == connectionRevision else { return }
            pages[k] = Page(phase: .failed("Could not build this list: " + AcquisitionModel.text(e)))
            return
        } catch {
            guard revision == connectionRevision else { return }
            pages[k] = Page(phase: .failed("Could not build this list."))
            return
        }
        guard revision == connectionRevision else { return }
        await load(k, force: true)
    }
}
