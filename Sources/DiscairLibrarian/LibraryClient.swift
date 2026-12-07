import DiscairCore
import Foundation

extension LibrarianClient {
    public func libraryArtists(query: String? = nil, sort: String? = nil, order: String? = nil,
                               cursor: String? = nil, limit: Int = 60) async throws -> LibraryPage<LibraryArtist> {
        try await libraryPage("artists", query: query, sort: sort, order: order, cursor: cursor, limit: limit)
    }

    public func libraryAlbums(query: String? = nil, sort: String? = nil, order: String? = nil,
                              cursor: String? = nil, limit: Int = 60, filter: String? = nil) async throws -> LibraryPage<LibraryAlbum> {
        try await libraryPage("albums", query: query, sort: sort, order: order, cursor: cursor, limit: limit, filter: filter)
    }

    public func librarySongs(query: String? = nil, sort: String? = nil, order: String? = nil,
                             cursor: String? = nil, limit: Int = 60) async throws -> LibraryPage<LibraryTrack> {
        try await libraryPage("songs", query: query, sort: sort, order: order, cursor: cursor, limit: limit)
    }

    public func libraryGenres() async throws -> [LibraryGenre] {
        try await libraryRequest(LibraryItems<LibraryGenre>.self, path: "api/library/genres").items
    }

    public func genre(tag: String) async throws -> GenrePage {
        try await libraryRequest(GenrePage.self, path: "api/genres/\(Self.librarySegment(tag))")
    }

    public func work(mbid: String, limit: Int = 200) async throws -> WorkPage {
        let path = Self.libraryPath("api/knowledge/work", [("mbid", mbid), ("limit", String(limit))])
        return try await libraryRequest(WorkPage.self, path: path)
    }

    public func librarySearch(_ query: String, types: [LibrarySearchType] = LibrarySearchType.allCases,
                              ownedOnly: Bool = false, limit: Int = 10) -> AsyncThrowingStream<LibrarySearchEvent, Error> {
        let path = Self.libraryPath("api/search", [
            ("q", query), ("types", types.map(\.rawValue).joined(separator: ",")),
            ("scope", ownedOnly ? "owned" : "all"), ("limit", String(limit)),
        ])
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (events, http) = try await authedStream("GET", path)
                    if let error = failurePublic(http, Data()) { throw error }
                    let decoder = JSONDecoder()
                    for try await event in events {
                        let data = Data(event.data.utf8)
                        switch event.event {
                        case "capabilities":
                            continuation.yield(.capabilities(try decoder.decode(LibrarySearchCapabilities.self, from: data)))
                        case "result":
                            continuation.yield(.result(try decoder.decode(LibrarySearchResult.self, from: data)))
                        case "source":
                            continuation.yield(.source(try decoder.decode(LibrarySearchSource.self, from: data)))
                        case "done":
                            continuation.yield(.done(try decoder.decode(LibrarySearchDone.self, from: data)))
                            continuation.finish()
                            return
                        case "error":
                            struct Failure: Decodable { let message: String }
                            let failure = try decoder.decode(Failure.self, from: data)
                            throw DiscairError.server(status: http.statusCode, message: failure.message)
                        default:
                            break
                        }
                    }
                    throw DiscairError.server(status: http.statusCode, message: "Librarian search ended before completion.")
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Canonical route key fallback when an `ArtistItem` was not loaded with an explicit `artistKey`.
    /// Returns an unencoded key so `librarySegment` percent-encodes it once.
    public static func artistRouteKey(_ name: String) -> String {
        let slug = key(name).removingPercentEncoding ?? key(name)
        return slug.isEmpty ? "_" : slug
    }

    /// Canonical album route keys fallback when an `AlbumItem` was not loaded with explicit `albumPageKeys`.
    public static func albumRouteKeys(artist: String, album: String) -> AlbumPageKeys {
        AlbumPageKeys(artist: artistRouteKey(artist), album: artistRouteKey(album))
    }

    /// Pass canonical route keys. The optional ID disambiguates owned entries with identical keys.
    public func libraryArtistDetail(key: String, id: String? = nil) async throws -> LibraryArtistDetail {
        try await libraryArtist(key: key, id: id, name: nil, mbid: nil, enrich: false)
    }

    public func libraryArtistEnrichment(key: String, id: String? = nil, name: String? = nil, mbid: String? = nil) async throws -> LibraryArtistDetail {
        try await libraryArtist(key: key, id: id, name: name, mbid: mbid, enrich: true)
    }

    public func libraryAlbumDetail(keys: AlbumPageKeys, id: String? = nil) async throws -> LibraryAlbumDetail {
        try await libraryAlbum(keys: keys, id: id, artist: nil, name: nil, year: nil, mbid: nil, enrich: false)
    }

    public func libraryAlbumEnrichment(keys: AlbumPageKeys, id: String? = nil, artist: String? = nil,
                                       name: String? = nil, year: Int? = nil, mbid: String? = nil) async throws -> LibraryAlbumDetail {
        try await libraryAlbum(keys: keys, id: id, artist: artist, name: name, year: year, mbid: mbid, enrich: true)
    }

    public func libraryPlaylists() async throws -> [LibraryPlaylist] {
        try await libraryRequest(LibraryItems<LibraryPlaylist>.self, path: "api/playlists").items
    }

    public func libraryPlaylist(id: String) async throws -> LibraryPlaylistDetail {
        try await libraryRequest(LibraryPlaylistDetail.self, path: "api/playlists/\(Self.librarySegment(id))")
    }

    public func createLibraryPlaylist(name: String, trackIDs: [String] = []) async throws -> LibraryPlaylistDetail {
        let body = try JSONEncoder().encode(LibraryPlaylistWrite(name: name, trackIDs: trackIDs))
        return try await libraryRequest(LibraryPlaylistDetail.self, path: "api/playlists", method: "POST", body: body)
    }

    /// Omit trackIDs to preserve tracks. Send an empty array to clear them.
    public func updateLibraryPlaylist(id: String, name: String? = nil, trackIDs: [String]? = nil) async throws -> LibraryPlaylistDetail {
        let body = try JSONEncoder().encode(LibraryPlaylistWrite(name: name, trackIDs: trackIDs))
        return try await libraryRequest(LibraryPlaylistDetail.self, path: "api/playlists/\(Self.librarySegment(id))", method: "PATCH", body: body)
    }

    public func deleteLibraryPlaylist(id: String) async throws {
        let (data, http) = try await authedSend("DELETE", "api/playlists/\(Self.librarySegment(id))", body: nil)
        if let error = failurePublic(http, data) { throw error }
    }

    private func libraryPage<Item: Decodable & Sendable>(
        _ collection: String, query: String?, sort: String?, order: String?, cursor: String?, limit: Int, filter: String? = nil
    ) async throws -> LibraryPage<Item> {
        let path = Self.libraryPath("api/library/\(collection)", [
            ("q", query), ("sort", sort), ("order", order), ("cursor", cursor), ("limit", String(limit)), ("filter", filter),
        ])
        return try await libraryRequest(LibraryPage<Item>.self, path: path)
    }

    private func libraryArtist(key: String, id: String?, name: String?, mbid: String?, enrich: Bool) async throws -> LibraryArtistDetail {
        let path = Self.libraryPath("api/artists/\(Self.librarySegment(key))", [
            ("id", id), ("name", name), ("mbid", mbid), ("enrich", String(enrich)),
        ])
        return try await libraryRequest(LibraryArtistDetail.self, path: path)
    }

    private func libraryAlbum(keys: AlbumPageKeys, id: String?, artist: String?, name: String?,
                              year: Int?, mbid: String?, enrich: Bool) async throws -> LibraryAlbumDetail {
        let path = Self.libraryPath("api/albums/\(Self.librarySegment(keys.artist))/\(Self.librarySegment(keys.album))", [
            ("id", id), ("artist", artist), ("name", name), ("year", year.map(String.init)), ("mbid", mbid),
            ("enrich", String(enrich)),
        ])
        return try await libraryRequest(LibraryAlbumDetail.self, path: path)
    }

    private func libraryRequest<T: Decodable>(_ type: T.Type, path: String, method: String = "GET", body: Data? = nil) async throws -> T {
        let (data, http) = try await authedSend(method, path, body: body)
        return try decode(type, data, http)
    }

    private static func libraryPath(_ path: String, _ query: [(String, String?)]) -> String {
        let pairs = query.compactMap { key, value in value.map { "\(key)=\(enc($0))" } }
        return path + "?" + pairs.joined(separator: "&")
    }

    private static func librarySegment(_ value: String) -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/%"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}

private struct LibraryItems<Item: Decodable>: Decodable {
    let items: [Item]
}

private struct LibraryPlaylistWrite: Encodable {
    let name: String?
    let trackIDs: [String]?

    enum CodingKeys: String, CodingKey {
        case name
        case trackIDs = "track_ids"
    }
}
