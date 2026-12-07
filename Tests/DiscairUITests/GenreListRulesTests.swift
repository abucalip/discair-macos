import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

struct GenreListRulesTests {
    @Test(arguments: ["", "123 🥁", " [Rock]", "(Pop)", "!Jazz"])
    func recognizesOtherTags(_ name: String) {
        #expect(GenreListRules.isJunk(name))
    }

    @Test(arguments: [" Jazz", "R&B / Soul", "Électro", "日本のロック", "2 Tone"])
    func keepsGenreNames(_ name: String) {
        #expect(!GenreListRules.isJunk(name))
    }

    @Test func matchesNormalizedTagsRanksAndCapsAtFive() throws {
        let genres = try libraryGenres()
        let window = TasteWindow(listens: 12, lowSample: true, dimensions: ["genre": [
            TasteEntry(value: "outside library", count: 99, share: 0),
            TasteEntry(value: "  POST\t ROCK ", count: 10, share: 0),
            TasteEntry(value: "post rock", count: 1, share: 0),
        ] + (1...6).map { TasteEntry(value: "genre \($0)", count: $0, share: 0) }])
        let ranking = GenreListRules.topGenres(genres, window: window)
        #expect(ranking.usesTaste)
        #expect(ranking.lowSample)
        #expect(ranking.genres.map(\.genre.tag) == ["post rock", "genre 6", "genre 5", "genre 4", "genre 3"])
        #expect(ranking.genres.map(\.plays) == [10, 6, 5, 4, 3])
        let matches = GenreListRules.matchedGenres(genres, window: window)
        #expect(matches.map(\.plays) == [10, 6, 5, 4, 3, 2, 1])
    }

    @Test func matchesServerUnicodeCaseFolding() throws {
        let genres = try JSONDecoder().decode([LibraryGenre].self, from: Data("""
        [{"name":"Straße","tag":"strasse","album_count":2,"song_count":4}]
        """.utf8))
        let window = TasteWindow(listens: 10, lowSample: false, dimensions: [
            "genre": [TasteEntry(value: "Straße", count: 10, share: 1)]
        ])
        let ranking = GenreListRules.topGenres(genres, window: window)
        #expect(ranking.genres.first?.plays == 10)
    }

    @Test func missingOrUnmatchedTasteUsesAlbumCounts() throws {
        let genres = try libraryGenres()
        let unmatched = TasteWindow(listens: 1, lowSample: true, dimensions: [
            "genre": [TasteEntry(value: "outside library", count: 1, share: 1)]
        ])
        for window in [nil, unmatched] {
            let ranking = GenreListRules.topGenres(genres, window: window)
            #expect(!ranking.usesTaste)
            #expect(!ranking.lowSample)
            #expect(ranking.genres.map(\.genre.tag) == ["genre 6", "genre 5", "genre 4", "genre 3", "genre 2"])
            #expect(ranking.genres.allSatisfy { $0.plays == nil })
        }
    }

    private func libraryGenres() throws -> [LibraryGenre] {
        let tags = ["post rock"] + (1...6).map { "genre \($0)" }
        let rows = tags.enumerated().map { index, tag in
            ["name": tag.capitalized, "tag": tag, "album_count": index, "song_count": index] as [String: Any]
        }
        return try JSONDecoder().decode([LibraryGenre].self, from: JSONSerialization.data(withJSONObject: rows))
    }
}
