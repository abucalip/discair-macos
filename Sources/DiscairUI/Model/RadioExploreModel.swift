import DiscairLibrarian
import Foundation
import Observation

/// The server owns directory filtering, ordering and station identity.
@MainActor @Observable
final class RadioExploreModel {
    struct Filters: Equatable {
        var query = ""
        var tag: String?
        var countryCode: String?
        var language: String?
        var bitrateMin = 0
        var relayReady = true
        var sort = RadioExploreSort.trend

        var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
        var active: Bool {
            !searchText.isEmpty || tag != nil || countryCode != nil || language != nil ||
                bitrateMin != 0 || !relayReady || sort != .trend
        }
    }

    enum Phase: Equatable { case idle, loading, loaded, failed }

    private(set) var hub: RadioExploreHub?
    private(set) var facets: RadioExploreFacets?
    private(set) var hubPhase = Phase.idle
    private(set) var resultsPhase = Phase.idle
    private(set) var filters = Filters()
    private(set) var items: [RadioExploreStation] = []
    private(set) var hasMore = false
    private(set) var selection: RadioExploreStation?
    private(set) var actionNote: String?
    private(set) var actionStationID: String?

    private let stations: StationsModel
    private var adding: Set<String> = []
    private var addedIDs: [String: String] = [:]
    @ObservationIgnored private var librarian: LibrarianClient?
    @ObservationIgnored private var scope = UUID()
    @ObservationIgnored private var hubTask: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var nextOffset = 0
    private static let pageSize = 30

    init(stations: StationsModel) { self.stations = stations }

    func configure(librarian: LibrarianClient?) {
        self.librarian = librarian
        cancelReads()
        scope = UUID()
        hub = nil
        facets = nil
        hubPhase = .idle
        filters = Filters()
        resetResults()
        selection = nil
        actionNote = nil
        adding.removeAll()
        addedIDs.removeAll()
    }

    func cancelReads() {
        hubTask?.cancel()
        hubTask = nil
        searchTask?.cancel()
        searchTask = nil
        if hubPhase == .loading { hubPhase = hub == nil ? .idle : .loaded }
        if resultsPhase == .loading { resultsPhase = nextOffset == 0 ? .idle : .loaded }
    }

    @discardableResult
    func loadHub() -> Task<Void, Never>? {
        if let hubTask { return hubTask }
        guard let librarian else { return nil }
        hubPhase = .loading
        hubTask = Task {
            defer { if !Task.isCancelled { hubTask = nil } }
            do {
                async let directory = librarian.radioExploreHub()
                async let choices = librarian.radioExploreFacets()
                let (hub, facets) = try await (directory, choices)
                guard !Task.isCancelled else { return }
                self.hub = hub
                self.facets = facets
                hubPhase = .loaded
                if !filters.active && selection == nil { select(firstHubStation) }
            } catch {
                if !Task.isCancelled { hubPhase = .failed }
            }
        }
        return hubTask
    }

    private var firstHubStation: RadioExploreStation? { hub?.trending.first ?? hub?.highBitrate.first }

    private static let shortCountryNames = [
        "BO": "Bolivia",
        "CD": "DR Congo",
        "CZ": "Czechia",
        "GB": "UK",
        "IR": "Iran",
        "KP": "North Korea",
        "KR": "South Korea",
        "MD": "Moldova",
        "RU": "Russia",
        "SY": "Syria",
        "TW": "Taiwan",
        "TZ": "Tanzania",
        "US": "USA",
        "VE": "Venezuela",
        "VN": "Vietnam",
    ]

    static func countryDisplayName(_ name: String, code: String?) -> String {
        guard let code else { return name }
        return shortCountryNames[code.uppercased()] ?? name
    }

    @discardableResult
    func updateFilter<Value>(_ keyPath: WritableKeyPath<Filters, Value>, to value: Value) -> Task<Void, Never>? {
        var updated = filters
        updated[keyPath: keyPath] = value
        return setFilters(updated)
    }

    @discardableResult
    func setFilters(_ newValue: Filters) -> Task<Void, Never>? {
        let previous = filters
        filters = newValue
        guard previous != filters else { return searchTask }
        searchTask?.cancel()
        searchTask = nil
        resetResults()
        select(filters.active ? nil : firstHubStation)
        guard filters.active else { return nil }
        return loadResults(debounce: previous.searchText != filters.searchText)
    }

    private func resetResults() {
        items = []
        hasMore = false
        nextOffset = 0
        resultsPhase = .idle
    }

    /// Also retries the failed page, preserving earlier pages and the inspector selection.
    @discardableResult
    func loadResults(debounce: Bool = false) -> Task<Void, Never>? {
        if let searchTask { return searchTask }
        guard let librarian, filters.active, nextOffset == 0 || hasMore else { return nil }
        let filters = filters, offset = nextOffset
        resultsPhase = .loading
        searchTask = Task {
            defer { if !Task.isCancelled { searchTask = nil } }
            do {
                if debounce { try await Task.sleep(for: .milliseconds(300)) }
                try Task.checkCancellation()
                let page = try await librarian.radioExploreSearch(
                    q: filters.searchText.isEmpty ? nil : filters.searchText, tag: filters.tag,
                    countryCode: filters.countryCode, language: filters.language, bitrateMin: filters.bitrateMin,
                    relayReady: filters.relayReady, sort: filters.sort, limit: Self.pageSize, offset: offset)
                guard !Task.isCancelled else { return }
                var seen = Set(items.map(\.stationUUID))
                items += page.items.filter { seen.insert($0.stationUUID).inserted }
                // Relay filtering happens after the directory page is read, so even an empty page can advance.
                nextOffset = offset + Self.pageSize
                hasMore = page.hasMore
                resultsPhase = .loaded
                if selection == nil { select(items.first) }
            } catch {
                if !Task.isCancelled { resultsPhase = .failed }
            }
        }
        return searchTask
    }

    func select(_ station: RadioExploreStation?) { selection = station }

    /// Selects a visible station and returns the audition target for the player.
    @discardableResult
    func surpriseMe() -> RadioExploreStation? {
        let candidates = filters.active ? items : (hub?.trending ?? []) + (hub?.highBitrate ?? [])
        var seen: Set<String> = []
        let station = candidates.filter { seen.insert($0.stationUUID).inserted }.randomElement()
        if let station { select(station) }
        return station
    }

    func alreadyAdded(_ station: RadioExploreStation) -> Bool {
        if adding.contains(station.stationUUID) { return true }
        if let id = addedIDs[station.stationUUID] {
            // A confirmed add survives a failed list refresh. Later successful reads also reflect removals.
            return stations.phase != .loaded || stations.stations.contains { $0.id == id }
        }
        return station.alreadyAdded
    }

    func add(_ station: RadioExploreStation, enableRelay: Bool = true, autoTag: Bool = true) async {
        guard let librarian, !alreadyAdded(station) else { return }
        let id = station.stationUUID, scope = scope
        adding.insert(id)
        actionStationID = id
        actionNote = nil
        defer { if self.scope == scope { adding.remove(id) } }
        do {
            let result = try await librarian.radioExploreAdd(stationUUID: id, enableRelay: enableRelay && !station.hls,
                                                            autoTag: autoTag)
            guard self.scope == scope else { return }
            addedIDs[id] = result.station.id
            if actionStationID == id { actionNote = result.relayNote }
            await stations.reload(afterWrite: true)
        } catch {
            if self.scope == scope, actionStationID == id { actionNote = StationsModel.message(error) }
        }
    }
}
