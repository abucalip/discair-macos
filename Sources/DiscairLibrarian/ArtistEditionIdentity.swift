import DiscairCore
import Foundation

/// One credited spelling or localized name variant associated with an owned artist.
public struct CreditedSpelling: Decodable, Equatable, Sendable, Hashable {
    public let text: String
    public let source: String
    public let lang: String
    public let creditedReleaseID: String

    enum CodingKeys: String, CodingKey {
        case text, source, lang
        case creditedReleaseID = "credited_release_id"
    }

    public init(text: String, source: String = "", lang: String = "", creditedReleaseID: String = "") {
        self.text = text
        self.source = source
        self.lang = lang
        self.creditedReleaseID = creditedReleaseID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = ((try? c.decode(String.self, forKey: .text)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        source = (try? c.decode(String.self, forKey: .source)) ?? ""
        lang = (try? c.decode(String.self, forKey: .lang)) ?? ""
        creditedReleaseID = (try? c.decode(String.self, forKey: .creditedReleaseID)) ?? ""
    }
}

/// One linked artist, member, collaborator, or label in the artist's neighborhood.
public struct ArtistNeighbor: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { "\(source)|\(kind)|\(remoteID)|\(role ?? "")" }
    public let source: String
    public let kind: String
    public let remoteID: String
    public let name: String?
    public let role: String?
    public let direction: String?
    public let attributes: [String]

    enum CodingKeys: String, CodingKey {
        case source, kind, name, role, direction, attributes
        case remoteID = "id"
    }

    public init(
        source: String,
        kind: String,
        remoteID: String,
        name: String? = nil,
        role: String? = nil,
        direction: String? = nil,
        attributes: [String] = []
    ) {
        self.source = source
        self.kind = kind
        self.remoteID = remoteID
        self.name = name
        self.role = role
        self.direction = direction
        self.attributes = attributes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = (try? c.decode(String.self, forKey: .source)) ?? ""
        kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
        remoteID = (try? c.decode(String.self, forKey: .remoteID)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name))?.trimmingCharacters(in: .whitespacesAndNewlines)
        role = (try? c.decodeIfPresent(String.self, forKey: .role))?.trimmingCharacters(in: .whitespacesAndNewlines)
        direction = try? c.decodeIfPresent(String.self, forKey: .direction)
        attributes = (try? c.decodeIfPresent([String].self, forKey: .attributes)) ?? []
    }
}

/// A cached localized artist biography entry keyed by language code.
public struct LocalizedBiography: Decodable, Equatable, Sendable {
    public let bio: String
    public let url: URL?
    public let source: String?

    enum CodingKeys: String, CodingKey { case bio, url, source }

    public init(bio: String, url: URL? = nil, source: String? = nil) {
        self.bio = bio
        self.url = url
        self.source = source
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bio = ((try? c.decode(String.self, forKey: .bio)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        url = (try? c.decodeIfPresent(String.self, forKey: .url))
            .flatMap(URL.init(string:))
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
        source = (try? c.decodeIfPresent(String.self, forKey: .source))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// An attributed artist portrait from Wikimedia Commons or the server's portrait cache.
public struct ArtistPortrait: Decodable, Equatable, Sendable {
    public let url: String
    public let sourceURL: URL?

    enum CodingKeys: String, CodingKey {
        case url
        case sourceURL = "source_url"
    }

    public init(url: String, sourceURL: URL? = nil) {
        self.url = url
        self.sourceURL = sourceURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = (try? c.decode(String.self, forKey: .url)) ?? ""
        sourceURL = (try? c.decodeIfPresent(String.self, forKey: .sourceURL))
            .flatMap(URL.init(string:))
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
    }
}

/// Static curated archive or reissue-label reference link relevant to an owned artist.
public struct ArtistContextLink: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let category: String
    public let region: String
    public let url: URL?
    public let description: String

    enum CodingKeys: String, CodingKey { case id, title, category, region, url, description }

    public init(id: String, title: String, category: String, region: String, url: URL?, description: String) {
        self.id = id
        self.title = title
        self.category = category
        self.region = region
        self.url = url
        self.description = description
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        title = ((try? c.decode(String.self, forKey: .title)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        category = (try? c.decode(String.self, forKey: .category)) ?? ""
        region = (try? c.decode(String.self, forKey: .region)) ?? ""
        url = (try? c.decodeIfPresent(String.self, forKey: .url))
            .flatMap(URL.init(string:))
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
        description = ((try? c.decode(String.self, forKey: .description)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Unified identity, multilingual metadata, and curated reference links on an owned artist page.
public struct ArtistIdentityMetadata: Decodable, Equatable, Sendable {
    public let canonicalID: String?
    public let canonicalKey: String?
    public let navidromeIDs: [String]
    public let creditedSpellings: [CreditedSpelling]
    public let providerIDs: [String: [String]]
    public let neighbors: [ArtistNeighbor]
    public let biographies: [String: LocalizedBiography]
    public let portrait: ArtistPortrait?
    public let contextLinks: [ArtistContextLink]

    enum CodingKeys: String, CodingKey {
        case canonicalID = "canonical_id"
        case canonicalKey = "canonical_key"
        case navidromeIDs = "navidrome_ids"
        case creditedSpellings = "credited_spellings"
        case providerIDs = "provider_ids"
        case neighbors
        case biographies
        case portrait
        case contextLinks = "context_links"
    }

    public init(
        canonicalID: String? = nil,
        canonicalKey: String? = nil,
        navidromeIDs: [String] = [],
        creditedSpellings: [CreditedSpelling] = [],
        providerIDs: [String: [String]] = [:],
        neighbors: [ArtistNeighbor] = [],
        biographies: [String: LocalizedBiography] = [:],
        portrait: ArtistPortrait? = nil,
        contextLinks: [ArtistContextLink] = []
    ) {
        self.canonicalID = canonicalID
        self.canonicalKey = canonicalKey
        self.navidromeIDs = navidromeIDs
        self.creditedSpellings = creditedSpellings
        self.providerIDs = providerIDs
        self.neighbors = neighbors
        self.biographies = biographies
        self.portrait = portrait
        self.contextLinks = contextLinks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        canonicalID = (try? c.decodeIfPresent(String.self, forKey: .canonicalID)).flatMap { $0.isEmpty ? nil : $0 }
        canonicalKey = (try? c.decodeIfPresent(String.self, forKey: .canonicalKey)).flatMap { $0.isEmpty ? nil : $0 }
        navidromeIDs = (try? c.decodeIfPresent([String].self, forKey: .navidromeIDs)) ?? []
        creditedSpellings = ((try? c.decodeIfPresent([CreditedSpelling].self, forKey: .creditedSpellings)) ?? []).filter { !$0.text.isEmpty }
        providerIDs = (try? c.decodeIfPresent([String: [String]].self, forKey: .providerIDs)) ?? [:]
        neighbors = (try? c.decodeIfPresent([ArtistNeighbor].self, forKey: .neighbors)) ?? []
        biographies = ((try? c.decodeIfPresent([String: LocalizedBiography].self, forKey: .biographies)) ?? [:]).filter { !$0.value.bio.isEmpty }
        portrait = try? c.decodeIfPresent(ArtistPortrait.self, forKey: .portrait)
        contextLinks = ((try? c.decodeIfPresent([ArtistContextLink].self, forKey: .contextLinks)) ?? []).filter { !$0.title.isEmpty && $0.url != nil }
    }

    public var isEmpty: Bool {
        canonicalID == nil && navidromeIDs.isEmpty && creditedSpellings.isEmpty && providerIDs.isEmpty
            && neighbors.isEmpty && biographies.isEmpty && portrait == nil && contextLinks.isEmpty
    }

    /// Deduplicated alternate spellings excluding exact case-insensitive matches of the primary artist name.
    public func alternateSpellings(excluding primaryName: String) -> [String] {
        let primaryFold = primaryName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var seen = Set<String>([primaryFold])
        var result: [String] = []
        for entry in creditedSpellings {
            let trimmed = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }
}

/// Owner decision action for a pair of owned library artist IDs.
public enum ArtistIdentityDecisionAction: String, Encodable, Equatable, Sendable {
    case same
    case different
    case automatic
}

public struct ArtistIdentityDecisionResponse: Decodable, Equatable, Sendable {
    public let artistID: String
    public let otherID: String
    public let action: String
    public let canonicalID: String?

    enum CodingKeys: String, CodingKey {
        case artistID = "artist_id"
        case otherID = "other_id"
        case action
        case canonicalID = "canonical_id"
    }
}

public struct ArtistDiscogsAnchorResponse: Decodable, Equatable, Sendable {
    public let artistID: String
    public let discogsID: String?

    enum CodingKeys: String, CodingKey {
        case artistID = "artist_id"
        case discogsID = "discogs_id"
    }
}

// MARK: - Edition, Recording & Work Identity

public struct EditionCandidate: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { releaseMBID }
    public let releaseMBID: String
    public let score: Int
    public let evidence: [String: Int]
    public let sourceURL: URL?

    enum CodingKeys: String, CodingKey {
        case releaseMBID = "release_mbid"
        case score, evidence
        case sourceURL = "source_url"
    }

    public init(releaseMBID: String, score: Int, evidence: [String: Int] = [:], sourceURL: URL? = nil) {
        self.releaseMBID = releaseMBID
        self.score = score
        self.evidence = evidence
        self.sourceURL = sourceURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        releaseMBID = (try? c.decode(String.self, forKey: .releaseMBID)) ?? ""
        score = (try? c.decode(Int.self, forKey: .score)) ?? 0
        evidence = (try? c.decode([String: Int].self, forKey: .evidence)) ?? [:]
        sourceURL = (try? c.decodeIfPresent(String.self, forKey: .sourceURL))
            .flatMap(URL.init(string:))
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
    }
}

public struct AttributedEditionValue<Value: Decodable & Equatable & Sendable>: Decodable, Equatable, Sendable {
    public let value: Value
    public let sourceURL: URL?

    enum CodingKeys: String, CodingKey {
        case value
        case sourceURL = "source_url"
    }

    public init(value: Value, sourceURL: URL? = nil) {
        self.value = value
        self.sourceURL = sourceURL
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = try c.decode(Value.self, forKey: .value)
        sourceURL = (try? c.decodeIfPresent(String.self, forKey: .sourceURL))
            .flatMap(URL.init(string:))
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
    }
}

public struct EditionLabelCatalog: Decodable, Equatable, Sendable, Hashable {
    public let label: String?
    public let catalogNumber: String?

    enum CodingKeys: String, CodingKey {
        case label
        case catalogNumber = "catalog_number"
    }

    public init(label: String? = nil, catalogNumber: String? = nil) {
        self.label = label
        self.catalogNumber = catalogNumber
    }

    public var formatted: String {
        [label?.trimmingCharacters(in: .whitespacesAndNewlines), catalogNumber?.trimmingCharacters(in: .whitespacesAndNewlines)]
            .compactMap { $0?.isEmpty == false ? $0 : nil }
            .joined(separator: " · ")
    }
}

public struct EditionFields: Decodable, Equatable, Sendable {
    public let title: AttributedEditionValue<String>?
    public let editionDate: AttributedEditionValue<String>?
    public let originalReleaseDate: AttributedEditionValue<String>?
    public let releaseGroupMBID: AttributedEditionValue<String>?
    public let barcode: AttributedEditionValue<String>?
    public let formats: AttributedEditionValue<[String]>?
    public let labelCatalogNumbers: AttributedEditionValue<[EditionLabelCatalog]>?
    public let sleeve: AttributedEditionValue<String>?

    enum CodingKeys: String, CodingKey {
        case title
        case editionDate = "edition_date"
        case originalReleaseDate = "original_release_date"
        case releaseGroupMBID = "release_group_mbid"
        case barcode
        case formats
        case labelCatalogNumbers = "label_catalog_numbers"
        case sleeve
    }

    public init(
        title: AttributedEditionValue<String>? = nil,
        editionDate: AttributedEditionValue<String>? = nil,
        originalReleaseDate: AttributedEditionValue<String>? = nil,
        releaseGroupMBID: AttributedEditionValue<String>? = nil,
        barcode: AttributedEditionValue<String>? = nil,
        formats: AttributedEditionValue<[String]>? = nil,
        labelCatalogNumbers: AttributedEditionValue<[EditionLabelCatalog]>? = nil,
        sleeve: AttributedEditionValue<String>? = nil
    ) {
        self.title = title
        self.editionDate = editionDate
        self.originalReleaseDate = originalReleaseDate
        self.releaseGroupMBID = releaseGroupMBID
        self.barcode = barcode
        self.formats = formats
        self.labelCatalogNumbers = labelCatalogNumbers
        self.sleeve = sleeve
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try? c.decodeIfPresent(AttributedEditionValue<String>.self, forKey: .title)
        editionDate = try? c.decodeIfPresent(AttributedEditionValue<String>.self, forKey: .editionDate)
        originalReleaseDate = try? c.decodeIfPresent(AttributedEditionValue<String>.self, forKey: .originalReleaseDate)
        releaseGroupMBID = try? c.decodeIfPresent(AttributedEditionValue<String>.self, forKey: .releaseGroupMBID)
        barcode = try? c.decodeIfPresent(AttributedEditionValue<String>.self, forKey: .barcode)
        formats = try? c.decodeIfPresent(AttributedEditionValue<[String]>.self, forKey: .formats)
        labelCatalogNumbers = try? c.decodeIfPresent(AttributedEditionValue<[EditionLabelCatalog]>.self, forKey: .labelCatalogNumbers)
        sleeve = try? c.decodeIfPresent(AttributedEditionValue<String>.self, forKey: .sleeve)
    }
}

public struct WorkCredit: Decodable, Equatable, Sendable, Hashable {
    public let role: String
    public let name: String?
    public let artistMBID: String?

    enum CodingKeys: String, CodingKey {
        case role, name
        case artistMBID = "artist_mbid"
    }

    public init(role: String, name: String? = nil, artistMBID: String? = nil) {
        self.role = role
        self.name = name
        self.artistMBID = artistMBID
    }
}

public struct MusicWork: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { mbid }
    public let mbid: String
    public let title: String?
    public let iswcs: [String]
    public let sourceURL: URL?
    public let credits: [WorkCredit]

    enum CodingKeys: String, CodingKey {
        case mbid, title, iswcs, credits
        case sourceURL = "source_url"
    }

    public init(mbid: String, title: String? = nil, iswcs: [String] = [], sourceURL: URL? = nil, credits: [WorkCredit] = []) {
        self.mbid = mbid
        self.title = title
        self.iswcs = iswcs
        self.sourceURL = sourceURL
        self.credits = credits
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mbid = (try? c.decode(String.self, forKey: .mbid)) ?? ""
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        iswcs = (try? c.decodeIfPresent([String].self, forKey: .iswcs)) ?? []
        sourceURL = (try? c.decodeIfPresent(String.self, forKey: .sourceURL))
            .flatMap(URL.init(string:))
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
        credits = (try? c.decodeIfPresent([WorkCredit].self, forKey: .credits)) ?? []
    }
}

public struct RecordingIdentity: Decodable, Equatable, Sendable {
    public let recordingMBID: String
    public let editionMBID: String
    public let evidence: String
    public let sourceURL: URL?
    public let works: [MusicWork]

    enum CodingKeys: String, CodingKey {
        case recordingMBID = "recording_mbid"
        case editionMBID = "edition_mbid"
        case evidence
        case sourceURL = "source_url"
        case works
    }

    public init(recordingMBID: String, editionMBID: String = "", evidence: String = "", sourceURL: URL? = nil, works: [MusicWork] = []) {
        self.recordingMBID = recordingMBID
        self.editionMBID = editionMBID
        self.evidence = evidence
        self.sourceURL = sourceURL
        self.works = works
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recordingMBID = (try? c.decode(String.self, forKey: .recordingMBID)) ?? ""
        editionMBID = (try? c.decode(String.self, forKey: .editionMBID)) ?? ""
        evidence = (try? c.decode(String.self, forKey: .evidence)) ?? ""
        sourceURL = (try? c.decodeIfPresent(String.self, forKey: .sourceURL))
            .flatMap(URL.init(string:))
            .flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
        works = (try? c.decodeIfPresent([MusicWork].self, forKey: .works)) ?? []
    }
}

public struct EditionIdentity: Decodable, Equatable, Sendable {
    public let status: String
    public let releaseMBID: String?
    public let candidates: [EditionCandidate]
    public let fields: EditionFields
    public let recordings: [String: RecordingIdentity]

    enum CodingKeys: String, CodingKey {
        case status
        case releaseMBID = "release_mbid"
        case candidates, fields, recordings
    }

    public init(
        status: String,
        releaseMBID: String? = nil,
        candidates: [EditionCandidate] = [],
        fields: EditionFields = EditionFields(),
        recordings: [String: RecordingIdentity] = [:]
    ) {
        self.status = status
        self.releaseMBID = releaseMBID
        self.candidates = candidates
        self.fields = fields
        self.recordings = recordings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = (try? c.decode(String.self, forKey: .status)) ?? "ambiguous"
        releaseMBID = (try? c.decodeIfPresent(String.self, forKey: .releaseMBID)).flatMap { $0.isEmpty ? nil : $0 }
        candidates = (try? c.decodeIfPresent([EditionCandidate].self, forKey: .candidates)) ?? []
        fields = (try? c.decodeIfPresent(EditionFields.self, forKey: .fields)) ?? EditionFields()
        recordings = (try? c.decodeIfPresent([String: RecordingIdentity].self, forKey: .recordings)) ?? [:]
    }

    public var isConfirmed: Bool { status.lowercased() == "confirmed" }

    /// Distinct musical works linked to recordings on this edition, ordered by title then MBID.
    public var distinctWorks: [MusicWork] {
        var byID: [String: MusicWork] = [:]
        for recording in recordings.values {
            for work in recording.works where !work.mbid.isEmpty {
                byID[work.mbid] = work
            }
        }
        return byID.values.sorted { ($0.title ?? $0.mbid).localizedCaseInsensitiveCompare($1.title ?? $1.mbid) == .orderedAscending }
    }
}

// MARK: - LibrarianClient Artist Identity Endpoints

public extension LibrarianClient {
    /// Confirm that two library artist IDs represent the same artist, split and block them, or revert to automatic matching.
    func setArtistIdentity(
        artistID: String,
        otherID: String,
        action: ArtistIdentityDecisionAction,
        canonicalID: String? = nil
    ) async throws -> ArtistIdentityDecisionResponse {
        struct Payload: Encodable {
            let action: String
            let canonical_id: String?
        }
        let body = try JSONEncoder().encode(Payload(action: action.rawValue, canonical_id: canonicalID))
        let path = "api/library/artists/\(Self.enc(artistID))/identity/\(Self.enc(otherID))"
        let (data, http) = try await authedSend("PUT", path, body: body)
        return try decode(ArtistIdentityDecisionResponse.self, data, http)
    }

    /// Set or clear the owner's verified Discogs artist ID for an owned artist.
    func setArtistDiscogsAnchor(artistID: String, discogsID: String?) async throws -> ArtistDiscogsAnchorResponse {
        let cleaned = discogsID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = (cleaned?.isEmpty == false) ? cleaned : nil
        struct Payload: Encodable {
            let discogs_id: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                if let discogs_id {
                    try c.encode(discogs_id, forKey: .discogs_id)
                } else {
                    try c.encodeNil(forKey: .discogs_id)
                }
            }
            enum CodingKeys: String, CodingKey { case discogs_id }
        }
        let body = try JSONEncoder().encode(Payload(discogs_id: effective))
        let path = "api/library/artists/\(Self.enc(artistID))/discogs-anchor"
        let (data, http) = try await authedSend("PUT", path, body: body)
        return try decode(ArtistDiscogsAnchorResponse.self, data, http)
    }
}
