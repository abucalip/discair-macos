import Foundation
import Testing
@testable import DiscairLibrarian

struct LibrarianClientArtistInsightsTests {
    @Test func fetchesRecordedRecentAndRediscoverArtists() async throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../Fixtures/contract-fixtures/artist_insights_recent.json")
        let data = try Data(contentsOf: fixture)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let body = try JSONSerialization.data(withJSONObject: #require(object["response"]))
        let transport = MockTransport { _, _ in (200, body) }
        let result = try await LibrarianClientTests().client(transport).recentArtistInsights()

        #expect(transport.sent.first?.httpMethod == "GET")
        #expect(transport.sent.first?.url?.path == "/api/insights/artists/recent")
        #expect(result.dataVersion == "1")
        #expect(result.recent.map(\.artistID) == ["ar-1", "ar-9"])
        #expect(result.recent.map(\.listens7d) == [2, 0])
        #expect(result.recent.first?.lastListenedAt == "2023-11-13T22:13:20Z")
        #expect(result.rediscover.first?.artist == "Aïwa")
        #expect(result.rediscover.first?.allTimeCount == 2)
    }

    @Test func fetchesOwnedPortraitByArtistID() async throws {
        let bytes = Data([1, 2, 3])
        let transport = MockTransport { _, _ in (200, bytes) }
        let result = try await LibrarianClientTests().client(transport).ownedArtistPortrait(id: "ar-1")

        #expect(result == bytes)
        #expect(transport.sent.first?.httpMethod == "GET")
        #expect(transport.sent.first?.url?.path == "/api/library/artists/ar-1/portrait")
    }

    @Test func acceptsEmptyInsights() async throws {
        let transport = MockTransport { _, _ in
            (200, Data(#"{"recent":[],"rediscover":[],"data_version":null}"#.utf8))
        }
        let result = try await LibrarianClientTests().client(transport).recentArtistInsights()
        #expect(result.recent.isEmpty && result.rediscover.isEmpty)
        #expect(result.dataVersion == nil)
    }

    @Test func readsArtistTasteAndPreservesLegacyWindows() async throws {
        let body = Data("""
        {"profiles":{"windows":{
          "recent":{"listens":5,"low_sample":false,"attributed":{"artist":4},
                    "dimension_low_sample":{"artist":true},
                    "dimensions":{"artist":[{"value":"Adele","count":4,"share":0.8}]}},
          "mid":{"listens":10,"low_sample":false,"dimensions":{"genre":[]}}
        }}}
        """.utf8)
        let transport = MockTransport { _, _ in (200, body) }
        let response = try await LibrarianClientTests().client(transport).taste()
        let recent = try #require(response.profiles?.window("recent"))
        #expect(recent.artistEntries == [TasteEntry(value: "Adele", count: 4, share: 0.8)])
        #expect(recent.attributed["artist"] == 4 && recent.isLowSample("artist"))
        #expect(response.profiles?.window("mid")?.artistEntries == [])
    }

    @Test func browsesBySavedPlayCountWithLegacyDefault() async throws {
        let transport = MockTransport { _, _ in
            (200, Data("""
            {"index_state":"fresh","items":[
              {"id":"a","key":"adele","name":"Adele","album_count":1,"plays":5,"play_count":21},
              {"id":"b","key":"aiwa","name":"Aïwa","album_count":2}
            ]}
            """.utf8))
        }
        let result = try await LibrarianClientTests().client(transport).libraryArtists(sort: "play_count")
        #expect(transport.sent.first?.url?.query?.contains("sort=play_count") == true)
        #expect(result.items.map(\.playCount) == [21, 0])
        #expect(result.items.map(\.plays) == [5, nil])
    }
}
