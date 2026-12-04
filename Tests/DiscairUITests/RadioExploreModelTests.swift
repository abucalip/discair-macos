import DiscairCore
import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

/// Can hold a response past cancellation to simulate a late server reply.
actor DirectoryTransport: HTTPTransport {
    private let browseCountries: [(code: String, name: String)]
    private let customizeHub: @Sendable (inout [String: Any]) -> Void
    var requests: [URLRequest] = []
    private var heldRoute: String?
    private var held: CheckedContinuation<Void, Never>?
    private var arrival: CheckedContinuation<Void, Never>?
    private var failure: String?

    init(browseCountries: [(code: String, name: String)] = [],
         customizeHub: @escaping @Sendable (inout [String: Any]) -> Void = { _ in }) {
        self.browseCountries = browseCountries
        self.customizeHub = customizeHub
    }

    func hold(_ route: String) { heldRoute = route }
    func waitForRequest() async {
        if held == nil { await withCheckedContinuation { arrival = $0 } }
    }
    func release() { held?.resume(); held = nil }
    func failNext(_ route: String) { failure = route }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        let route = url.lastPathComponent
        requests.append(request)
        if heldRoute == route {
            heldRoute = nil
            await withCheckedContinuation {
                held = $0
                arrival?.resume()
                arrival = nil
            }
        }
        if failure == route {
            failure = nil
            throw URLError(.cannotConnectToHost)
        }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../Fixtures/contract-fixtures/radio_explore_\(route).json")
        let fixture = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let response = try #require(fixture["response"] as? [String: Any])
        var body = try #require(response["body"] as? [String: Any])
        if route == "search", url.query?.contains("offset=0") == true {
            body["has_more"] = true
        }
        if !browseCountries.isEmpty, route == "hub" || route == "facets" {
            body["countries"] = browseCountries.enumerated().map { index, country in
                ["name": country.name, "iso_3166_1": country.code,
                 "stationcount": 6_000 - index * 500] as [String: Any]
            }
        }
        if route == "hub" { customizeHub(&body) }
        return (try JSONSerialization.data(withJSONObject: body),
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor @Suite struct RadioExploreModelTests {
    private let transport = DirectoryTransport()
    private let owned = FakeStationsSource()
    private let stations = StationsModel()
    private let model: RadioExploreModel

    init() throws {
        model = RadioExploreModel(stations: stations)
        stations.configure(source: owned)
        model.configure(librarian: try LibrarianClient(baseURL: URL(string: "https://lib.example")!,
            credential: Credential(username: "owner", password: "test"), transport: transport))
    }

    @Test func hubRetrySelectionAndSurprise() async throws {
        await transport.failNext("hub")
        await model.loadHub()?.value
        #expect(model.hubPhase == .failed)
        await model.loadHub()?.value
        let station = try #require(model.hub?.trending.first)
        #expect(model.hubPhase == .loaded && model.selection == station)
        #expect(model.facets?.countries.first?.countryCode == "FR")
        #expect(model.surpriseMe() == station)
    }

    @Test func debouncePaginationAndClear() async throws {
        await model.loadHub()?.value
        var filters = RadioExploreModel.Filters(query: "ja")
        model.setFilters(filters)
        filters = .init(query: " jazz ", tag: "ambient", countryCode: "FR", language: "French",
                        bitrateMin: 192, relayReady: false, sort: .votes)
        await model.setFilters(filters)?.value
        #expect(model.hasMore && model.selection == model.items.first)
        await transport.failNext("search")
        await model.loadResults()?.value
        #expect(model.resultsPhase == .failed && model.items.count == 1)
        await model.loadResults()?.value
        #expect(model.items.count == 1 && !model.hasMore)
        let requests = await transport.requests.compactMap(\.url).filter { $0.lastPathComponent == "search" }
        try #require(requests.count == 3)
        let query = try #require(URLComponents(url: requests[0], resolvingAgainstBaseURL: false)?.queryItems)
        #expect(Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value) }) == [
            "q": "jazz", "tag": "ambient", "country_code": "FR", "language": "French", "bitrate_min": "192",
            "relay_ready": "false", "sort": "votes", "offset": "0", "limit": "30"])
        #expect(requests.dropFirst().allSatisfy { $0.query?.contains("offset=30") == true })
        model.setFilters(.init())
        #expect(!model.filters.active && model.items.isEmpty && model.selection == model.hub?.trending.first)
    }

    @Test func lateSearchCannotReplaceHubSelection() async {
        await model.loadHub()?.value
        await transport.hold("search")
        let late = model.setFilters(.init(tag: "ambient"))
        await transport.waitForRequest()
        model.setFilters(.init())
        await transport.release()
        await late?.value
        #expect(late?.isCancelled == true)
        #expect(model.resultsPhase == .idle && model.items.isEmpty && model.selection == model.hub?.trending.first)
    }

    @Test func inlineFiltersPreserveOtherSelections() async throws {
        await model.updateFilter(\.query, to: "ambient")?.value
        await model.updateFilter(\.countryCode, to: "FR")?.value
        await model.updateFilter(\.bitrateMin, to: 192)?.value
        await model.updateFilter(\.relayReady, to: false)?.value
        await model.updateFilter(\.sort, to: .votes)?.value
        await model.updateFilter(\.countryCode, to: nil)?.value

        #expect(model.filters == .init(query: "ambient", bitrateMin: 192, relayReady: false, sort: .votes))
        let requestURL = try #require(await transport.requests.last?.url)
        let query = try #require(URLComponents(url: requestURL, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value) }) == [
            "q": "ambient", "bitrate_min": "192", "relay_ready": "false", "sort": "votes", "offset": "0", "limit": "30"])
    }

    @Test(arguments: [
        ("United Kingdom Of Great Britain And Northern Ireland", "GB", "UK"),
        ("United States Of America", "US", "USA"),
        ("Korea, Republic Of", "kr", "South Korea"),
        ("France", "FR", "France"),
        ("Unknown", nil, "Unknown"),
    ] as [(String, String?, String)])
    func countryDisplayNames(name: String, code: String?, expected: String) {
        #expect(RadioExploreModel.countryDisplayName(name, code: code) == expected)
    }

    @Test func browseFiltersSendOriginalCountryCodeAndGenreTag() async throws {
        await model.updateFilter(\.countryCode, to: "GB")?.value
        await model.updateFilter(\.tag, to: "hip-hop")?.value
        let requestURL = try #require(await transport.requests.last?.url)
        let query = try #require(URLComponents(url: requestURL, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(query.contains(URLQueryItem(name: "country_code", value: "GB")))
        #expect(query.contains(URLQueryItem(name: "tag", value: "hip-hop")))
    }

    @Test func optimisticAddRollsBackThenSyncsOwnedList() async throws {
        await model.loadHub()?.value
        let station = try #require(model.selection)
        await transport.hold("add")
        await transport.failNext("add")
        let pending = Task { await model.add(station) }
        await transport.waitForRequest()
        #expect(model.alreadyAdded(station))
        await model.add(station)
        await transport.release()
        await pending.value
        #expect(!model.alreadyAdded(station) && model.actionNote != nil && owned.calls.isEmpty)
        owned.stations = [RadioStation(id: "17", name: station.name, proxied: false, playableURL: "https://radio.example/17")]
        await model.add(station)
        #expect(model.alreadyAdded(station) && model.actionNote == "Set the app address to enable relay.")
        #expect(stations.stations.map(\.id) == ["17"] && owned.calls == ["stations"])
        #expect(await transport.requests.filter { $0.url?.lastPathComponent == "add" }.count == 2)
        owned.stations = []
        await stations.reload()
        #expect(!model.alreadyAdded(station))
    }

    @Test func oldSessionAddCannotRefreshNewStations() async throws {
        await model.loadHub()?.value
        let station = try #require(model.selection)
        await transport.hold("add")
        let pending = Task { await model.add(station) }
        await transport.waitForRequest()
        model.configure(librarian: nil)
        await transport.release()
        await pending.value
        #expect(model.hub == nil && model.selection == nil && model.actionNote == nil)
        #expect(!model.alreadyAdded(station) && owned.calls.isEmpty)
    }
}
