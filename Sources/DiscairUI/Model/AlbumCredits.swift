import DiscairLibrarian
import Foundation
import Observation

/// One person credited under a role, with optional track attribution and dates from the knowledge base.
public struct ExtendedCreditPerson: Identifiable, Equatable, Sendable {
    public var id: String { mbid.isEmpty ? name.lowercased() : mbid }
    public let name: String
    public let mbid: String
    public let owned: Bool
    public let tracks: [String]
    public let dates: String?
}

/// One role of the extended credits with the people who hold it, from the knowledge base.
public struct ExtendedCreditGroup: Identifiable, Equatable, Sendable {
    public var id: String { role }
    public let role: String
    public let names: [String]
    public let people: [ExtendedCreditPerson]

    public init(role: String, names: [String], people: [ExtendedCreditPerson] = []) {
        self.role = role
        self.names = names
        self.people = people.isEmpty ? names.map { ExtendedCreditPerson(name: $0, mbid: "", owned: false, tracks: [], dates: nil) } : people
    }
}

/// One studio, venue, event or area where tracks on the album were recorded.
public struct AlbumRecordingPlace: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let mbid: String
    public let relation: String
    public let dates: String?
    public let tracks: [String]
}

/// One record label linked to the album, with any catalogue numbers from the release family.
public struct AlbumLabelCredit: Identifiable, Equatable, Sendable {
    public var id: String { mbid.isEmpty ? name.lowercased() : mbid }
    public let name: String
    public let mbid: String
    public let catalogueNumbers: [String]
}

/// One edition in the album's release family.
public struct AlbumEditionRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let owned: Bool
    public let summary: String
}

public enum ExtendedCredits {
    /// One group per role (the credit's role, else its relation), people once each in first-seen order; the roles with the
    /// most people first, ties in the order seen.
    public static func groups(_ people: [KnowledgeCredited]) -> [ExtendedCreditGroup] {
        var order: [String] = []
        var byRole: [String: [String]] = [:]
        var detail: [String: [String: (name: String, mbid: String, owned: Bool, tracks: [String], dates: String?)]] = [:]
        for p in people {
            for credit in p.credits {
                let raw = credit.label.trimmingCharacters(in: .whitespaces)
                guard !raw.isEmpty else { continue }
                let role = raw.prefix(1).uppercased() + raw.dropFirst()
                if byRole[role] == nil { order.append(role); byRole[role] = []; detail[role] = [:] }
                let key = p.entity.name.lowercased()
                if detail[role]![key] == nil {
                    byRole[role]!.append(key)
                    detail[role]![key] = (p.entity.name, p.entity.mbid, p.entity.owned, [], dateRange(credit.validFrom, credit.validTo))
                }
                if let track = credit.track?.trimmingCharacters(in: .whitespacesAndNewlines), !track.isEmpty,
                   !detail[role]![key]!.tracks.contains(where: { $0.caseInsensitiveCompare(track) == .orderedSame }) {
                    detail[role]![key]!.tracks.append(track)
                }
                if detail[role]![key]!.dates == nil, let d = dateRange(credit.validFrom, credit.validTo) {
                    detail[role]![key]!.dates = d
                }
            }
        }
        return order.enumerated().sorted { a, b in
            let (na, nb) = (byRole[a.element]!.count, byRole[b.element]!.count)
            return na != nb ? na > nb : a.offset < b.offset
        }.map { item in
            let keys = byRole[item.element]!
            let rows = keys.compactMap { detail[item.element]?[$0] }
            let entries = rows.map { ExtendedCreditPerson(name: $0.name, mbid: $0.mbid, owned: $0.owned, tracks: $0.tracks, dates: $0.dates) }
            return ExtendedCreditGroup(role: item.element, names: rows.map(\.name), people: entries)
        }
    }

    public static func recordingPlaces(_ places: [KnowledgeRecordingPlace]) -> [AlbumRecordingPlace] {
        var order: [String] = []
        var grouped: [String: (name: String, mbid: String, relation: String, dates: String?, tracks: [String])] = [:]
        for p in places {
            let name = p.entity.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let rel = formatRelation(p.role?.isEmpty == false ? p.role! : p.relation)
            let dates = dateRange(p.validFrom, p.validTo)
            let key = "\(p.entity.mbid.isEmpty ? name.lowercased() : p.entity.mbid)|\(rel.lowercased())|\(dates ?? "")"
            if grouped[key] == nil {
                order.append(key)
                grouped[key] = (name, p.entity.mbid, rel, dates, [])
            }
            if let track = p.track?.trimmingCharacters(in: .whitespacesAndNewlines), !track.isEmpty,
               !grouped[key]!.tracks.contains(where: { $0.caseInsensitiveCompare(track) == .orderedSame }) {
                grouped[key]!.tracks.append(track)
            }
        }
        return order.compactMap { key in
            guard let g = grouped[key] else { return nil }
            return AlbumRecordingPlace(id: key, name: g.name, mbid: g.mbid, relation: g.relation, dates: g.dates, tracks: g.tracks)
        }
    }

    public static func labels(_ labels: [KnowledgeCredited], editions: [KnowledgeEdition]) -> [AlbumLabelCredit] {
        var order: [String] = []
        var map: [String: (name: String, mbid: String, cats: [String])] = [:]
        func add(name: String, mbid: String, cat: String?) {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let key = trimmed.lowercased()
            if map[key] == nil { order.append(key); map[key] = (trimmed, mbid, []) }
            if map[key]!.mbid.isEmpty, !mbid.isEmpty { map[key]!.mbid = mbid }
            if let cat = cat?.trimmingCharacters(in: .whitespacesAndNewlines), !cat.isEmpty,
               !map[key]!.cats.contains(where: { $0.caseInsensitiveCompare(cat) == .orderedSame }) {
                map[key]!.cats.append(cat)
            }
        }
        for l in labels { add(name: l.entity.name, mbid: l.entity.mbid, cat: nil) }
        let ownedFirst = editions.sorted { $0.owned && !$1.owned }
        for e in ownedFirst {
            for c in e.catalogue {
                if let name = c.labelName { add(name: name, mbid: c.labelMBID ?? "", cat: c.catalogueNumber) }
            }
        }
        return order.compactMap { key in
            guard let entry = map[key] else { return nil }
            return AlbumLabelCredit(name: entry.name, mbid: entry.mbid, catalogueNumbers: entry.cats)
        }
    }

    public static func editions(_ editions: [KnowledgeEdition]) -> [AlbumEditionRow] {
        let sorted = editions.sorted { a, b in
            if a.owned != b.owned { return a.owned }
            return (a.date ?? "9999") < (b.date ?? "9999")
        }
        return sorted.enumerated().map { idx, e in
            var parts: [String] = []
            if let d = e.date, !d.isEmpty { parts.append(d) }
            if let c = e.country, !c.isEmpty { parts.append(c) }
            if let f = e.formats, !f.isEmpty { parts.append(f) }
            if let s = e.status, !s.isEmpty, s.caseInsensitiveCompare("Official") != .orderedSame { parts.append(s) }
            if let n = e.trackCount, n > 0 { parts.append("\(n) tracks") }
            let cats = e.catalogue.compactMap { c -> String? in
                let num = c.catalogueNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return num.isEmpty ? nil : num
            }
            if !cats.isEmpty { parts.append(cats.joined(separator: ", ")) }
            let id = e.mbid.isEmpty ? "\(idx)-\(e.title)" : e.mbid
            return AlbumEditionRow(id: id, title: e.title, owned: e.owned, summary: parts.joined(separator: " · "))
        }
    }

    static func dateRange(_ from: String?, _ to: String?) -> String? {
        let a = from?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let b = to?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if a.isEmpty && b.isEmpty { return nil }
        if a.isEmpty { return b }
        if b.isEmpty || a == b { return a }
        return "\(a)–\(b)"
    }

    private static func formatRelation(_ raw: String) -> String {
        let cleaned = raw.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "Recorded at" }
        return cleaned.prefix(1).uppercased() + cleaned.dropFirst()
    }
}

/// The album's extended credits and dossier details, read from the knowledge base.
@MainActor
@Observable
public final class AlbumCreditsModel {
    public private(set) var groups: [ExtendedCreditGroup] = []
    public private(set) var recordingPlaces: [AlbumRecordingPlace] = []
    public private(set) var labels: [AlbumLabelCredit] = []
    public private(set) var editions: [AlbumEditionRow] = []
    public private(set) var coverage: String?
    public private(set) var notLoaded: [String] = []
    public private(set) var loading = false
    public private(set) var truncated = false
    @ObservationIgnored private var loadedFor: String?
    @ObservationIgnored private var loadedWithNavID: String?

    public var hasDetails: Bool { !recordingPlaces.isEmpty || !labels.isEmpty || !editions.isEmpty }

    public init() {}

    public func forget() {
        groups = []; recordingPlaces = []; labels = []; editions = []
        coverage = nil; notLoaded = []; truncated = false; loadedFor = nil; loadedWithNavID = nil; loading = false
    }

    public func load(navidromeID: String? = nil, rgid: String? = nil, librarian: LibrarianClient?) async {
        let navID = navidromeID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let groupID = rgid?.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = [navID, groupID].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "|")
        guard !key.isEmpty, let librarian else { return }
        if loadedFor == key { return }
        if let navID, !navID.isEmpty, loadedWithNavID == navID { return }
        loading = true
        defer { loading = false }
        var page: KnowledgeAlbum?
        var resolvedByNavID = false
        if let navID, !navID.isEmpty {
            page = try? await librarian.knowledgeAlbum(navidromeID: navID)
            resolvedByNavID = page != nil
        }
        if page == nil, let groupID, !groupID.isEmpty {
            page = try? await librarian.knowledgeAlbum(mbid: groupID, type: "release_group")
        }
        guard !Task.isCancelled else { return }
        loadedFor = key
        loadedWithNavID = resolvedByNavID ? navID : nil
        groups = ExtendedCredits.groups(page?.people ?? [])
        recordingPlaces = ExtendedCredits.recordingPlaces(page?.recordingPlaces ?? [])
        labels = ExtendedCredits.labels(page?.labels ?? [], editions: page?.editions ?? [])
        editions = ExtendedCredits.editions(page?.editions ?? [])
        coverage = page?.sources["musicbrainz_dump"]?.coverage
        notLoaded = page?.notLoaded ?? []
        truncated = page?.creditsTruncated ?? false
    }
}

/// The biography split into paragraphs: the source's own breaks when it has them; otherwise, once the text is longer than
/// 100 words, a break at the full stop nearest each 100-word mark.
public enum BioParagraphs {
    public static let threshold = 100

    public static func split(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let broken = trimmed.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if broken.count > 1 { return broken }
        let words = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > threshold else { return [trimmed] }
        var out: [String] = []
        var start = 0
        while words.count - start > threshold {
            let target = start + threshold
            // The sentence ends closest to the target, looking up to half a paragraph either way; none: break at the target.
            var best: Int?
            for i in max(start + 1, target - threshold / 2)...min(words.count - 1, target + threshold / 2) where isSentenceEnd(words[i - 1]) {
                if best == nil || abs(i - target) < abs(best! - target) { best = i }
            }
            let cut = best ?? target
            out.append(words[start..<cut].joined(separator: " "))
            start = cut
        }
        if start < words.count { out.append(words[start...].joined(separator: " ")) }
        return out
    }

    private static func isSentenceEnd(_ w: String) -> Bool {
        var s = Substring(w)
        while let l = s.last, "\"'”’)]".contains(l) { s = s.dropLast() }
        guard let last = s.last, ".!?".contains(last) else { return false }
        // Initials and common abbreviations ("St.", "Mr.", "J.") are not the end of a sentence.
        let core = s.dropLast()
        return core.count > 2 && !["Mr", "Mrs", "Dr", "St", "Jr", "Sr", "vs", "No"].contains(String(core))
    }
}
