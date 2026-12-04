import DiscairCore
import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

/// A fake Librarian: serves what the test sets and records what was asked.
final class FakeStationsSource: StationsSource, @unchecked Sendable {
    private let lock = NSLock()
    private var _stations: [RadioStation] = []
    private var _now = RadioNowAll(byStation: [:])
    private var _failList: DiscairError?
    private var _failWrite: DiscairError?
    private var _calls: [String] = []
    var stations: [RadioStation] { get { lock.withLock { _stations } } set { lock.withLock { _stations = newValue } } }
    var now: RadioNowAll { get { lock.withLock { _now } } set { lock.withLock { _now = newValue } } }
    var failList: DiscairError? { get { lock.withLock { _failList } } set { lock.withLock { _failList = newValue } } }
    var failWrite: DiscairError? { get { lock.withLock { _failWrite } } set { lock.withLock { _failWrite = newValue } } }
    var calls: [String] { lock.withLock { _calls } }
    private func note(_ s: String) { lock.withLock { _calls.append(s) } }

    func radioStations() async throws -> [RadioStation] { note("stations"); if let e = failList { throw e }; return stations }
    func radioNowAll() async throws -> RadioNowAll { note("now"); return now }
    func setRadioFavourite(station: String, on: Bool) async throws {
        note("favourite \(station) \(on)")
        if let e = failWrite { throw e }
        stations = stations.map { $0.id == station ? $0.replacing(favourite: on) : $0 }
    }
    func setRadioTags(station: String, tags: [String]) async throws {
        note("tags \(station) \(tags.joined(separator: ","))")
        if let e = failWrite { throw e }
        stations = stations.map { $0.id == station ? $0.replacing(tags: tags) : $0 }
    }
}

/// A clock the test moves by hand; `pause` returns at once so the poll loop never really waits.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var t = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { t } }
    func advance(_ s: TimeInterval) { lock.withLock { t = t.addingTimeInterval(s) } }
}

@MainActor
@Suite("Stations model") struct StationsModelTests {
    func station(_ id: String, fav: Bool = false, tags: [String] = [], proxied: Bool = true) -> RadioStation {
        RadioStation(id: id, name: "Station \(id)", proxied: proxied, playableURL: "https://relay.example/\(id)", favourite: fav, tags: tags)
    }
    func make(_ list: [RadioStation]) -> (StationsModel, FakeStationsSource, TestClock) {
        let source = FakeStationsSource(); source.stations = list
        let clock = TestClock()
        let model = StationsModel(clock: { clock.now }, pause: { _ in try? await Task.sleep(for: .seconds(3600)) })
        model.configure(source: source)
        return (model, source, clock)
    }

    @Test func reloadFillsTheListInServerOrder() async {
        let (m, _, _) = make([station("b", fav: true), station("a")])
        #expect(m.phase == .idle)
        await m.reload()
        #expect(m.phase == .loaded && m.stations.map(\.id) == ["b", "a"] && !m.isEmpty)
    }

    @Test func playbackPersistsAndKeepsTheNewestTimestampAcrossReloads() async throws {
        let source = FakeStationsSource()
        source.stations = [station("id")]
        let clock = TestClock()
        let defaults = try #require(UserDefaults(suiteName: "discair-station-history-\(UUID())"))
        let model = StationsModel(defaults: defaults, clock: { clock.now })
        model.configure(source: source, historyScope: "first-profile")
        await model.reload()
        model.recordPlayback(stationID: "id", startedAt: clock.now)
        #expect(model.stations.first?.lastPlayedAt == clock.now.timeIntervalSince1970)
        #expect(model.stations.first.map { model.status(for: $0).text.hasPrefix("Played today") } == true)

        let relaunched = StationsModel(defaults: defaults, clock: { clock.now })
        relaunched.configure(source: source, historyScope: "first-profile")
        await relaunched.reload()
        #expect(relaunched.stations.first?.lastPlayedAt == clock.now.timeIntervalSince1970)
        let laterServerTime = clock.now.timeIntervalSince1970 + 600
        source.stations = [station("id").replacing(lastPlayedAt: laterServerTime)]
        await relaunched.reload()
        #expect(relaunched.stations.first?.lastPlayedAt == laterServerTime)

        source.stations = [station("id")]
        relaunched.configure(source: source, historyScope: "another-profile")
        await relaunched.reload()
        #expect(relaunched.stations.first?.lastPlayedAt == nil)
    }
    @Test func anEmptyListIsTheEmptyState() async {
        let (m, _, _) = make([])
        await m.reload()
        #expect(m.isEmpty && m.phase == .loaded)
    }
    @Test func anUnreachableServerIsAnErrorWithRetryAndKeepsTheList() async {
        let (m, s, _) = make([station("a")])
        await m.reload()
        s.failList = .serverUnreachable
        await m.reload()
        #expect(m.phase == .failed(message: "The server did not answer.", retryable: true))
        #expect(m.stations.map(\.id) == ["a"])
        s.failList = nil
        await m.reload()
        #expect(m.phase == .loaded)
    }
    @Test func aFirstFailureShowsNoListAndNoEmptyState() async {
        let (m, s, _) = make([])
        s.failList = .noNetwork
        await m.reload()
        #expect(m.stations.isEmpty && !m.isEmpty && m.phase == .failed(message: "No network connection.", retryable: true))
    }
    @Test func theTagFilterNarrowsTheListAndFallsBackWhenTheTagGoes() async {
        let (m, s, _) = make([station("1", tags: ["Jazz"]), station("2", tags: ["Rock"])])
        await m.reload()
        m.select(tag: "jazz")
        #expect(m.visibleStations.map(\.id) == ["1"])
        m.select(tag: "Nope")
        #expect(m.tagFilter == nil && m.visibleStations.count == 2)
        m.select(tag: "Rock")
        s.stations = [station("1", tags: ["Jazz"])]
        await m.reload()
        #expect(m.tagFilter == nil)
    }

    @Test func stationTagsAreRankedByStationCountAndSplitIntoInlineAndOverflow() async {
        let (m, _, _) = make([
            station("1", tags: ["  GROOVE ", "Groove", "eclectic", "jazz", "classics", "HIP-HOP", "world music", " "]),
            station("2", tags: ["groove", "jazz", "eclectic"]),
            station("3", tags: ["groove", "jazz"]),
        ])
        await m.reload()
        let tags = m.tagChips
        let (visible, overflow) = StationsModel.splitTags(tags, limit: StationsModel.maximumInlineTags)
        #expect(visible.map(\.label) == ["Groove", "Jazz", "Eclectic", "Classics", "Hip-hop"])
        #expect(overflow.map(\.label) == ["World Music"])
        #expect(StationsModel.splitTags(tags, limit: 2).overflow.map(\.label) == ["Eclectic", "Classics", "Hip-hop", "World Music"])
        m.select(tag: overflow.first?.tag)
        #expect(m.visibleStations.map(\.id) == ["1"])
        #expect(m.stations[0].tags.first == "  GROOVE ")
    }

    @Test func allFavouritesAndTagsAreExclusiveFilters() async {
        let (m, _, _) = make([station("a", fav: true), station("b", tags: ["jazz"])])
        await m.reload()
        m.select(tag: "jazz")
        m.selectFavourites()
        #expect(m.favouritesOnly && m.tagFilter == nil && m.visibleStations.map(\.id) == ["a"])
        m.select(tag: "JAZZ")
        #expect(!m.favouritesOnly && m.visibleStations.map(\.id) == ["b"])
        m.select(tag: nil)
        #expect(m.visibleStations.map(\.id) == ["a", "b"])
        m.selectFavourites()
        await m.setFavourite(m.stations[0], on: false)
        #expect(m.favouritesOnly && m.visibleStations.isEmpty)
    }

    @Test func sortingUsesRecencyNameAndLocalPlayCount() async throws {
        let source = FakeStationsSource()
        let clock = TestClock()
        let defaults = try #require(UserDefaults(suiteName: "discair-station-sort-\(UUID())"))
        let model = StationsModel(defaults: defaults, clock: { clock.now })
        // Older installations only stored the last-played timestamp.
        defaults.set(["b": clock.now.timeIntervalSince1970 - 2], forKey: "discair.radio.stationPlayback.profile")
        source.stations = [station("b", fav: true), station("a"), station("c").replacing(lastPlayedAt: clock.now.timeIntervalSince1970 - 1)]
        model.configure(source: source, historyScope: "profile")
        await model.reload()
        #expect(model.visibleStations.map(\.id) == ["c", "b", "a"])
        model.sort = .name
        #expect(model.visibleStations.map(\.id) == ["a", "b", "c"])

        let firstStart = clock.now
        model.recordPlayback(stationID: "a", startedAt: firstStart)
        clock.advance(1)
        model.recordPlayback(stationID: "a", startedAt: clock.now)
        clock.advance(1)
        let bStart = clock.now
        model.recordPlayback(stationID: "b", startedAt: bStart)
        clock.advance(1)
        model.recordPlayback(stationID: "b", startedAt: bStart) // recovered stream, same play
        model.sort = .mostPlayed
        #expect(model.visibleStations.map(\.id) == ["a", "b", "c"])
        #expect(model.stations.map(\.id) == ["b", "a", "c"])

        let relaunched = StationsModel(defaults: defaults, clock: { clock.now })
        relaunched.configure(source: source, historyScope: "profile")
        await relaunched.reload()
        relaunched.sort = .mostPlayed
        #expect(relaunched.visibleStations.map(\.id) == ["a", "b", "c"])
        relaunched.configure(source: source, historyScope: "other-profile")
        await relaunched.reload()
        #expect(relaunched.visibleStations.map(\.id) == ["c", "a", "b"])
    }

    // favourite and tags
    @Test func aFavouriteShowsAtOnceIsSentAndThenTheListReloads() async {
        let (m, s, _) = make([station("1"), station("2")])
        await m.reload()
        await m.setFavourite(m.stations[1], on: true)
        #expect(s.calls == ["stations", "favourite 2 true", "stations"])
        #expect(m.stations.first { $0.id == "2" }?.favourite == true && m.actionNote == nil)
    }
    @Test func aRefusedFavouriteGoesBackAndShowsTheServersSentence() async {
        let (m, s, _) = make([station("1")])
        await m.reload()
        s.failWrite = .server(status: 409, message: "Navidrome refused the change.")
        await m.setFavourite(m.stations[0], on: true)
        #expect(m.stations[0].favourite == false)
        #expect(m.actionNote == "Navidrome refused the change.")
        #expect(s.calls == ["stations", "favourite 1 true"])    // no reload after a refusal
    }
    @Test func tagsAreValidatedBeforeAnythingIsSent() async {
        let (m, s, _) = make([station("1", tags: ["a"])])
        await m.reload()
        await m.setTags(m.stations[0], to: ["a", "A"])
        #expect(m.actionNote == StationRules.TagProblem.duplicate.message)
        #expect(s.calls == ["stations"] && m.stations[0].tags == ["a"])
    }
    @Test func tagsAreTrimmedSentAndReloaded() async {
        let (m, s, _) = make([station("1", tags: ["a"])])
        await m.reload()
        await m.setTags(m.stations[0], to: [" a ", "b "])
        #expect(s.calls == ["stations", "tags 1 a,b", "stations"])
        #expect(m.stations[0].tags == ["a", "b"] && m.actionNote == nil)
    }
    @Test func aRefusedTagChangePutsTheOldTagsBack() async {
        let (m, s, _) = make([station("1", tags: ["a"])])
        await m.reload()
        s.failWrite = .serverUnreachable
        await m.setTags(m.stations[0], to: ["a", "b"])
        #expect(m.stations[0].tags == ["a"] && m.actionNote == "The server did not answer.")
    }
    @Test func removingTheChosenTagsLastStationDropsTheFilter() async {
        let (m, _, _) = make([station("1", tags: ["Jazz"]), station("2")])
        await m.reload()
        m.select(tag: "Jazz")
        await m.setTags(m.stations[0], to: [])
        #expect(m.tagFilter == nil)
    }
    @Test func sendingTheSameValueAgainSendsNothing() async {
        let (m, s, _) = make([station("1", fav: true, tags: ["a"])])
        await m.reload()
        await m.setFavourite(m.stations[0], on: true)
        await m.setTags(m.stations[0], to: ["a"])
        #expect(s.calls == ["stations"])
    }

    // polling
    @Test func nothingIsAskedWhileThePageIsNotVisible() async {
        let (m, s, _) = make([station("1")])
        await m.tick()
        #expect(s.calls.isEmpty)
    }
    @Test func aTickAsksForTheListOnlyOnceAMinuteAndTitlesEveryTime() async {
        let (m, s, c) = make([station("1")])
        m.setPageVisible(true)
        await m.tick()
        #expect(s.calls.filter { $0 == "stations" }.count == 1 && s.calls.filter { $0 == "now" }.count == 1)
        c.advance(15); await m.tick()
        c.advance(15); await m.tick()
        #expect(s.calls.filter { $0 == "stations" }.count == 1 && s.calls.filter { $0 == "now" }.count == 3)
        c.advance(30); await m.tick()
        #expect(s.calls.filter { $0 == "stations" }.count == 2)
        m.setPageVisible(false)
    }
    @Test func liveTitlesFeedTheStatusSentence() async {
        let (m, s, _) = make([station("1")])
        s.now = RadioNowAll(byStation: ["1": RadioNow(state: .ok, artist: "Can", title: "Halleluwah")])
        await m.reload(); await m.refreshNow()
        #expect(m.status(for: m.stations[0]) == .init(text: "Can – Halleluwah", isLiveTitle: true))
    }
    @Test func hidingThePageStopsThePollAndLeavesTheListAlone() async {
        let (m, s, _) = make([station("1")])
        m.setPageVisible(true)
        await m.tick()
        m.setPageVisible(false)
        let before = s.calls.count
        await m.tick()
        #expect(s.calls.count == before && m.stations.count == 1 && !m.pageVisible)
    }
    @Test func aStationNeverPutsItsAddressIntoAMessage() async {
        let (m, s, _) = make([station("1")])
        await m.reload()
        s.failWrite = .server(status: 500, message: nil)
        await m.setFavourite(m.stations[0], on: true)
        #expect(m.actionNote == "The server reported an error (500).")
        #expect(!"\(m.stations[0])".contains("relay.example"))
    }

    @Test func aNavigationToTheRadioPageTurnsPollingOnAndLeavingTurnsItOff() {
        let state = AppState(output: FakeOutput())
        #expect(!state.stations.pageVisible)
        state.screen = .stations
        #expect(state.stations.pageVisible && AppState.title(of: .stations) == "Radio")
        state.screen = .home
        #expect(!state.stations.pageVisible)
    }

    @Test func favouritePartitionPreservesOrderAcrossFiltersSortsAndToggles() async {
        let (m, _, clock) = make([
            station("a", fav: true, tags: ["jazz"]).replacing(lastPlayedAt: 1_800_000_000 - 300),
            station("b", fav: false, tags: ["jazz"]).replacing(lastPlayedAt: 1_800_000_000 - 100),
            station("c", fav: true, tags: ["groove"]).replacing(lastPlayedAt: 1_800_000_000 - 50),
            station("d", fav: false, tags: ["groove"]),
        ])
        await m.reload()

        #expect(m.layout == .grid)
        m.layout = .list
        #expect(m.layout == .list)
        m.layout = .grid

        let recent = m.partitionedVisibleStations
        #expect(recent.favourites.map(\.id) == ["c", "a"])
        #expect(recent.others.map(\.id) == ["b", "d"])
        #expect(recent.ordered.map(\.id) == ["c", "a", "b", "d"])

        m.sort = .name
        let byName = m.partitionedVisibleStations
        #expect(byName.favourites.map(\.id) == ["a", "c"])
        #expect(byName.others.map(\.id) == ["b", "d"])

        m.select(tag: "jazz")
        let jazz = m.partitionedVisibleStations
        #expect(jazz.favourites.map(\.id) == ["a"])
        #expect(jazz.others.map(\.id) == ["b"])

        m.selectFavourites()
        let favsOnly = m.partitionedVisibleStations
        #expect(favsOnly.favourites.map(\.id) == ["a", "c"])
        #expect(favsOnly.others.isEmpty)

        m.select(tag: nil)
        await m.setFavourite(m.stations[1], on: true)
        #expect(m.partitionedVisibleStations.favourites.map(\.id) == ["a", "b", "c"])
        #expect(m.partitionedVisibleStations.others.map(\.id) == ["d"])

        let shortNever = m.shortLastPlayed(for: m.stations[3])
        #expect(shortNever == "Never played")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let shortToday = StationRules.shortPlayedText(clock.now.timeIntervalSince1970, at: clock.now, calendar: utc)
        #expect(shortToday == "Today 08:00")
        let shortYesterday = StationRules.shortPlayedText(clock.now.timeIntervalSince1970 - 86_400, at: clock.now, calendar: utc)
        #expect(shortYesterday == "Yesterday")
        let shortDays = StationRules.shortPlayedText(clock.now.timeIntervalSince1970 - 5 * 86_400, at: clock.now, calendar: utc)
        #expect(shortDays == "5 days ago")
    }

    @Test func favouritePartitionHandlesNoFavouritesAndAllFavourites() async {
        let (none, _, _) = make([station("1"), station("2")])
        await none.reload()
        #expect(none.partitionedVisibleStations.favourites.isEmpty)
        #expect(none.partitionedVisibleStations.others.map(\.id) == ["1", "2"])

        let (all, _, _) = make([station("1", fav: true), station("2", fav: true)])
        await all.reload()
        #expect(all.partitionedVisibleStations.favourites.map(\.id) == ["1", "2"])
        #expect(all.partitionedVisibleStations.others.isEmpty)
    }
}
