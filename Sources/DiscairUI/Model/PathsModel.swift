import DiscairCore
import DiscairLibrarian
import DiscairNavidrome
import Foundation
import Observation

/// The tabs of the album Paths sheet: the six graph kinds plus Neighbours by Ear (only when the server reports sonic similarity).
public enum AlbumPathTab: String, CaseIterable, Identifiable, Sendable {
    case studioCrew, guestList, coversAndSources, sameYearSameScene, sameRoom, listenThroughGaps, neighboursByEar
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .studioCrew: "Crew"
        case .guestList: "Guests"
        case .coversAndSources: "Covers"
        case .sameYearSameScene: "Scene"
        case .sameRoom: "Room"
        case .listenThroughGaps: "Gaps"
        case .neighboursByEar: "Sonic"
        }
    }
    /// The path's full name, for sentences ("No Guest List path from ...").
    public var fullName: String {
        switch self {
        case .studioCrew: "Studio Crew"
        case .guestList: "Guest List"
        case .coversAndSources: "Covers and Sources"
        case .sameYearSameScene: "Same Year, Same Scene"
        case .sameRoom: "Same Room"
        case .listenThroughGaps: "Listen-through Gaps"
        case .neighboursByEar: "Neighbours by Ear"
        }
    }
    public var graph: AlbumPathKind? {
        switch self {
        case .studioCrew: .studioCrew
        case .guestList: .guestList
        case .coversAndSources: .coversAndSources
        case .sameYearSameScene: .sameYearSameScene
        case .sameRoom: .sameRoom
        case .listenThroughGaps: .listenThroughGaps
        case .neighboursByEar: nil
        }
    }
    public static func available(sonic: Bool) -> [AlbumPathTab] { allCases.filter { $0.graph != nil || sonic } }

    /// The line under the segmented control. `seeds` is how many tracks Neighbours by Ear used, once known.
    public func summary(album: String, seeds: Int = 0) -> String {
        switch self {
        case .studioCrew: "Albums that share a producer, engineer or mixer credit with \(album), those not in your library first."
        case .guestList: "Albums where the guests credited on \(album) also appear, those not in your library first."
        case .coversAndSources: "Albums with another recording of a track on \(album), or of a work it comes from, those not in your library first."
        case .sameYearSameScene: "Albums from the same years as \(album), linked by a label, an area or a shared artist, those not in your library first."
        case .sameRoom: "Albums with a track made in the same studio or at the same event as a track on \(album), those not in your library first."
        case .listenThroughGaps: "Albums in your library that share a credit with \(album) and that you have played little or never."
        case .neighboursByEar: seeds > 0 ? "Albums in your library that sound like \(album), found from \(seeds) of its tracks." : "Albums in your library that sound like \(album)."
        }
    }
}

/// The artist's five paths (ported from the Android sheet; the wording is the same).
public extension PathKind {
    var label: String {
        switch self {
        case .followTheMusician: "Follow the Musician"
        case .sidemanToLeader: "Sideman"
        case .labelPath: "Label"
        case .compositionPath: "Composition"
        case .scenePath: "Scene"
        case .influencePath: "Influences"
        }
    }
    /// `startType` is the start's entity type (`group`, `person`), so wording fits a band or a single musician.
    func summary(artist: String, startType: String) -> String {
        switch self {
        case .followTheMusician: "Tracks, not in your library, by musicians who also played with \(artist)."
        case .sidemanToLeader:
            switch startType {
            case "group": "Artists whose records \(artist) appeared on as guests."
            case "person": "Artists whose records \(artist) played on as a sideman."
            default: "Artists whose records \(artist) played on as a guest."
            }
        case .labelPath: "Albums released on the same labels as \(artist)'s records."
        case .compositionPath: "Other recordings of the same compositions as \(artist)'s, covers and live versions included."
        case .scenePath: "Artists from the same place and era as \(artist)."
        case .influencePath: "Artists cited as influences on or influenced by \(artist)."
        }
    }
}

/// One reason on a step, as the server sent it.
public struct PathStepReason: Equatable, Sendable {
    public let code: String
    public let text: String
    public let via: String?
    public let evidence: [KnowledgeCredit]
    public init(code: String, text: String, via: String?, evidence: [KnowledgeCredit] = []) {
        self.code = code; self.text = text; self.via = via; self.evidence = evidence
    }
    /// "Production credit", "Same label", or the instrument/role for guest/sideman credits: the small label above the reason.
    public var eyebrow: String {
        switch code {
        case "guest_on":
            let kind = PathTrail.guestKind(evidence)
            return kind.prefix(1).uppercased() + kind.dropFirst()
        case "shared_musician":
            let kind = PathTrail.guestKind(evidence, fallback: "musician")
            return kind.prefix(1).uppercased() + kind.dropFirst()
        case "sideman_on":
            let kind = PathTrail.guestKind(evidence, fallback: "sideman")
            return kind.prefix(1).uppercased() + kind.dropFirst()
        default:
            return Self.eyebrow(for: code)
        }
    }
    /// Reason text informed by the instrument played when evidence names one.
    public var displayText: String {
        guard let instrument = PathTrail.instrumentRole(evidence) else { return text }
        if text.contains(" is credited as a guest on ") {
            return text.replacingOccurrences(of: " is credited as a guest on ", with: " played \(instrument) on ")
        }
        if text.contains(" is credited on ") {
            return text.replacingOccurrences(of: " is credited on ", with: " played \(instrument) on ")
        }
        if text.contains(" played on") {
            return text.replacingOccurrences(of: " played on", with: " played \(instrument) on")
        }
        return text
    }
    static func eyebrow(for code: String) -> String {
        switch code {
        case "crew_on": "Production credit"
        case "guest_on": "Guest credit"
        case "same_work": "Same work"
        case "derived_work", "related_work": "Related work"
        case "same_period_label": "Same label"
        case "same_period_credit": "Shared artist"
        case "same_period_area": "Same area"
        case "recorded_at": "Recorded at"
        case "sonic_neighbour": "Sounds alike"
        case "sideman_on": "Sideman"
        default: "Why it's here"
        }
    }
}

/// What a step opens.
public enum PathTarget: Equatable, Sendable {
    case album(title: String, artist: String, albumID: String?)
    case artist(name: String)
    public var label: String { if case .album = self { "Open Album" } else { "Open Artist" } }
}

/// One step of a path. `detail` and `why` are the table's second and third columns; `symbol` replaces the cover for a step
/// that is not an album (an artist, a song).
public struct PathStep: Identifiable, Equatable, Sendable {
    public private(set) var id: Int
    public let name: String
    public let detail: String
    public let why: String
    public let year: Int?
    public let cover: AlbumCover?
    public let symbol: String
    public let reasons: [PathStepReason]
    public let evidence: String?
    public let target: PathTarget?
    public let artistName: String?
    public let owned: Bool
    /// Listen-through Gaps: the server's play label ("Not played"); nil elsewhere.
    public var play: String? = nil
    /// Album paths: the story of why the step is here, one paragraph per person, place or work.
    public var story: [[StorySpan]] = []
    /// What the Trail groups by (`PathTrail`): the first reason's `via` and code, the role of the first credit it carries
    /// (`evidence[0].relation`: "producer", "mix"...), and the start-side `anchor` of the reasons that share the first reason's link.
    public var firstVia: KnowledgeEntity? = nil
    public var firstCode: String = ""
    public var creditRole: String? = nil
    public var firstEvidence: [KnowledgeCredit] = []
    public var anchors: [KnowledgeEntity] = []
    /// The start-side anchors of the reasons that share the first reason's link (same code, same `via`), so a group's role line
    /// never shows an anchor that belongs to another link of the same step.
    static func linkAnchors(_ reasons: [PathReason]) -> [KnowledgeEntity] {
        guard let first = reasons.first else { return [] }
        return reasons.filter { $0.code == first.code && $0.via?.mbid == first.via?.mbid && $0.via?.name == first.via?.name }.compactMap(\.anchor)
    }
    /// The same step under another id; every other field, the story and the Trail inputs included, is kept.
    func with(id: Int) -> PathStep { var copy = self; copy.id = id; return copy }
    public struct AlbumCover: Equatable, Sendable { public let title: String; public let artist: String; public let albumID: String?; public let coverArt: String? }
}

/// The steps of one tab and the honest notes under them (what was cut, what was skipped).
public struct PathAnswer: Equatable, Sendable {
    public var steps: [PathStep]
    public var notes: [String]
    public var seeds: Int = 0
    public var startType: String = ""
    /// Said instead of the generic empty line when the server's own figures explain why nothing is listed.
    public var empty: String?
    /// Album paths: people or works whose albums the server cut at its cap. Kept structured so the Trail can put each under its
    /// group; `notes` does not hold them (`PathTrail.looseNotes` adds back the ones no group matches).
    public var capped: [PathCapped] = []

    /// "12 more albums with Rudy van Gelder are not shown."
    public static func cappedSentence(via: String, more: Int) -> String {
        "\(more) more \(more == 1 ? "album" : "albums") with \(via) \(more == 1 ? "is" : "are") not shown."
    }

    /// What a Gaps answer's play history means for the list, in words. Never reads a count as taste.
    static func historyNotes(_ h: PathHistory?) -> [String] {
        guard let h else { return [] }
        func albums(_ n: Int) -> String { "\(n) \(n == 1 ? "album" : "albums")" }
        switch h.state {
        case "thin": return ["Your play history is too short to tell which albums you have not played, so every album these credits reach is listed, played or not."]
        case "unavailable": return ["Your play history could not be read, so every album these credits reach is listed, played or not."]
        default:
            var n: [String] = []
            let most = h.littlePlaysBelow - 1
            if h.filteredOut > 0 { n.append("\(albums(h.filteredOut)) reached by these credits left out because you have played \(h.filteredOut == 1 ? "it" : "them") more than \(most) \(most == 1 ? "time" : "times").") }
            if h.unknown > 0 { n.append("\(albums(h.unknown)) left out because \(h.unknown == 1 ? "it has" : "they have") no play record.") }
            return n
        }
    }

    static func truncation(_ reason: String) -> String {
        let words = switch reason { case "rows": "row limit"; case "time": "time limit"; case "stops": "stop limit"; default: "limit" }
        return "The server stopped this path early (\(words)), so later steps may be missing."
    }

    public init(steps: [PathStep], notes: [String], seeds: Int = 0, startType: String = "", empty: String? = nil, capped: [PathCapped] = []) {
        self.steps = steps; self.notes = notes; self.seeds = seeds; self.startType = startType; self.empty = empty; self.capped = capped
    }

    static func evidence(_ r: PathReason?) -> String? {
        guard let c = r?.evidence.first else { return nil }
        return ([c.relation, c.role].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")) + " · MusicBrainz"
    }

    /// An album path: a stop is an album in or out of the library (`entity.owned`), those out of it first.
    public init(album p: KnowledgePaths) {
        steps = p.stops.enumerated().map { i, stop in
            let by = stop.albumArtist ?? ""
            let first = stop.reasons.first
            return PathStep(
                id: i, name: stop.entity.name, detail: by, why: stop.play ?? first?.via?.name ?? first?.text ?? "", year: nil,
                cover: .init(title: stop.entity.name, artist: by, albumID: nil, coverArt: nil), symbol: "opticaldisc",
                reasons: stop.reasons.map { PathStepReason(code: $0.code, text: $0.text, via: $0.via?.name, evidence: $0.evidence) },
                evidence: Self.evidence(first), target: .album(title: stop.entity.name, artist: by, albumID: nil),
                artistName: by.isEmpty ? nil : by, owned: stop.entity.owned, play: stop.play,
                story: PathStory.compose(stop.reasons, start: p.start.name, stop: stop.entity.name),
                firstVia: first?.via, firstCode: first?.code ?? "", creditRole: first?.evidence.first?.relation,
                firstEvidence: first?.evidence ?? [],
                anchors: PathStep.linkAnchors(stop.reasons))
        }
        if let h = p.history, h.state == "ok", steps.isEmpty, h.filteredOut > 0 {
            let most = h.littlePlaysBelow - 1
            empty = "Every album these credits reach is one you have already played more than \(most) \(most == 1 ? "time" : "times"), so there is no gap to list."
        }
        var n = Self.historyNotes(p.history)
        if let t = p.truncated { n.append(Self.truncation(t)) }
        notes = n
        capped = p.capped
        startType = p.start.type
    }

    public init(album s: SonicAlbumNeighbours) {
        let of = s.seeds.count
        steps = s.stops.enumerated().map { i, stop in
            let tracks = of > 0 ? "\(stop.matchCount) of \(of) tracks" : "\(stop.matchCount) \(stop.matchCount == 1 ? "track" : "tracks")"
            return PathStep(
                id: i, name: stop.album, detail: stop.artist, why: tracks, year: stop.year,
                cover: .init(title: stop.album, artist: stop.artist, albumID: stop.albumID, coverArt: stop.coverArt), symbol: "opticaldisc",
                reasons: stop.reasonText.map { [PathStepReason(code: "sonic_neighbour", text: $0, via: nil)] } ?? [], evidence: nil,
                target: .album(title: stop.album, artist: stop.artist, albumID: stop.albumID),
                artistName: stop.artist.isEmpty ? nil : stop.artist, owned: true)
        }
        var n: [String] = []
        if !s.skipped.isEmpty { n.append("\(s.skipped.count) \(s.skipped.count == 1 ? "track has" : "tracks have") no sound analysis and \(s.skipped.count == 1 ? "was" : "were") skipped.") }
        if let t = s.truncated { n.append(Self.truncation(t)) }
        notes = n
        seeds = of
    }

    /// Replaces the server placeholder "the artist you started from" with the actual starting artist's name.
    static func replacingStartArtist(in text: String, with artist: String) -> String {
        let name = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return text }
        return text.replacingOccurrences(of: "the artist you started from", with: name, options: .caseInsensitive)
    }

    /// An artist path. A step is a song (Follow the Musician), an artist (Sideman, Scene), an album (Label) or a recording
    /// (Composition); the columns follow the Android rows.
    public init(artist p: KnowledgePaths, kind: PathKind) {
        let startArtist = p.start.name
        steps = p.stops.enumerated().map { i, stop in
            let first = stop.reasons.first
            let name = stop.entity.name
            let reasons = stop.reasons.map {
                PathStepReason(code: $0.code, text: Self.replacingStartArtist(in: $0.text, with: startArtist), via: $0.via?.name, evidence: $0.evidence)
            }
            let owned = stop.entity.owned
            func step(_ n: String, _ detail: String, _ why: String, symbol: String, cover: PathStep.AlbumCover? = nil,
                      target: PathTarget?, artist: String?) -> PathStep {
                PathStep(id: i, name: n, detail: detail, why: why, year: nil, cover: cover, symbol: symbol, reasons: reasons,
                         evidence: Self.evidence(first), target: target, artistName: artist, owned: owned,
                         firstVia: first?.via, firstCode: first?.code ?? "", creditRole: first?.evidence.first?.relation,
                         firstEvidence: first?.evidence ?? [],
                         anchors: PathStep.linkAnchors(stop.reasons))
            }
            switch kind {
            case .followTheMusician:
                let album = stop.album ?? "", by = stop.albumArtist ?? ""
                let who = stop.reasons.first(where: { ["artist", "person", "group"].contains($0.via?.type ?? "") })?.via?.name
                return step(name, [album, by].filter { !$0.isEmpty }.joined(separator: " · "),
                            who ?? first.map { Self.replacingStartArtist(in: $0.text, with: startArtist) } ?? "", symbol: "music.note",
                            cover: album.isEmpty || by.isEmpty ? nil : .init(title: album, artist: by, albumID: nil, coverArt: nil),
                            target: !album.isEmpty && !by.isEmpty ? .album(title: album, artist: by, albumID: nil) : (by.isEmpty ? nil : .artist(name: by)),
                            artist: by.isEmpty ? nil : by)
            case .sidemanToLeader:
                let release = stop.reasons.first(where: { $0.via?.type == "release" })?.via?.name
                return step(name, release.map { "Led \($0)" } ?? "", first?.anchor.map { "Played on \($0.name)" } ?? "", symbol: "person.fill",
                            target: .artist(name: name), artist: name)
            case .labelPath:
                let by = stop.albumArtist ?? ""
                return step(name, by, first?.via?.name ?? "", symbol: "opticaldisc",
                            cover: by.isEmpty ? nil : .init(title: name, artist: by, albumID: nil, coverArt: nil),
                            target: by.isEmpty ? nil : .album(title: name, artist: by, albumID: nil), artist: by.isEmpty ? nil : by)
            case .compositionPath:
                let who = stop.artist ?? ""
                return step(who.isEmpty ? "Artist not listed" : who, name, first?.via?.name ?? "", symbol: "music.note",
                            target: who.isEmpty ? nil : .artist(name: who), artist: who.isEmpty ? nil : who)
            case .scenePath:
                return step(name, ["person": "Person", "group": "Group"][stop.entity.type] ?? "Artist", first?.via.map { "From \($0.name)" } ?? "",
                            symbol: "person.fill", target: .artist(name: name), artist: name)
            case .influencePath:
                let rel = first?.code == "influenced" ? "Influenced by \(p.start.name)" : "Influenced \(p.start.name)"
                return step(name, ["person": "Person", "group": "Group"][stop.entity.type] ?? "Artist", rel,
                            symbol: "person.fill", target: .artist(name: name), artist: name)
            }
        }
        // Deduplicate and order artist paths cleanly.
        var seen = Set<String>()
        switch kind {
        case .followTheMusician:
            // Show only one track from the same album (and collapse duplicate song titles when no album is present).
            steps = steps.filter { s in
                if let c = s.cover {
                    return seen.insert("album:\(PathTrail.fold(c.title))|\(PathTrail.fold(c.artist))").inserted
                }
                return seen.insert("song:\(PathTrail.fold(s.name))").inserted
            }.enumerated().map { i, s in s.with(id: i) }
        case .labelPath:
            steps = steps.filter { s in
                guard let key = s.artistName.map({ $0.lowercased() }) else { return true }
                return seen.insert(key).inserted
            }.enumerated().map { i, s in s.with(id: i) }
        case .compositionPath:
            // Don't repeat the same artist under the same work.
            steps = steps.filter { s in
                guard let artist = s.artistName else { return true }
                let work = PathTrail.fold(s.firstVia?.name ?? "")
                return seen.insert("\(work)|\(PathTrail.fold(artist))").inserted
            }.enumerated().map { i, s in s.with(id: i) }
        case .sidemanToLeader:
            // Unowned albums/artists appear first, preserving server order within each bucket.
            let unowned = steps.filter { !$0.owned }
            let owned = steps.filter(\.owned)
            steps = (unowned + owned).enumerated().map { i, s in s.with(id: i) }
        case .scenePath, .influencePath:
            break
        }
        notes = p.truncated.map { [Self.truncation($0)] } ?? []
        startType = p.start.type
    }
}

/// One tab of a Paths sheet.
public struct PathTabSpec: Identifiable {
    public let id: String
    public let label: String
    let summary: (PathAnswer?) -> String
    public let empty: String
    let load: (LibrarianClient) async throws -> PathAnswer
}

/// A Paths sheet, for an album or an artist: one tab per path, asked only while the sheet is open and never saved.
@MainActor @Observable
public final class PathsSheetModel: Identifiable {
    public enum Phase: Equatable { case loading, ready(PathAnswer), failed(String) }
    public enum Subject: Sendable { case album, artist }
    public let id = UUID()
    public let subject: Subject
    public let title: String
    public let artist: String
    /// For an album sheet, its Navidrome id.
    public let albumID: String?
    let tabs: [PathTabSpec]
    public var tabID: String
    /// The `PathStep.id` of the selected step (a server index).
    public var selected: Int?
    /// The album's year, for the header line; nil when it is not known (0).
    public let year: Int?
    /// Which steps the trail shows. Starts at All each time the sheet opens, and applies only where `offersFilter` is true.
    public private(set) var filter: PathFilter = .all
    public private(set) var phases: [String: Phase] = [:]
    /// The Navidrome id of the artist or album, for "Request update".
    public var subjectID: String?
    /// Tabs whose last failure was "not in the knowledge store yet" (404).
    public private(set) var notInStore: Set<String> = []
    /// What the "Request update" button is doing: nil when idle.
    public private(set) var updateNote: String?
    public private(set) var updating = false

    init(subject: Subject, title: String, artist: String, albumID: String?, year: Int = 0, tabs: [PathTabSpec]) {
        self.subject = subject; self.title = title; self.artist = artist; self.albumID = albumID; self.tabs = tabs
        self.year = year > 0 ? year : nil
        subjectID = albumID
        tabID = tabs[0].id
    }

    public var canRequestUpdate: Bool { notInStore.contains(tabID) && subjectID != nil }

    /// Asks the worker to add this artist or album to the store, waits for it, then reads the tab again.
    public func requestUpdate(librarian: LibrarianClient?) async {
        guard let librarian, let id = subjectID, !updating else { return }
        let name = subject == .album ? "album" : "artist"
        updating = true; updateNote = "Asking the server…"
        defer { updating = false }
        do {
            var result = try await librarian.requestStoreUpdate(subject: name, id: id)
            var polls = 0
            while !result.finished, polls < 60 {
                updateNote = "The server is updating its store…"
                try await Task.sleep(for: .seconds(3))
                result = try await librarian.storeUpdateStatus(subject: name, id: id)
                polls += 1
            }
            switch result.state {
            case "done": updateNote = nil; await load(librarian: librarian, retry: true)
            case "failed": updateNote = result.message ?? "The server could not add this."
            default: updateNote = "The server is still working on it. Try again in a minute."
            }
        } catch { updateNote = "The server could not be reached. Try again." }
    }

    /// An album's sheet: Neighbours by Ear only when sonic similarity is reported.
    public convenience init(albumTitle: String, artist: String, albumID: String, year: Int = 0, sonicAvailable: Bool) {
        let tabs = AlbumPathTab.available(sonic: sonicAvailable).map { t in
            PathTabSpec(
                id: t.id, label: t.label, summary: { t.summary(album: albumTitle, seeds: $0?.seeds ?? 0) },
                empty: "No \(t.fullName) path from \(albumTitle) yet. A path appears only when every step has evidence.",
                load: { lib in
                    if let kind = t.graph { return PathAnswer(album: try await lib.albumPaths(albumID: albumID, kind: kind)) }
                    return PathAnswer(album: try await lib.sonicAlbumNeighbours(albumID: albumID))
                })
        }
        self.init(subject: .album, title: albumTitle, artist: artist, albumID: albumID, year: year, tabs: tabs)
    }

    /// An artist's sheet: the five kinds. `mbid` resolves the artist's MusicBrainz id (it needs the Navidrome artist record).
    public convenience init(artistName: String, mbid: @escaping @Sendable () async throws -> String?) {
        let tabs = PathKind.allCases.map { kind in
            PathTabSpec(
                id: kind.rawValue, label: kind.label, summary: { kind.summary(artist: artistName, startType: $0?.startType ?? "") },
                empty: "No \(kind.label) path from \(artistName) yet. A path appears only when every step has evidence.",
                load: { lib in
                    guard let id = try await mbid(), !id.isEmpty else { throw DiscairError.server(status: 404, message: nil) }
                    return PathAnswer(artist: try await lib.knowledgePaths(mbid: id, type: "artist", kind: kind), kind: kind)
                })
        }
        self.init(subject: .artist, title: artistName, artist: artistName, albumID: nil, tabs: tabs)
    }

    public var tabLabels: [(id: String, label: String)] { tabs.map { ($0.id, $0.label) } }
    var tab: PathTabSpec { tabs.first { $0.id == tabID } ?? tabs[0] }
    public var tabLabel: String { tab.label }
    public var emptyText: String { answer?.empty ?? tab.empty }
    public var phase: Phase { phases[tabID] ?? .loading }
    public var answer: PathAnswer? { if case .ready(let a) = phase { a } else { nil } }
    public var summary: String { tab.summary(answer) }
    public var steps: [PathStep] { answer?.steps ?? [] }
    public var step: PathStep? { selected.flatMap { id in steps.first { $0.id == id } } }
    public var heading: String { "Paths from \(title)" }

    // MARK: Trail

    /// What the chosen tab's steps are, for the Trail's link rules; nil for a tab id this sheet does not know.
    func context(for id: String) -> PathContext? {
        switch subject {
        case .album: AlbumPathTab(rawValue: id).map(PathContext.album)
        case .artist: PathKind(rawValue: id).map(PathContext.artist)
        }
    }
    var context: PathContext? { context(for: tabID) }
    /// What the Trail calls the start: the album's title or the artist's name.
    private var start: String { subject == .album ? title : artist }

    /// Every group of the chosen tab's answer, before the filter.
    public var allGroups: [PathTrailGroup] {
        guard let answer, let context else { return [] }
        return PathTrail.groups(answer, context: context, start: start)
    }
    /// The filter is offered only when the answer holds both owned and not-owned steps and is not flat.
    public var offersFilter: Bool { answer.map { PathTrail.offersFilter($0, groups: allGroups) } ?? false }
    /// The filter in force: All wherever the filter is not offered.
    public var activeFilter: PathFilter { offersFilter ? filter : .all }
    /// The groups the trail draws.
    public var groups: [PathTrailGroup] { PathTrail.visible(allGroups, steps: steps, filter: activeFilter) }
    /// Step ids in the order the trail shows them, which the arrow keys walk.
    public var order: [Int] { PathTrail.order(groups) }
    /// The notes under the trail: the answer's own and the capped sentences no group carries.
    public var looseNotes: [String] { answer.map { PathTrail.looseNotes($0, groups: allGroups) } ?? [] }
    /// How many steps a tab holds, once it has been read (the count beside its name); nil before.
    public func count(for tab: String) -> Int? { if case .ready(let a)? = phases[tab] { a.steps.count } else { nil } }

    public func choose(_ id: String) { tabID = id; selected = nil; selectFirstIfNeeded() }

    /// Changes the filter; a selected step it hides gives way to the first step it shows.
    public func setFilter(_ f: PathFilter) { filter = f; selectFirstIfNeeded() }

    /// Keeps a step selected whenever one is shown: the first in the trail's order, so the bar is never empty.
    private func selectFirstIfNeeded() {
        let shown = order
        if let selected, shown.contains(selected) { return }
        selected = shown.first
    }

    /// Moves to the previous (`d < 0`) or next step in the trail's order and stops at the ends.
    public func move(by d: Int) {
        let shown = order
        guard !shown.isEmpty else { return }
        let at = selected.flatMap { shown.firstIndex(of: $0) } ?? (d > 0 ? -1 : shown.count)
        selected = shown[min(max(at + d, 0), shown.count - 1)]
    }

    /// Puts a tab back to loading, for the render tests.
    func clearForPreview(_ tab: String) { phases[tab] = nil }

    /// Shows a failed tab without a server, for the render tests (the sentence is the one `failure` gives a 404).
    func showForPreview(failed tab: String, notInStore: Bool = true) {
        phases[tab] = .failed(Self.failure(DiscairError.server(status: 404, message: nil), subject: subject))
        if notInStore { self.notInStore.insert(tab) }
    }

    static func failure(_ error: Error, subject: Subject) -> String {
        let thing = subject == .album ? "album" : "artist"
        guard let e = error as? DiscairError else { return "Could not read this path." }
        if case .server(let status, _) = e {
            switch status {
            case 400: return "The server can't build this path for the \(thing)."
            case 404: return "This \(thing) isn't in the server's knowledge store yet."
            case 422: return "The server rejected the request."
            case 501: return "The server can't build this path yet."
            case 502: return "The server couldn't read its knowledge store. Try again later."
            default: break
            }
        }
        return AcquisitionModel.text(e)
    }

    /// Keeps a read answer. The first step in the trail's order is selected when the tab is the one shown, so the pane and the
    /// buttons are never empty.
    func receive(_ answer: PathAnswer, for id: String) {
        phases[id] = .ready(answer)
        if tabID == id, selected == nil { selectFirstIfNeeded() }
    }

    /// Reads the chosen tab once (a read answer is kept); `retry` asks again after a failure.
    public func load(librarian: LibrarianClient?, retry: Bool = false) async {
        let id = tabID, spec = tab
        if !retry, case .ready? = phases[id] { return }
        phases[id] = .loading
        notInStore.remove(id)
        guard let librarian else { phases[id] = .failed("Paths need the server."); return }
        do {
            let answer = try await spec.load(librarian)
            receive(answer, for: id)
        } catch {
            if case DiscairError.server(404, _) = error { notInStore.insert(id) }
            phases[id] = .failed(Self.failure(error, subject: subject))
        }
    }
}
