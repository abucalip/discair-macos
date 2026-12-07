import DiscairLibrarian
import Foundation
import Observation

@MainActor @Observable
final class GenreModel {
    enum Phase: Equatable { case idle, loading, loaded, failed }
    enum AlbumFilter { case inLibrary, all }
    enum AlbumSort { case popular, year, alphabetical }

    private(set) var phase = Phase.idle
    private(set) var page: GenrePage?
    private(set) var error: Error?
    var albumFilter = AlbumFilter.inLibrary
    var albumSort = AlbumSort.popular

    private let fetch: (String) async throws -> GenrePage
    @ObservationIgnored private var requestID = UUID()

    convenience init(client: LibrarianClient) {
        self.init(fetch: client.genre(tag:))
    }

    init(fetch: @escaping (String) async throws -> GenrePage) {
        self.fetch = fetch
    }

    var isPartial: Bool { page?.done.partial == true }
    var artists: [GenrePage.Artist] { page?.sections.artists.items ?? [] }

    var albums: [GenrePage.Album] {
        let items = page?.sections.albums.items ?? []
        let filtered = albumFilter == .inLibrary ? items.filter(\.owned) : items
        switch albumSort {
        case .popular:
            return filtered
        case .year:
            return filtered.sorted { ($0.year ?? Int.min) > ($1.year ?? Int.min) }
        case .alphabetical:
            return filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    func load(tag: String) async {
        guard !Task.isCancelled else { return }
        let id = UUID()
        requestID = id
        page = nil
        error = nil
        phase = .loading

        do {
            let result = try await fetch(tag)
            guard requestID == id else { return }
            try Task.checkCancellation()
            page = result
            phase = .loaded
        } catch is CancellationError {
            if requestID == id { phase = .idle }
        } catch {
            guard requestID == id else { return }
            if Task.isCancelled {
                phase = .idle
                return
            }
            self.error = error
            phase = .failed
        }
    }
}
