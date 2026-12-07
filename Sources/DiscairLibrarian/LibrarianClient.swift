import DiscairCore
import Foundation

/// A dashboard pick (`GET /api/dashboard-picks`). Only fields present in
/// `android/contract-fixtures/librarian/dashboard_picks.json` are read; unknown fields are ignored.
public struct DashboardPick: Codable, Equatable, Sendable {
    public let artist: String
    public let album: String
    public let reason: String?
    public let genres: [String]?
    public let suggestedTracks: [String]?
    public let similarTo: [String]?
    public let dashboardCategory: String?
    public let discoveryCategory: String?
    /// The album's MusicBrainz release group, when the server sent `release_group_mbid` (docs/archive/completed/artwork.md, idea 9).
    public var releaseGroupMBID: String?
    /// The new-releases list sends its release group as `mbid`; other lists do not use this field for it.
    public var mbid: String?
    /// Star Operation S1c (DISC-09): why the server picked it. A bad value is dropped, never the list.
    public var because: PickBecause?

    /// The reason line for this pick, or nil when there is nothing honest to say.
    public var reasonLine: String? { pickReason(because: because, similarTo: similarTo ?? []) }

    enum CodingKeys: String, CodingKey {
        case artist, album, reason, genres, because
        case suggestedTracks = "suggested_tracks"
        case similarTo = "similar_to"
        case dashboardCategory = "dashboard_category"
        case discoveryCategory = "discovery_category"
        case releaseGroupMBID = "release_group_mbid"
        case mbid
    }
}

/// `because` on a personal pick: `{kind, names}`. Decoding never throws, so a malformed value costs only the reason line.
public struct PickBecause: Codable, Equatable, Sendable {
    public let kind: String?
    public let names: [String]

    public init(kind: String?, names: [String]) { self.kind = kind; self.names = names }

    public init(from decoder: any Decoder) throws {
        enum K: String, CodingKey { case kind, names }
        let c = try? decoder.container(keyedBy: K.self)
        kind = (try? c?.decodeIfPresent(String.self, forKey: .kind)) ?? nil
        names = ((try? c?.decodeIfPresent([String].self, forKey: .names)) ?? nil) ?? []
    }
}

/// The reason line for a personal pick (DISC-09). `tag` is a real seed: "Because you listen to ...". `similar_artists`
/// is genre overlap: "Shares genres with ...". An unknown kind, or no usable names, gives no `because` reason. An older
/// server sends only `similar_to`, the same overlap, so that gets the overlap wording. Nil when there is nothing to say.
public func pickReason(because: PickBecause?, similarTo: [String]) -> String? {
    let names = (because?.names ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    if !names.isEmpty {
        switch because?.kind {
        case "tag": return "Because you listen to " + names.joined(separator: ", ")
        case "similar_artists": return "Shares genres with " + names.joined(separator: ", ")
        default: break
        }
    }
    let overlap = similarTo.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    return overlap.isEmpty ? nil : "Shares genres with " + overlap.joined(separator: ", ")
}

public struct DashboardPicks: Decodable, Equatable, Sendable {
    public let items: [DashboardPick]
}

/// One discovery list (`GET /api/discovery/{list}`). Items share the dashboard pick shape; an empty list carries the
/// server's own `message` ("No saved list yet…"), which is shown as it is.
public struct DiscoveryList: Decodable, Equatable, Sendable {
    public let list: String?
    public let items: [DashboardPick]
    public let message: String?
    public let generatedAt: Double?

    enum CodingKeys: String, CodingKey { case list, items, message; case generatedAt = "generated_at" }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        list = try c.decodeIfPresent(String.self, forKey: .list)
        items = try c.decodeIfPresent([DashboardPick].self, forKey: .items) ?? []
        message = try c.decodeIfPresent(String.self, forKey: .message)
        generatedAt = try c.decodeIfPresent(Double.self, forKey: .generatedAt)
    }
}

/// Librarian client (ANDROID_CLIENT_CONTRACT 4.1 and 5.2): `GET /api/auth/status`, `POST /api/auth/login`,
/// `GET /api/dashboard-picks`. The session cookie lives in the transport's in-memory jar.
/// Any 401 triggers one re-login with the stored credential; a 429 is reported and never retried.
public struct AlbumDescription: Decodable, Equatable, Sendable {
    public let paragraphs: [String]
    public let source: String?
    public let url: String?
    public let license: String?
    public init(paragraphs: [String], source: String?, url: String?, license: String?) {
        self.paragraphs = paragraphs; self.source = source; self.url = url; self.license = license
    }
}

public struct AlbumReview: Decodable, Equatable, Sendable {
    public let source: String
    public let quote: String
    public let url: String
    public init(source: String, quote: String, url: String) { self.source = source; self.quote = quote; self.url = url }
}

public struct CritiqueBrainzReview: Decodable, Equatable, Sendable {
    public let id: String
    public let source: String
    public let origin: String?
    public let fullText: String?
    public let paragraphs: [String]
    public let quote: String?
    public let url: String
    public let language: String
    public let author: String
    public let rating: Int?
    public let license: String
    public let licenseUrl: String
    public let publishedOn: String?

    private enum CodingKeys: String, CodingKey {
        case id, source, origin, paragraphs, quote, url, language, author, rating, license
        case fullText = "full_text"
        case licenseUrl = "license_url"
        case publishedOn = "published_on"
    }

    public init(
        id: String,
        source: String = "CritiqueBrainz",
        origin: String? = nil,
        fullText: String? = nil,
        paragraphs: [String],
        quote: String? = nil,
        url: String,
        language: String,
        author: String,
        rating: Int? = nil,
        license: String,
        licenseUrl: String,
        publishedOn: String? = nil
    ) {
        self.id = id; self.source = source; self.origin = origin; self.fullText = fullText
        self.paragraphs = paragraphs; self.quote = quote; self.url = url; self.language = language
        self.author = author; self.rating = rating; self.license = license; self.licenseUrl = licenseUrl
        self.publishedOn = publishedOn
    }
}

public struct AlbumReviews: Decodable, Equatable, Sendable {
    public let critiquebrainz: [CritiqueBrainzReview]?
    public let reviews: [AlbumReview]
    public let retryable: Bool?
}

/// The answer to `GET /api/songs/{id}/peaks`: the server decodes each song once and keeps 1000 peaks.
public enum SongPeaks: Equatable, Sendable {
    case ready([Float])
    /// 202: the server is decoding the song; ask again in a few seconds.
    case pending
    /// 404 or an unreadable answer: no waveform for this song, and none is invented.
    case unavailable
}

public struct LibrarianClient: Sendable {
    public func radioExploreStreamURL(for preview: RadioExplorePreview) -> URL? {
        guard preview.previewURL.hasPrefix("/radio/preview/") else { return nil }
        return URL(string: preview.previewURL, relativeTo: base)?.absoluteURL
    }

    private let base: URL
    private let credential: Credential
    private let transport: any HTTPTransport
    private let tailscaleHint: @Sendable () -> Bool

    public init(baseURL: URL, credential: Credential,
                transport: any HTTPTransport = URLSessionTransport(keepCookies: true),
                tailscaleHint: @escaping @Sendable () -> Bool = { false }) throws {
        self.base = try AddressPolicy.validate(baseURL)
        self.credential = credential
        self.transport = transport
        self.tailscaleHint = tailscaleHint
    }

    /// `true` when the owner still has to create the account in the web UI (the app never does this).
    public func setupRequired() async throws -> Bool {
        struct Status: Decodable { let setup_required: Bool }
        let (data, http) = try await send("GET", "api/auth/status", body: nil)
        return try decode(Status.self, data, http).setup_required
    }

    public func login() async throws {
        struct Body: Encodable { let username: String; let password: String }
        let body = try credential.withPassword { try JSONEncoder().encode(Body(username: credential.username, password: $0)) }
        let (data, http) = try await send("POST", "api/auth/login", body: body)
        if let failure = failure(http, data) { throw failure }
    }

    public func dashboardPicks(count: Int = 10) async throws -> [DashboardPick] {
        let (data, http) = try await authedSend("GET", "api/dashboard-picks?count=\(min(max(count, 1), 30))", body: nil)
        return try decode(DashboardPicks.self, data, http).items
    }

    /// `GET /api/insights` (provisional route, not served yet; docs/contracts/SERVER_V2_CONTRACT.md). Only lenses the server marks enabled carry cards.
    public func insights(limit: Int = 20) async throws -> InsightsResponse {
        let (data, http) = try await authedSend("GET", "api/insights?limit=\(min(max(limit, 1), 100))", body: nil)
        return try decode(InsightsResponse.self, data, http)
    }

    /// `GET /api/insights/faded-favorites`: true time-windowed heavy-rotation albums gone quiet (MacHome Slice 7).
    public func fadedFavorites(limit: Int = 4) async throws -> FadedFavoritesResponse {
        let (data, http) = try await authedSend("GET", "api/insights/faded-favorites?limit=\(min(max(limit, 1), 20))", body: nil)
        return try decode(FadedFavoritesResponse.self, data, http)
    }

    /// `POST /api/insights/dismiss`: the card stays gone and feeds the suppression memory. `kind` and `key` are the card's own.
    public func dismissInsight(kind: String, key: String) async throws { try await insightWrite("dismiss", kind: kind, key: key) }
    /// `POST /api/insights/restore`: undoes a dismissal.
    public func restoreInsight(kind: String, key: String) async throws { try await insightWrite("restore", kind: kind, key: key) }
    /// `POST /api/insights/accept`: records that the owner acted on a card (feeds the lens scorecard only).
    public func acceptInsight(kind: String, key: String) async throws { try await insightWrite("accept", kind: kind, key: key) }

    private func insightWrite(_ verb: String, kind: String, key: String) async throws {
        let (data, http) = try await authedSend("POST", "api/insights/\(verb)", body: try json(["kind": kind, "key": key]))
        if let failure = failure(http, data) { throw failure }
    }

    /// `POST /api/feedback/events` (D-027, record-only): 1 to 100 skip or dismiss events. A rejected item in the answer must not be
    /// retried unchanged; an accepted duplicate means an earlier try already arrived.
    public func reportFeedback(_ events: [FeedbackEvent]) async throws -> FeedbackEventsResponse {
        guard !events.isEmpty, events.count <= FeedbackEvent.batchLimit else {
            throw DiscairError.server(status: 400, message: "A feedback batch holds 1 to \(FeedbackEvent.batchLimit) events.")
        }
        struct Body: Encodable { let events: [FeedbackEvent] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let (data, http) = try await authedSend("POST", "api/feedback/events", body: try encoder.encode(Body(events: events)))
        return try decode(FeedbackEventsResponse.self, data, http)
    }

    /// A saved discovery list, in the order the server gives it (`personal`, `classics`, `new_releases`, `for_me`).
    public func discoveryList(_ list: String, count: Int = 20) async throws -> DiscoveryList {
        let (data, http) = try await authedSend("GET", "api/discovery/\(list)?count=\(min(max(count, 1), 150))", body: nil)
        return try decode(DiscoveryList.self, data, http)
    }

    /// Builds a list that has no saved copy yet (the Android "Build this list" button).
    public func refreshDiscoveryList(_ list: String, count: Int = 20) async throws {
        let (data, http) = try await authedSend("POST", "api/discovery/\(list)/refresh", body: try json(["count": min(max(count, 1), 20)]))
        if let failure = failure(http, data) { throw failure }
    }

    // MARK: Acquisition and feedback (Android contract 5.3, macOS contract section 5)

    /// Get an album: the Librarian searches and queues the best source automatically (`auto_queue: true`).
    /// The result is the server's answer; nothing here assumes success.
    public func acquire(artist: String, album: String, metadata: [String: String] = [:]) async throws -> AcquireResult {
        let body = try json(["artist": artist, "album": album, "metadata": metadata, "auto_queue": true])
        let (data, http) = try await authedSend("POST", "api/acquire", body: body)
        return try decode(AcquireResult.self, data, http)
    }

    /// Get one song of an album; the best clear file is chosen by the server.
    public func acquireTrack(artist: String, album: String, title: String, trackNumber: Int? = nil, year: Int? = nil,
                             metadata: [String: String] = [:]) async throws -> AcquireResult {
        var payload: [String: Any] = ["artist": artist, "album": album, "title": title]
        if let trackNumber, trackNumber >= 1 { payload["track_number"] = trackNumber }
        if let year { payload["year"] = year }
        if !metadata.isEmpty { payload["metadata"] = metadata }
        let (data, http) = try await authedSend("POST", "api/acquire/track", body: try json(payload))
        return try decode(AcquireResult.self, data, http)
    }

    /// A snapshot of every job. The app polls this while a screen that shows jobs is visible (the SSE stream is a later step).
    public func acquisitions() async throws -> [Acquisition] {
        let (data, http) = try await authedSend("GET", "api/acquisitions", body: nil)
        return try decode(AcquisitionsPayload.self, data, http).acquisitions
    }

    /// Ask the server to switch the download source of a job that is downloading (409 when it is not).
    public func skipSource(artist: String, album: String) async throws {
        let (data, http) = try await authedSend("POST", "api/acquisitions/skip", body: try json(["artist": artist, "album": album]))
        if let failure = failure(http, data) { throw failure }
    }

    public func trackCandidates(artist: String, album: String, trackId: String) async throws -> [TrackCandidate] {
        let q = Self.query(artist, album) + "&track_id=\(Self.enc(trackId))"
        let (data, http) = try await authedSend("GET", "api/acquisitions/track-candidates?" + q, body: nil)
        return try decode(TrackCandidatesPayload.self, data, http).candidates ?? []
    }

    public func swapTrackSource(
        artist: String, album: String, trackId: String,
        username: String? = nil, filename: String? = nil, size: Int? = nil
    ) async throws {
        var payload: [String: Any] = ["artist": artist, "album": album, "track_id": trackId]
        if let username, let filename {
            payload["username"] = username
            payload["filename"] = filename
            if let size { payload["size"] = size }
        }
        let (data, http) = try await authedSend("POST", "api/acquisitions/track/swap", body: try json(payload))
        if let failure = failure(http, data) { throw failure }
    }

    public func retryTrack(artist: String, album: String, trackId: String) async throws {
        let (data, http) = try await authedSend("POST", "api/acquisitions/track/retry", body: try json(["artist": artist, "album": album, "track_id": trackId]))
        if let failure = failure(http, data) { throw failure }
    }

    public func skipTrack(artist: String, album: String, trackId: String) async throws {
        let (data, http) = try await authedSend("POST", "api/acquisitions/track/skip", body: try json(["artist": artist, "album": album, "track_id": trackId]))
        if let failure = failure(http, data) { throw failure }
    }

    public func setAutoSwitch(enabled: Bool) async throws {
        let (data, http) = try await authedSend("POST", "api/acquisitions/auto-switch", body: try json(["enabled": enabled]))
        if let failure = failure(http, data) { throw failure }
    }

    /// Dismiss a job. **This deletes the job's downloaded files on the server**, so callers confirm first.
    public func dismissAcquisition(artist: String, album: String) async throws -> String? {
        let (data, http) = try await authedSend("POST", "api/acquisitions/dismiss", body: try json(["artist": artist, "album": album]))
        return try decode(AcquireResult.self, data, http).message
    }

    /// Save, Not for me (`dismiss`), Never suggest (`dismiss_artist`) and removal from For me.
    public func feedback(artist: String, album: String, action: FeedbackAction, metadata: [String: String] = [:]) async throws {
        let body = try json(["artist": artist, "album": album, "action": action.rawValue, "metadata": metadata])
        let (data, http) = try await authedSend("POST", "api/discovery/feedback", body: body)
        if let failure = failure(http, data) { throw failure }
    }

    // MARK: Album page text (the web album page's Info and Reviews tabs)

    /// The album's description: Apple Music notes, else the Wikipedia lead, else no paragraphs.
    public func albumDescription(artist: String, album: String) async throws -> AlbumDescription {
        let (data, http) = try await authedSend("GET", "api/album-description?" + Self.query(artist, album), body: nil)
        return try decode(AlbumDescription.self, data, http)
    }

    /// Up to three outlets' summary lines with links. `retryable` means an outlet failed or was slow.
    public func albumReviews(artist: String, album: String, mbid: String? = nil) async throws -> AlbumReviews {
        var q = Self.query(artist, album)
        if let mbid, !mbid.isEmpty { q += "&mbid=\(Self.enc(mbid))" }
        let (data, http) = try await authedSend("GET", "api/album-reviews?" + q, body: nil)
        return try decode(AlbumReviews.self, data, http)
    }

    /// Waveform peaks for one song (`GET /api/songs/{id}/peaks`): 200 `{"bins", "peaks": [0...65535]}`, 202 pending, 404 none.
    public func songPeaks(id: String) async throws -> SongPeaks {
        struct Body: Decodable { let bins: Int?; let peaks: [Int]? }
        let (data, http) = try await authedSend("GET", "api/songs/\(Self.enc(id))/peaks", body: nil)
        switch http.statusCode {
        case 202: return .pending
        case 404: return .unavailable
        default:
            if let failure = failure(http, data) { throw failure }
            guard let peaks = try? JSONDecoder().decode(Body.self, from: data).peaks, !peaks.isEmpty, peaks.contains(where: { $0 > 0 })
            else { return .unavailable }
            return .ready(peaks.map { Float(min(max($0, 0), 65_535)) / 65_535 })
        }
    }

    static func query(_ artist: String, _ album: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=#?/")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return "artist=\(enc(String(artist.prefix(180))))&album=\(enc(String(album.prefix(180))))"
    }

    // MARK: Related artists and albums (the web album and artist pages)

    /// The related parts of an album page (`GET /api/albums/{artist_key}/{album_key}`, JSON form): similar artists, similar
    /// albums the library lacks, and the track list for the album (owned and missing tracks together).
    public func albumPage(artist: String, album: String, id: String? = nil, year: Int? = nil, mbid: String? = nil, keys: AlbumPageKeys? = nil) async throws -> AlbumPageRelated {
        let path = Self.albumPagePath(artist: artist, album: album, id: id, year: year, mbid: mbid, keys: keys)
        let (data, http) = try await authedSend("GET", path, body: nil)
        return try decode(AlbumPageEnvelope.self, data, http).related
    }

    /// Streams the album page over SSE (`Accept: text/event-stream`), yielding the accumulated `AlbumPageRelated` as each
    /// section (`album`, `tracks`, `similar_artists`, `similar_albums`) and `done` arrive. Falls back to JSON if the
    /// server or transport returns a single JSON body.
    public func albumPageStream(artist: String, album: String, id: String? = nil, year: Int? = nil, mbid: String? = nil, keys: AlbumPageKeys? = nil) -> AsyncThrowingStream<AlbumPageRelated, Error> {
        let path = Self.albumPagePath(artist: artist, album: album, id: id, year: year, mbid: mbid, keys: keys)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (events, http) = try await authedStream("GET", path)
                    if let failure = failure(http, Data()) {
                        continuation.finish(throwing: failure)
                        return
                    }
                    var page = AlbumPageRelated()
                    let decoder = JSONDecoder()
                    for try await ev in events {
                        let data = Data(ev.data.utf8)
                        switch ev.event {
                        case "section":
                            page.apply(sectionData: data, decoder: decoder)
                            continuation.yield(page)
                        case "done":
                            page.apply(doneData: data, decoder: decoder)
                            continuation.yield(page)
                        case "capabilities":
                            break
                        default:
                            if ev.event == nil, let envelope = try? decoder.decode(AlbumPageEnvelope.self, from: data) {
                                page = envelope.related
                                continuation.yield(page)
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: ErrorMapping.map(error, tailscaleHint: tailscaleHint()))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func albumPagePath(artist: String, album: String, id: String? = nil, year: Int? = nil, mbid: String? = nil, keys: AlbumPageKeys? = nil) -> String {
        let artistKey = keys.map { enc($0.artist) } ?? key(artist)
        let albumKey = keys.map { enc($0.album) } ?? key(album)
        let safeArtist = artistKey.isEmpty ? "_" : artistKey
        let safeAlbum = albumKey.isEmpty ? "_" : albumKey
        var q = nameQuery(artist: artist, name: album)
        if let id, !id.isEmpty { q += "&id=\(enc(id))" }
        if let year, year > 0 { q += "&year=\(year)" }
        if let mbid, !mbid.isEmpty { q += "&mbid=\(enc(mbid))" }
        return "api/albums/\(safeArtist)/\(safeAlbum)?\(q)"
    }

    /// Similar artists for an artist page (`GET /api/artists/{key}`, JSON form). The server marks which the library holds.
    public func artistPage(name: String, id: String? = nil, key artistKey: String? = nil) async throws -> ArtistPageRelated {
        var q = Self.nameQuery(artist: nil, name: name)
        if let id { q += "&id=" + Self.enc(id) }
        let encodedKey = (artistKey?.isEmpty == false ? Self.enc(artistKey!) : Self.key(name))
        let safeKey = encodedKey.isEmpty ? "_" : encodedKey
        let (data, http) = try await authedSend("GET", "api/artists/\(safeKey)?" + q, body: nil)
        return try decode(ArtistPageEnvelope.self, data, http).related
    }

    /// An artist photo (`GET /api/artist-image`), either an https address or a relative server portrait route.
    public func artistImageURL(name: String) async throws -> URL? {
        struct Lookup: Decodable { let artworkUrl: String?; enum CodingKeys: String, CodingKey { case artworkUrl = "artwork_url" } }
        let (data, http) = try await authedSend("GET", "api/artist-image?name=" + Self.enc(String(name.prefix(180))), body: nil)
        guard let s = try decode(Lookup.self, data, http).artworkUrl, let u = URL(string: s) else { return nil }
        if u.scheme == "https" { return u }
        if u.scheme == nil, u.host == nil, u.path.hasPrefix("/api/library/artists/"), u.path.hasSuffix("/portrait") {
            return u
        }
        return nil
    }

    public struct ArtistPhotoOption: Decodable, Sendable, Equatable, Identifiable {
        public let source: String
        public let artworkUrl: String
        public let matchedArtist: String?
        public var id: String { artworkUrl }
        enum CodingKeys: String, CodingKey {
            case source
            case artworkUrl = "artwork_url"
            case matchedArtist = "matched_artist"
        }
    }

    public struct ArtistPhotoChoice: Decodable, Sendable, Equatable {
        public let artworkUrl: String
        public let source: String
        enum CodingKeys: String, CodingKey {
            case artworkUrl = "artwork_url"
            case source
        }
    }

    public struct ArtistPhotoOptions: Decodable, Sendable, Equatable {
        public let artist: String
        public let chosen: ArtistPhotoChoice?
        public let options: [ArtistPhotoOption]
    }

    /// All available artist photo options (`GET /api/artist-image/options`).
    public func artistImageOptions(name: String) async throws -> ArtistPhotoOptions {
        let (data, http) = try await authedSend("GET", "api/artist-image/options?name=" + Self.enc(String(name.prefix(180))), body: nil)
        return try decode(ArtistPhotoOptions.self, data, http)
    }

    /// Stores the owner's chosen artist photo (`PUT /api/artist-image/choice`).
    public func setArtistImageChoice(name: String, artworkURL: String, source: String) async throws {
        struct Body: Encodable {
            let name: String
            let artwork_url: String
            let source: String
        }
        let body = try JSONEncoder().encode(Body(name: String(name.prefix(180)), artwork_url: artworkURL, source: source))
        let (data, http) = try await authedSend("PUT", "api/artist-image/choice", body: body)
        if let failure = failurePublic(http, data) { throw failure }
    }

    /// Clears the owner's chosen artist photo (`DELETE /api/artist-image/choice`).
    public func clearArtistImageChoice(name: String) async throws {
        let (data, http) = try await authedSend("DELETE", "api/artist-image/choice?name=" + Self.enc(String(name.prefix(180))), body: nil)
        if let failure = failurePublic(http, data) { throw failure }
    }

    /// The server's page key for a name: lower case, letters and digits, a leading "the" dropped ("The Beatles" is "beatles").
    static func key(_ name: String) -> String {
        var s = name.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        s = String(s.map { $0.isLetter || $0.isNumber ? $0 : " " })
        var words = s.split(separator: " ").map(String.init)
        if words.count > 1, words.first == "the" { words.removeFirst() }
        let k = words.joined(separator: " ")
        return k.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? ""
    }

    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=#?/")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func nameQuery(artist: String?, name: String) -> String {
        var parts: [String] = []
        if let artist { parts.append("artist=" + enc(String(artist.prefix(180)))) }
        parts.append("name=" + enc(String(name.prefix(180))))
        return parts.joined(separator: "&")
    }

    public struct ArtworkLookup: Equatable, Sendable {
        public let url: URL?
        public let retryable: Bool
        public init(url: URL?, retryable: Bool = false) {
            self.url = url
            self.retryable = retryable
        }
    }

    /// A cover for an album the library does not hold (`GET /api/artwork`), found by the server from public sources.
    /// Carries `retryable` when a provider failed transiently so callers can retry instead of caching a miss.
    public func artworkLookup(artist: String, album: String, rgid: String? = nil) async throws -> ArtworkLookup {
        struct Lookup: Decodable {
            let artworkUrl: String?
            let retryable: Bool?
            enum CodingKeys: String, CodingKey {
                case artworkUrl = "artwork_url"
                case retryable
            }
        }
        var q = Self.query(artist, album)
        if let rgid = rgid?.trimmingCharacters(in: .whitespacesAndNewlines), !rgid.isEmpty {
            q += "&rgid=\(Self.enc(rgid))"
        }
        let (data, http) = try await authedSend("GET", "api/artwork?" + q, body: nil)
        let decoded = try decode(Lookup.self, data, http)
        let url = decoded.artworkUrl.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        return ArtworkLookup(url: url, retryable: decoded.retryable ?? false)
    }

    /// A cover for an album the library does not hold (`GET /api/artwork`), found by the server from public sources.
    /// Nil when the server has none. Only https addresses are returned.
    public func artworkURL(artist: String, album: String, rgid: String? = nil) async throws -> URL? {
        try await artworkLookup(artist: artist, album: album, rgid: rgid).url
    }

    // MARK: Knowledge pages (read-only; the id is always a MusicBrainz id)

    public func knowledgeAlbum(mbid: String, type: String = "release") async throws -> KnowledgeAlbum {
        if type == "release" { return try await knowledge("album", mbid) }
        let q = "mbid=\(Self.enc(mbid))&type=\(Self.enc(type))"
        let (data, http) = try await authedSend("GET", "api/knowledge/album?\(q)", body: nil)
        return try decode(KnowledgeAlbum.self, data, http)
    }
    public func knowledgeAlbum(navidromeID: String) async throws -> KnowledgeAlbum {
        let q = "navidrome_id=\(Self.enc(navidromeID))"
        let (data, http) = try await authedSend("GET", "api/knowledge/album?\(q)", body: nil)
        return try decode(KnowledgeAlbum.self, data, http)
    }
    public func knowledgePerson(mbid: String) async throws -> KnowledgePerson { try await knowledge("person", mbid) }
    public func knowledgeLabel(mbid: String) async throws -> KnowledgeLabel { try await knowledge("label", mbid) }
    public func knowledgeWork(mbid: String) async throws -> KnowledgeWork { try await knowledge("work", mbid) }
    public func knowledgeRecordingWorks(mbid: String) async throws -> KnowledgeRecordingWorks { try await knowledge("recording-works", mbid) }

    public func knowledgePlace(mbid: String) async throws -> KnowledgePlace { try await knowledge("place", mbid) }
    /// Every place with stated coordinates and its recording counts, for the atlas map.
    public func knowledgeAtlas(limit: Int = 500) async throws -> KnowledgeAtlas {
        let (data, http) = try await authedSend("GET", "api/knowledge/atlas?limit=\(limit)", body: nil)
        return try decode(KnowledgeAtlas.self, data, http)
    }
    /// Dated albums and events of an artist, person or group, undated ones last.
    public func knowledgeTimeline(mbid: String, type: String = "artist", limit: Int = 200) async throws -> KnowledgeTimeline {
        let (data, http) = try await authedSend("GET", "api/knowledge/timeline?mbid=\(Self.enc(mbid))&type=\(Self.enc(type))&limit=\(limit)", body: nil)
        return try decode(KnowledgeTimeline.self, data, http)
    }
    /// One-line facts for the song that is playing; the album and artist ids are optional and add their own lines.
    public func knowledgeSongFacts(mbid: String, albumMbid: String? = nil, artistMbid: String? = nil) async throws -> KnowledgeSongFacts {
        var q = "mbid=\(Self.enc(mbid))"
        if let albumMbid, !albumMbid.isEmpty { q += "&album_mbid=\(Self.enc(albumMbid))" }
        if let artistMbid, !artistMbid.isEmpty { q += "&artist_mbid=\(Self.enc(artistMbid))" }
        let (data, http) = try await authedSend("GET", "api/knowledge/song-facts?\(q)", body: nil)
        return try decode(KnowledgeSongFacts.self, data, http)
    }
    public func knowledgeEvent(mbid: String) async throws -> KnowledgeEvent { try await knowledge("event", mbid) }

    /// One page of the bounded walk. `type` is the start entity's type (artist, person, group, ...).
    public func knowledgeConnections(mbid: String, type: String, depth: Int = 1, limit: Int = 50, creditsOnly: Bool = false,
                                     collapseTracks: Bool = false, cursor: String? = nil) async throws -> KnowledgeConnections {
        var q = "mbid=\(Self.enc(mbid))&type=\(Self.enc(type))&depth=\(depth)&limit=\(limit)"
        if creditsOnly { q += "&credits_only=true" }
        if collapseTracks { q += "&collapse_tracks=true" }
        if let cursor { q += "&cursor=\(Self.enc(cursor))" }
        let (data, http) = try await authedSend("GET", "api/knowledge/connections?\(q)", body: nil)
        return try decode(KnowledgeConnections.self, data, http)
    }

    /// A discovery path from an artist. Computed on demand by the server and cached there.
    public func knowledgePaths(mbid: String, type: String = "artist", kind: PathKind) async throws -> KnowledgePaths {
        let q = "kind=\(kind.rawValue)&mbid=\(Self.enc(mbid))&type=\(Self.enc(type))"
        let (data, http) = try await authedSend("GET", "api/knowledge/paths?\(q)", body: nil)
        return try decode(KnowledgePaths.self, data, http)
    }

    private func knowledge<T: Decodable>(_ page: String, _ mbid: String) async throws -> T {
        let (data, http) = try await authedSend("GET", "api/knowledge/\(page)?mbid=\(Self.enc(mbid))", body: nil)
        return try decode(T.self, data, http)
    }

    // MARK: Plumbing

    private func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    /// One send with a single re-login on 401 (the session cookie lives in memory only).
    // Same-module access for extensions in other files (private members are not visible there).
    func authedSendPublic(_ method: String, _ path: String, body: Data?, contentType: String = "application/json") async throws -> (Data, HTTPURLResponse) {
        try await authedSend(method, path, body: body, contentType: contentType)
    }
    func failurePublic(_ http: HTTPURLResponse, _ data: Data) -> DiscairError? { failure(http, data) }
    func decodePublic<T: Decodable>(_ type: T.Type, _ data: Data, _ http: HTTPURLResponse) throws -> T { try decode(type, data, http) }

    func authedSend(_ method: String, _ path: String, body: Data?, contentType: String = "application/json") async throws -> (Data, HTTPURLResponse) {
        var (data, http) = try await send(method, path, body: body, contentType: contentType)
        if http.statusCode == 401 {
            try await login()
            (data, http) = try await send(method, path, body: body, contentType: contentType)
        }
        return (data, http)
    }

    func authedStream(_ method: String, _ path: String) async throws -> (AsyncThrowingStream<ServerSentEvent, Error>, HTTPURLResponse) {
        let req = makeRequest(method, path, body: nil, contentType: "application/json", accept: "text/event-stream")
        var (events, http): (AsyncThrowingStream<ServerSentEvent, Error>, HTTPURLResponse)
        do { (events, http) = try await transport.stream(req) }
        catch { throw ErrorMapping.map(error, tailscaleHint: tailscaleHint()) }
        if http.statusCode == 401 {
            try await login()
            do { (events, http) = try await transport.stream(req) }
            catch { throw ErrorMapping.map(error, tailscaleHint: tailscaleHint()) }
        }
        return (events, http)
    }

    private func makeRequest(_ method: String, _ path: String, body: Data?, contentType: String, accept: String) -> URLRequest {
        let parts = path.split(separator: "?", maxSplits: 1).map(String.init)
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        // The path is already percent-encoded (page keys carry %20); setting `path` would encode the % again.
        comps.percentEncodedPath = (comps.percentEncodedPath.hasSuffix("/") ? comps.percentEncodedPath : comps.percentEncodedPath + "/") + parts[0]
        if parts.count > 1 { comps.percentEncodedQuery = parts[1] }
        var request = URLRequest(url: comps.url!)
        request.httpMethod = method
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        // A taste refresh reads the whole listening history and can take about a minute; the 30 s default cut it off.
        if parts[0].hasSuffix("taste/refresh") || parts[0].hasSuffix("settings/listenbrainz/test") { request.timeoutInterval = 150 }
        // A popularity fill makes up to five ListenBrainz batch calls in a row, each with its own 30 s limit on the server, so the
        // 30 s default cut the app off while the server was still working and the fill read as failed.
        if parts[0].hasSuffix("popularity/fill") { request.timeoutInterval = 200 }
        return request
    }

    private func send(_ method: String, _ path: String, body: Data?, contentType: String = "application/json") async throws -> (Data, HTTPURLResponse) {
        let request = makeRequest(method, path, body: body, contentType: contentType, accept: "application/json")
        do { return try await transport.send(request) }
        catch { throw ErrorMapping.map(error, tailscaleHint: tailscaleHint()) }
    }

    /// FastAPI errors are `{"detail": "..."}`.
    private func failure(_ http: HTTPURLResponse, _ data: Data) -> DiscairError? {
        struct Detail: Decodable { let detail: String? }
        let message = (try? JSONDecoder().decode(Detail.self, from: data))?.detail
        return ErrorMapping.map(status: http.statusCode, message: message)
    }

    func decode<T: Decodable>(_ type: T.Type, _ data: Data, _ http: HTTPURLResponse) throws -> T {
        if let failure = failure(http, data) { throw failure }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw DiscairError.server(status: http.statusCode, message: "That address did not answer like the Librarian.") }
    }
}

/// Canonical route segments supplied by Librarian discovery endpoints.
public struct AlbumPageKeys: Equatable, Sendable {
    public let artist: String
    public let album: String

    public init(artist: String, album: String) {
        self.artist = artist
        self.album = album
    }
}
