import DiscairLibrarian
import Foundation

/// One piece of a step's story: plain words, a person or place (bold) or an album, song or work (italic).
public struct StorySpan: Equatable, Sendable {
    public enum Kind: Sendable { case plain, name, title }
    public let text: String
    public let kind: Kind
    init(_ text: String, _ kind: Kind = .plain) { self.text = text; self.kind = kind }
}

/// The right-hand text of an album path step: one sentence per person, place or work, built from the names the server sent.
/// Reasons that differ only by a track title are one sentence with the titles listed, never one sentence each. The wording
/// never says "this album" or "a recording": it names the start album, the stop and their tracks.
public enum PathStory {
    static let maxParagraphs = 3
    static let maxTitles = 3

    public static func compose(_ reasons: [PathReason], start: String, stop: String) -> [[StorySpan]] {
        var order: [String] = []
        var groups: [String: [PathReason]] = [:]
        for r in reasons {
            let key = r.code + "|" + (r.via.map(latinName(for:)) ?? r.text)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(r)
        }
        return order.prefix(maxParagraphs).map { paragraph(groups[$0]!, start: start, stop: stop) }
    }

    static func paragraph(_ rs: [PathReason], start: String, stop: String) -> [StorySpan] {
        let first = rs[0]
        guard let viaEntity = first.via, !viaEntity.name.isEmpty, !start.isEmpty, !stop.isEmpty else { return [StorySpan(first.text.endingInPeriod)] }
        let via = latinName(for: viaEntity)
        let mine = startSide(rs, start: start)
        let theirs = stopSide(first.target, stop: stop)
        let single = mine.count == 1
        switch first.code {
        case "crew_on":
            return [.init(via, .name), .init(" has a production credit on ")] + mine.spans + [.init(" and on ")] + theirs + [.init(".")]
        case "guest_on":
            let verb = PathTrail.instrumentRole(rs.flatMap(\.evidence)).map { " played \($0) on " } ?? " is credited as a guest on "
            return [.init(via, .name), .init(verb)] + mine.spans + [.init(" and also appears on ")] + theirs + [.init(".")]
        case "recorded_at":
            return [.init(via, .name), .init(" is where ")] + mine.spans
                + [.init(single ? " was made (recorded, mixed or engineered) and where " : " were made (recorded, mixed or engineered) and where ")]
                + theirs + [.init(" was made.")]
        case "same_work":
            return theirs + [.init(" is another recording of "), .init(via, .title), .init(", the work behind ")] + mine.spans + [.init(".")]
        case "derived_work":
            return theirs + [.init(" is a recording of "), .init(via, .title), .init(", a work related to the work behind ")] + mine.spans + [.init(".")]
        default:
            let text = PathStepReason(code: first.code, text: first.text, via: first.via?.name, evidence: rs.flatMap(\.evidence)).displayText
            return [StorySpan(text.endingInPeriod)]
        }
    }

    /// The start album's side: its tracks the credit sits on ("Round Midnight, All of You from Round About Midnight"), or the album itself.
    static func startSide(_ rs: [PathReason], start: String) -> (spans: [StorySpan], count: Int) {
        var tracks: [String] = []
        var onAlbum = false
        for a in rs.compactMap(\.anchor) {
            if a.type == "release" || a.name.caseInsensitiveCompare(start) == .orderedSame { onAlbum = true }
            else if !tracks.contains(a.name) { tracks.append(a.name) }
        }
        if onAlbum || tracks.isEmpty { return ([.init(start, .title)], 1) }
        return (list(tracks) + [.init(" from "), .init(start, .title)], tracks.count)
    }

    /// The stop's side: the track the credit reaches with its album, or the album.
    static func stopSide(_ target: KnowledgeEntity?, stop: String) -> [StorySpan] {
        guard let t = target, t.type != "release", !t.name.isEmpty, t.name.caseInsensitiveCompare(stop) != .orderedSame else { return [.init(stop, .title)] }
        return [.init(t.name, .title), .init(" from "), .init(stop, .title)]
    }

    /// Returns `entity.name` in Latin characters: keeps Latin names unchanged, prefers a Latin `sortName`
    /// (reordering `"Last, First"` to `"First Last"`), and falls back to ICU Latin transliteration.
    public static func latinName(for entity: KnowledgeEntity) -> String {
        let name = entity.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, needsLatinTransliteration(name) else { return name }
        if let sort = entity.sortName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sort.isEmpty, !needsLatinTransliteration(sort) {
            let parts = sort.split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty {
                return "\(parts[1]) \(parts[0])"
            }
            return sort
        }
        if let latin = name.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripCombiningMarks, reverse: false)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !latin.isEmpty {
            return latin == latin.lowercased() ? latin.localizedCapitalized : latin
        }
        return name
    }

    private static func needsLatinTransliteration(_ s: String) -> Bool {
        s.range(of: #"[^\p{Latin}\p{Common}\p{Inherited}]"#, options: .regularExpression) != nil
    }

    /// "A, B and C"; past three titles, "A, B, C and 2 more".
    static func list(_ names: [String]) -> [StorySpan] {
        var shown = Array(names.prefix(maxTitles))
        let more = names.count - shown.count
        var out: [StorySpan] = []
        let last = shown.removeLast()
        for (i, n) in shown.enumerated() { out += [.init(n, .title), .init(i < shown.count - 1 ? ", " : more > 0 ? ", " : " and ")] }
        out.append(.init(last, .title))
        if more > 0 { out.append(.init(" and \(more) more")) }
        return out
    }
}

private extension String {
    var endingInPeriod: String { isEmpty || hasSuffix(".") ? self : self + "." }
}
