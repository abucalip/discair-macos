import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
@Suite(.serialized)
struct CupertinoArtistsTabTests {
    @Test(arguments: [AppearanceMode.day, .night], [true, false])
    func rendersArtistsTab(_ mode: AppearanceMode, hasTaste: Bool) throws {
        let ranked = ["Thelonious Monk", "Arctic Monkeys", "Aretha Franklin", "Ali Farka Touré",
                      "Alice Coltrane", "Ahmad Jamal", "Amadou & Mariam"]
        let other = ["A Weather", "Abd Al Malik", "Abdel Halim Hafez", "Abdelkrim Dali", "Adele", "Agraw",
                     "Aïwa", "Ahmed Wahbi", "Alèmayèhu Eshèté", "Ahmed Khelifi", "Akhenaton", "Archive",
                     "Antibalas", "Alabama Shakes", "Anita Baker", "Amy Winehouse", "Arcade Fire", "Al Jarreau",
                     "Bill Evans", "Charles Mingus"]
        let artists = (ranked + other).enumerated().map { index, name in
            LibraryArtist(id: "ar-\(index)", key: LibrarianClient.artistRouteKey(name),
                          name: name, albumCount: max(1, 12 - index))
        }
        let counts = [341, 212, 164, 131, 98, 74, 51]
        let entries = zip(ranked, counts).map { name, count in
            TasteEntry(value: name, count: count, share: Double(count) / 1900)
        }
        let otherEntries = ["Abd Al Malik", "Abdel Halim Hafez", "Adele"].map {
            TasteEntry(value: $0, count: 35, share: 35.0 / 1900)
        }
        let profiles = hasTaste ? TasteProfiles(windows: [
            "recent": TasteWindow(listens: 1900, lowSample: false, dimensionLowSample: ["artist": false],
                                  dimensions: ["artist": entries + otherEntries]),
        ]) : nil
        let now = Date(timeIntervalSince1970: 1_797_690_000)
        let insights = hasTaste ? try makeInsights(artists, now: now) : nil
        let priorRenderMode = RenderMode.offscreenScreenshot
        defer { RenderMode.offscreenScreenshot = priorRenderMode }
        let palette = mode == .day ? "day" : "night"
        let variant = hasTaste ? "taste" : "fallback"
        let view = CupertinoArtistsTab(artists: artists, profiles: profiles, insights: insights, query: "", now: now,
                                      open: { _ in }, play: { _ in }, radio: { _ in })
        try CupertinoPagesRenderTests().render("artists-\(variant)-\(palette)", width: 1100, height: 1000,
                                              view, mode: mode) { _ in }
    }

    private func makeInsights(_ artists: [LibraryArtist], now: Date) throws -> ArtistInsightsResponse {
        let formatter = ISO8601DateFormatter()
        let recent = ([artists[11]] + artists[17...24]).enumerated().map { index, artist -> [String: Any] in
            ["artist": artist.name, "artist_id": artist.id, "listens_7d": 1,
             "last_listened_at": formatter.string(from: now.addingTimeInterval(-Double(index) * 72_000 - 7200))]
        }
        let rediscover = [artists[13], artists[14], artists[9], artists[15]].map { artist -> [String: Any] in
            ["artist": artist.name, "artist_id": artist.id, "all_time_count": 48,
             "last_listened_at": "2025-01-01T00:00:00Z"]
        }
        let json = try JSONSerialization.data(withJSONObject: ["recent": recent, "rediscover": rediscover])
        return try JSONDecoder().decode(ArtistInsightsResponse.self, from: json)
    }
}
