import DiscairLibrarian
import Foundation

enum GenreListRules {
    struct RankedGenre {
        let genre: LibraryGenre
        let plays: Int?
    }

    struct Ranking {
        let genres: [RankedGenre]
        let lowSample: Bool

        var usesTaste: Bool { genres.first?.plays != nil }
    }

    static func isJunk(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return true }
        return first.isPunctuation || !trimmed.contains(where: \.isLetter)
    }

    static func matchedGenres(_ genres: [LibraryGenre], window: TasteWindow?) -> [RankedGenre] {
        let byTag = Dictionary(genres.map { ($0.tag, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        return (window?.entries("genre") ?? [])
            .sorted { $0.count > $1.count }
            .compactMap { entry -> RankedGenre? in
                let tag = entry.value.folding(options: .caseInsensitive, locale: nil)
                    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard let genre = byTag[tag], seen.insert(tag).inserted else { return nil }
                return RankedGenre(genre: genre, plays: entry.count)
            }
    }

    static func topGenres(_ genres: [LibraryGenre], window: TasteWindow?) -> Ranking {
        let matches = matchedGenres(genres, window: window)
        if !matches.isEmpty {
            return Ranking(genres: Array(matches.prefix(5)), lowSample: window?.lowSample == true || window?.isLowSample("genre") == true)
        }
        let biggest = genres.sorted {
            if $0.albumCount != $1.albumCount { return $0.albumCount > $1.albumCount }
            return $0.tag < $1.tag
        }
        return Ranking(
            genres: biggest.prefix(5).map { RankedGenre(genre: $0, plays: nil) },
            lowSample: false
        )
    }
}
