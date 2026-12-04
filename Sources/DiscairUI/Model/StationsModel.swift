import DiscairCore
import DiscairLibrarian
import Foundation
import Observation

/// What the stations model asks of the Librarian. `LibrarianClient` is the real one; tests pass a fake.
public protocol StationsSource: Sendable {
    func radioStations() async throws -> [RadioStation]
    func radioNowAll() async throws -> RadioNowAll
    func setRadioFavourite(station: String, on: Bool) async throws
    func setRadioTags(station: String, tags: [String]) async throws
}
extension LibrarianClient: StationsSource {}

/// The station list, live titles and presentation filters behind the Radio page.
@MainActor
@Observable
public final class StationsModel {
    public enum Phase: Equatable {
        case idle, loading, loaded
        /// The list could not be read. `retryable` is false only for an address the app refuses.
        case failed(message: String, retryable: Bool)
    }

    public private(set) var stations: [RadioStation] = []
    /// The live song by station id, from `GET /api/radio/now`. Only relayed stations with a listener appear.
    public private(set) var nowByID: [String: RadioNow] = [:]
    public private(set) var phase: Phase = .idle
    /// The page's two views (S2-3 item 4): the station list, or every heard song.
    public enum Pane: String, CaseIterable, Sendable { case stations = "Stations", explore = "Explore", heard = "Heard" }
    public var pane: Pane = .stations
    /// The chosen tag, if any. All and Favourites clear it.
    public private(set) var tagFilter: String?
    private(set) var favouritesOnly = false
    enum Sort: String, CaseIterable {
        case recent = "Recent", name = "Name", mostPlayed = "Most played"
    }
    var sort: Sort = .recent
    enum Layout: String, CaseIterable {
        case grid = "Grid", list = "List"
    }
    var layout: Layout = .grid
    /// The server's sentence after a refused favourite or tag change; cleared by the next successful one.
    public private(set) var actionNote: String?
    public private(set) var loadedAt: Date?

    /// True while the Radio page is on screen and the window is shown. Polling runs only then (S2.5).
    public private(set) var pageVisible = false

    // Request budget (S2.5): the list at most once a minute, live titles every 15 s.
    public static let listInterval: TimeInterval = 60
    public static let nowInterval: TimeInterval = 15

    @ObservationIgnored private var source: (any StationsSource)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var historyKey: String?
    @ObservationIgnored private var localPlayback: [String: Double] = [:]
    @ObservationIgnored private var playCountKey: String?
    @ObservationIgnored private var lastCountedPlayback: (id: String, startedAt: Date)?
    private var playCounts: [String: Int] = [:]
    @ObservationIgnored private var listGeneration = UUID()
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private let pause: @Sendable (TimeInterval) async -> Void
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var listRequest: UUID?
    @ObservationIgnored private var nowBusy = false
    /// Changes shown but not yet confirmed, by station id. A reload that arrives meanwhile must not undo them.
    @ObservationIgnored private var pendingFavourite: [String: Bool] = [:]
    @ObservationIgnored private var pendingTags: [String: [String]] = [:]

    public init(defaults: UserDefaults = .standard, clock: @escaping @Sendable () -> Date = { Date() },
                pause: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) }) {
        self.defaults = defaults
        self.clock = clock
        self.pause = pause
    }

    public func configure(source: (any StationsSource)?, historyScope: String? = nil) {
        self.source = source
        let key = historyScope.map { "discair.radio.stationPlayback.\($0)" }
        if source == nil || historyKey != key {
            stop()
            listGeneration = UUID()
            listRequest = nil
            nowBusy = false
            historyKey = key
            localPlayback = key.flatMap { defaults.dictionary(forKey: $0) as? [String: Double] } ?? [:]
            playCountKey = historyScope.map { "discair.radio.stationPlayCounts.\($0)" }
            playCounts = playCountKey.flatMap { defaults.dictionary(forKey: $0) as? [String: Int] } ?? [:]
            lastCountedPlayback = nil
            stations = []; nowByID = [:]; phase = .idle; loadedAt = nil
        }
        if pageVisible { startPolling() }
    }

    /// A station can be heard even when the server has no song to log for it.
    func recordPlayback(stationID: String, startedAt: Date) {
        if lastCountedPlayback?.id != stationID || lastCountedPlayback?.startedAt != startedAt {
            lastCountedPlayback = (stationID, startedAt)
            playCounts[stationID, default: 0] += 1
            if let playCountKey { defaults.set(playCounts, forKey: playCountKey) }
        }
        let timestamp = clock().timeIntervalSince1970
        guard localPlayback[stationID].map({ $0 < timestamp }) ?? true else { return }
        localPlayback[stationID] = timestamp
        if let historyKey { defaults.set(localPlayback, forKey: historyKey) }
        update(stationID) { self.includingLocalPlayback($0) }
    }

    private func includingLocalPlayback(_ station: RadioStation) -> RadioStation {
        guard let local = localPlayback[station.id], station.lastPlayedAt.map({ $0 < local }) ?? true else { return station }
        return station.replacing(lastPlayedAt: local)
    }

    // MARK: What the page reads

    static let maximumInlineTags = 5
    var tagChips: [StationRules.Chip] { Array(StationRules.chips(for: stations).dropFirst()) }

    static func splitTags(_ tags: [StationRules.Chip], limit: Int)
        -> (visible: ArraySlice<StationRules.Chip>, overflow: ArraySlice<StationRules.Chip>) {
        (tags.prefix(limit), tags.dropFirst(limit))
    }

    public var visibleStations: [RadioStation] {
        let filtered = favouritesOnly ? favourites : StationRules.filter(stations, tag: tagFilter)
        return filtered.sorted { first, second in
            if sort == .mostPlayed {
                let firstCount = playCounts[first.id, default: 0]
                let secondCount = playCounts[second.id, default: 0]
                if firstCount != secondCount { return firstCount > secondCount }
            }
            if sort != .name, first.lastPlayedAt != second.lastPlayedAt {
                guard let firstPlayed = first.lastPlayedAt else { return false }
                return second.lastPlayedAt.map { firstPlayed > $0 } ?? true
            }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
    }
    /// Visible stations partitioned into Favourites and All stations, preserving active filter and sort order.
    struct Partition: Equatable {
        let favourites: [RadioStation]
        let others: [RadioStation]

        var ordered: [RadioStation] { favourites + others }
        var isEmpty: Bool { favourites.isEmpty && others.isEmpty }
    }

    var partitionedVisibleStations: Partition {
        let shown = visibleStations
        return Partition(
            favourites: shown.filter(\.favourite),
            others: shown.filter { !$0.favourite }
        )
    }

    /// "No stations yet": the list was read and is empty.
    public var isEmpty: Bool { phase == .loaded && stations.isEmpty }
    public var isLoading: Bool { phase == .loading }
    public var favourites: [RadioStation] { stations.filter(\.favourite) }

    func status(for station: RadioStation) -> StationRules.Status {
        StationRules.status(for: station, now: nowByID[station.id], at: clock())
    }

    func shortLastPlayed(for station: RadioStation) -> String {
        StationRules.shortPlayedText(station.lastPlayedAt, at: clock())
    }

    public func select(tag: String?) {
        favouritesOnly = false
        guard let tag else { tagFilter = nil; return }
        tagFilter = hasTag(tag) ? tag : nil
    }

    func selectFavourites() {
        tagFilter = nil
        favouritesOnly = true
    }

    private func hasTag(_ tag: String) -> Bool {
        stations.contains { StationRules.matchesTag($0, key: tag.lowercased()) }
    }

    // MARK: Visibility and polling

    public func setPageVisible(_ visible: Bool) {
        guard visible != pageVisible else { return }
        pageVisible = visible
        visible ? startPolling() : stop()
    }

    private func startPolling() {
        guard source != nil, pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                await self.pause(Self.nowInterval)
            }
        }
    }

    private func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// One round of the poll: the list when a minute has passed (or was never read), the live titles when 15 s have.
    /// A slow answer is never stacked with a second request of the same kind. Public so a test can drive the clock.
    public func tick() async {
        guard pageVisible, source != nil else { return }
        let now = clock()
        let listDue = loadedAt.map { now.timeIntervalSince($0) >= Self.listInterval } ?? true
        async let list: Void = listDue ? reload() : ()
        async let live: Void = refreshNow()
        _ = await (list, live)
    }

    // MARK: Loading

    /// Reads the list. Keeps what is on screen when the read fails, and says so.
    public func reload() async {
        await reload(afterWrite: false)
    }

    /// A write requires a fresh read even if a poll that began before the write is still running.
    func reload(afterWrite: Bool) async {
        guard let source, afterWrite || listRequest == nil else { return }
        let request = UUID()
        listRequest = request
        defer { if listRequest == request { listRequest = nil } }
        if stations.isEmpty { phase = .loading }
        do {
            let list = try await source.radioStations()
            guard listRequest == request else { return }
            stations = applyPending(to: list).map(includingLocalPlayback)
            loadedAt = clock()
            phase = .loaded
            if let tagFilter, !hasTag(tagFilter) { self.tagFilter = nil }
        } catch {
            guard listRequest == request else { return }
            phase = .failed(message: Self.message(error), retryable: Self.retryable(error))
        }
    }

    /// Reads the live titles. A failure keeps the last ones; the status sentence then goes on to say what it knew.
    public func refreshNow() async {
        guard let source, !nowBusy else { return }
        let generation = listGeneration
        nowBusy = true
        defer { if generation == listGeneration { nowBusy = false } }
        if let all = try? await source.radioNowAll(), generation == listGeneration { nowByID = all.byStation }
    }

    // MARK: Favourite and tags

    /// Shows the change at once, sends it, then reloads. A refusal puts the old value back and keeps the server's sentence.
    public func setFavourite(_ station: RadioStation, on: Bool) async {
        guard let source, let old = stations.first(where: { $0.id == station.id })?.favourite, old != on else { return }
        pendingFavourite[station.id] = on
        update(station.id) { $0.replacing(favourite: on) }
        do {
            try await source.setRadioFavourite(station: station.id, on: on)
            pendingFavourite[station.id] = nil
            actionNote = nil
            await reload()
        } catch {
            pendingFavourite[station.id] = nil
            update(station.id) { $0.replacing(favourite: old) }
            actionNote = Self.message(error)
        }
    }

    /// The list is checked first (`StationRules.validated`); a problem is the note and nothing is sent.
    public func setTags(_ station: RadioStation, to tags: [String]) async {
        guard let source, let old = stations.first(where: { $0.id == station.id })?.tags else { return }
        let clean: [String]
        switch StationRules.validated(tags: tags) {
        case .success(let list): clean = list
        case .failure(let problem): actionNote = problem.message; return
        }
        guard clean != old else { return }
        pendingTags[station.id] = clean
        update(station.id) { $0.replacing(tags: clean) }
        do {
            try await source.setRadioTags(station: station.id, tags: clean)
            pendingTags[station.id] = nil
            actionNote = nil
            await reload()
        } catch {
            pendingTags[station.id] = nil
            update(station.id) { $0.replacing(tags: old) }
            actionNote = Self.message(error)
        }
    }

    public func clearNote() { actionNote = nil }

    /// Previews and render tests: shows a list without a server.
    public func showForPreview(stations: [RadioStation], now: [String: RadioNow] = [:]) {
        self.stations = stations; nowByID = now; phase = .loaded; loadedAt = clockNow()
    }
    private func clockNow() -> Date { clock() }

    private func update(_ id: String, _ change: (RadioStation) -> RadioStation) {
        guard let i = stations.firstIndex(where: { $0.id == id }) else { return }
        stations[i] = change(stations[i])
        // Dropping a tag can empty the chip that is chosen.
        if let tagFilter, !hasTag(tagFilter) { self.tagFilter = nil }
    }

    private func applyPending(to list: [RadioStation]) -> [RadioStation] {
        guard !pendingFavourite.isEmpty || !pendingTags.isEmpty else { return list }
        return list.map { s in
            var s = s
            if let f = pendingFavourite[s.id] { s = s.replacing(favourite: f) }
            if let t = pendingTags[s.id] { s = s.replacing(tags: t) }
            return s
        }
    }

    // MARK: Words for errors

    /// The server's own sentence when it sent one, else the app's usual short text. Never an address.
    static func message(_ error: Error) -> String {
        if let e = error as? DiscairError {
            if case .server(_, let text?) = e, !text.isEmpty { return text }
            return e.summary
        }
        return "The server did not answer."
    }

    static func retryable(_ error: Error) -> Bool { (error as? DiscairError)?.isRetryable ?? true }
}

extension RadioStation {
    func replacing(favourite: Bool? = nil, tags: [String]? = nil, lastPlayedAt: Double? = nil) -> RadioStation {
        RadioStation(id: id, name: name, proxied: proxied, playableURL: playableURL, homepageURL: homepageURL, logoPath: logoPath,
                     favourite: favourite ?? self.favourite, tags: tags ?? self.tags, lastPlayedAt: lastPlayedAt ?? self.lastPlayedAt,
                     streamURL: streamURL, metadataURL: metadataURL)
    }
}
