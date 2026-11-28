import Foundation
import Testing
@testable import DiscairLibrarian

@Suite("Faded favorites client")
struct FadedFavoritesClientTests {
    @Test func decodesContractFixture() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../Fixtures/contract-fixtures/insights_faded_favorites.json")
            .standardized
        let data = try Data(contentsOf: root)
        let decoded = try JSONDecoder().decode(FadedFavoritesResponse.self, from: data)

        #expect(decoded.source == "listenbrainz")
        #expect(decoded.windowDays == 120)
        #expect(decoded.quietDays == 21)
        #expect(decoded.items.count == 2)

        let first = try #require(decoded.items.first)
        #expect(first.albumID == "alb-in-rainbows")
        #expect(first.artist == "Radiohead")
        #expect(first.album == "In Rainbows")
        #expect(first.year == 2007)
        #expect(first.plays == 28)
        #expect(first.peakMonth == "October")
        #expect(first.peakMonthPlays == 28)
        #expect(first.daysQuiet == 31)
    }
}
