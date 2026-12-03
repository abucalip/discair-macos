import DiscairCore
import Foundation
import Testing
@testable import DiscairLibrarian

@Suite struct RadioExploreClientTests {
    private func client(_ transport: MockTransport) throws -> LibrarianClient {
        try LibrarianClient(baseURL: URL(string: "https://lib.example")!,
                            credential: Credential(username: "owner", password: "test"), transport: transport)
    }

    @Test func exploreContract() async throws {
        let transport = MockTransport { request, _ in
            let route = try #require(request.url?.lastPathComponent)
            let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appending(path: "../Fixtures/contract-fixtures/radio_explore_\(route).json")
            let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
            let expected = try #require(fixture?["request"] as? [String: Any])
            #expect(request.httpMethod == expected["method"] as? String)
            #expect(request.url?.path == expected["path"] as? String)
            let response = try #require(fixture?["response"] as? [String: Any])
            return (200, try JSONSerialization.data(withJSONObject: #require(response["body"])))
        }
        let api = try client(transport)
        let hub = try await api.radioExploreHub()
        let station = try #require(hub.trending.first)
        #expect(hub.stats.stations == 4 && hub.highBitrate.first == station)
        let facets = try await api.radioExploreFacets()
        #expect(facets.countries.first?.countryCode == "FR" && facets.languages.first?.languageCode == "fr")
        let results = try await api.radioExploreSearch(q: "jazz & soul+", tag: "ambient", countryCode: "FR",
                                                     language: "French", bitrateMin: 192, relayReady: false,
                                                     sort: .random, limit: 1, offset: 30)
        #expect(results.items == [station] && results.totalReturned == 1 && !results.hasMore)
        let url = try #require(transport.sent.last?.url)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value) }) == [
            "q": "jazz & soul+", "tag": "ambient", "country_code": "FR", "language": "French", "bitrate_min": "192",
            "relay_ready": "false", "sort": "random", "limit": "1", "offset": "30"
        ])
        let preview = try await api.radioExplorePreview(stationUUID: station.stationUUID)
        #expect(preview.previewURL == "/radio/preview/example" && preview.stationUUID == station.stationUUID)
        let previewBody = try #require(transport.sent.last?.httpBody)
        #expect(try JSONSerialization.jsonObject(with: previewBody) as? [String: String] == ["stationuuid": station.stationUUID])
        let added = try await api.radioExploreAdd(stationUUID: station.stationUUID, enableRelay: false, autoTag: false, tags: ["local"])
        #expect(added.station.id == "17" && !added.relayEnabled && added.relayNote != nil)
        let body = try #require(transport.sent.last?.httpBody)
        let fields = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(fields["stationuuid"] as? String == station.stationUUID && fields["tags"] as? [String] == ["local"])
        #expect(fields["enable_relay"] as? Bool == false && fields["auto_tag"] as? Bool == false)
    }

    @Test func logoUsesProxyAndLookupPropagatesFailure() async throws {
        let transport = MockTransport { _, index in (index == 1 ? 200 : 503, Data([1])) }
        let api = try client(transport)
        let logo = try await api.radioExploreLogo(stationUUID: "example")
        #expect(logo.data == Data([1]) && transport.sent.first?.url?.path == "/api/radio/explore/logo/example")
        await #expect(throws: DiscairError.self) { try await api.radioExploreHub() }
    }
}
