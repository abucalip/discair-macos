import AppKit
import DiscairAudio
import DiscairCore
import DiscairLibrarian
import DiscairNavidrome
import ImageIO
import Observation
import SwiftUI

/// Evict the oldest metadata without retaining the image payloads.
struct ArtworkMetadataCache<Value> {
    let limit: Int
    private var values: [String: Value] = [:]
    private var order: [String] = []

    init(limit: Int) { self.limit = limit }

    subscript(key: String) -> Value? {
        get { values[key] }
        set {
            if newValue == nil {
                order.removeAll { $0 == key }
            } else if values[key] == nil {
                if order.count == limit { values.removeValue(forKey: order.removeFirst()) }
                order.append(key)
            }
            values[key] = newValue
        }
    }

    mutating func removeAll() {
        values.removeAll()
        order.removeAll()
    }
}

/// Fetches and caches cover art through the active Navidrome profile. One request per cover and size; redirects are
/// refused like every other call. Covers are kept in memory; with the optional media cache on they are also kept on disk,
/// so they still show offline.
@MainActor
@Observable
public final class ArtworkStore {
    private var builder: StreamURLBuilder?
    @ObservationIgnored private let cache = NSCache<NSString, NSImage>()
    /// Covers that could not be had, with the time of the failure. A failure is only remembered for `retryAfter`, so a cover that
    /// failed while the server was misconfigured is asked for again once it is fixed, without a relaunch.
    @ObservationIgnored private var failed: [String: Date] = [:]
    static let retryAfter: TimeInterval = 300
    @ObservationIgnored var now: () -> Date = { .now }
    private func isBlocked(_ key: String) -> Bool {
        guard let at = failed[key] else { return false }
        if now().timeIntervalSince(at) < Self.retryAfter { return true }
        failed[key] = nil; return false
    }
    @ObservationIgnored private var lastSweep = Date.distantPast
    var failureCount: Int { failed.count }

    func block(_ key: String) {
        let date = now()
        if date.timeIntervalSince(lastSweep) >= Self.retryAfter {
            failed = failed.filter { date.timeIntervalSince($0.value) < Self.retryAfter }
            lastSweep = date
        }
        if failed.count >= 1024, let victim = failed.keys.first { failed[victim] = nil }
        failed[key] = date
    }

    /// Settings "Reset saved data": forgets every cover held in memory and every failure; views ask again.
    public func resetAll() {
        cache.removeAllObjects(); albumCache.removeAllObjects()
        indexes.removeAll(); releaseGroups.removeAll(); failed.removeAll(); lastPDF = nil
        for load in indexLoads.values { load.task.cancel() }
        indexLoads.removeAll()
        generation += 1
    }
    /// Counts connections made. A cover asked for before the connection existed (a restored queue at launch) got nothing and is
    /// never asked again by itself, so views include this in their task id and ask again once it changes.
    public private(set) var generation = 0
    @ObservationIgnored private let transport: any HTTPTransport

    @ObservationIgnored private let media: MediaCache?

    /// Album images from the Librarian's artwork routes (docs/archive/completed/artwork.md, slice 2). Own memory cache, so a long booklet
    /// never pushes the covers out; a request for the same image already under way is joined, not repeated.
    @ObservationIgnored private let albumCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>(); c.countLimit = 120; c.totalCostLimit = 96 * 1024 * 1024; return c
    }()
    @ObservationIgnored private var imageLoads: [String: AlbumLoad] = [:]
    @ObservationIgnored private var indexLoads: [String: IndexLoad] = [:]
    @ObservationIgnored private var indexes = ArtworkMetadataCache<ArtworkIndex>(limit: 128)
    /// The owner's cover picks (docs/archive/completed/artwork.md, idea 7), library album id to artwork image id. Views read it, so a new pick redraws.
    public private(set) var choices: [String: Int] = [:]
    /// Release group of an album by artist and title, found once per album (Now Playing has no album page to read it from).
    @ObservationIgnored private var releaseGroups = ArtworkMetadataCache<String>(limit: 512)

    private final class AlbumLoad: @unchecked Sendable {
        let task: Task<NSImage?, Never>
        var waiters: Set<UUID> = []
        init(task: Task<NSImage?, Never>) { self.task = task }
    }

    private final class IndexLoad: @unchecked Sendable {
        let task: Task<ArtworkIndexResult, Never>
        var waiters: Set<UUID> = []
        init(task: Task<ArtworkIndexResult, Never>) { self.task = task }
    }

    static let artistPhotoMaxPixels = 512
    static let cacheMemoryLimit = 128 * 1024 * 1024

    public init(transport: any HTTPTransport = URLSessionTransport(keepCookies: false), media: MediaCache? = nil) {
        self.transport = transport
        self.media = media
        cache.countLimit = 400
        cache.totalCostLimit = Self.cacheMemoryLimit
    }

    /// The Librarian finds covers for albums the library does not hold (recommendations, New, missing albums).
    @ObservationIgnored private var librarian: LibrarianClient?
    public func configure(librarian: LibrarianClient?) {
        self.librarian = librarian
        albumCache.removeAllObjects()
        indexes.removeAll()
        for load in indexLoads.values { load.task.cancel() }
        indexLoads.removeAll()
        releaseGroups.removeAll()
        for k in failed.keys where k.hasPrefix("lookup|") || k.hasPrefix("owned|") || k.hasPrefix("portrait|") { failed[k] = nil }
        choices = [:]
        generation += 1
        if let librarian { let connection = generation; Task { [weak self] in await self?.loadChoices(librarian, connection: connection) } }
    }

    /// `connection` is the generation this was asked for; an answer that arrives after a newer connection is dropped.
    private func loadChoices(_ client: LibrarianClient, connection: Int) async {
        guard let found = try? await client.artworkChoices(), connection == generation else { return }
        choices = found
    }

    /// Stores the owner's pick for an owned album; the server then serves it on every screen. False when the server refused or
    /// could not be reached: nothing changes then.
    public func setChoice(albumID: String, rgid: String, imageID: Int) async -> Bool {
        guard let librarian else { return false }
        do { try await librarian.setArtworkChoice(albumID: albumID, rgid: rgid, imageID: imageID) } catch { return false }
        choices[albumID] = imageID
        return true
    }

    /// Removes the pick: the automatic cover is used again.
    public func clearChoice(albumID: String) async -> Bool {
        guard let librarian else { return false }
        do { try await librarian.clearArtworkChoice(albumID: albumID) } catch { return false }
        choices.removeValue(forKey: albumID)
        return true
    }

    /// An owned album's cover as the Librarian resolves it: the owner's pick, or the best front when the library has no cover or a
    /// small one. nil when the server has nothing better (404) or cannot be reached.
    public func ownedCover(albumID: String, px: Int, size: OwnedArtworkSize? = nil) async -> NSImage? {
        let key = ownedCoverKey(albumID, px: px, size: size)
        let maxPixels = Self.coverMaxPixels(for: px)
        return await browseImage(key: key) { librarian in
            let got = try await librarian.ownedCover(albumID: albumID, px: px, size: size)
            guard !got.isPDF else { return nil }
            return await Self.makeImage(from: got.data, maxPixelSize: maxPixels)
        }
    }

    func ownedArtistPortrait(id: String) async -> NSImage? {
        await browseImage(key: "portrait|\(id)|\(generation)") { librarian in
            let data = try await librarian.ownedArtistPortrait(id: id)
            return await Self.makeImage(from: data, maxPixelSize: 224)
        }
    }

    @concurrent
    static func thumbnail(_ data: Data, maxPixelSize: Int) async -> CGImage? {
        await decodeImage(data, maxPixelSize: maxPixelSize)
    }

    @concurrent
    static func decodeImage(_ data: Data, maxPixelSize: Int?) async -> CGImage? {
        guard !Task.isCancelled, !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        if let maxPixelSize, maxPixelSize > 0 {
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
        }
        return CGImageSourceCreateImageAtIndex(source, 0, [
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }

    static func coverMaxPixels(for px: Int) -> Int? {
        px > 0 ? max(px * 2, 600) : nil
    }

    static func albumImageMaxPixels(for size: ArtworkSize) -> Int? {
        switch size {
        case .thumb: 320
        case .display: 1200
        case .full: nil
        }
    }

    static func imageCost(_ image: NSImage) -> Int {
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return rep.pixelsWide * rep.pixelsHigh * 4
        }
        return max(Int(image.size.width * image.size.height) * 4, 1)
    }

    static func makeImage(from cg: CGImage) -> NSImage {
        let rep = NSBitmapImageRep(cgImage: cg)
        rep.size = NSSize(width: cg.width, height: cg.height)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    private static func makeImage(from data: Data, maxPixelSize: Int?) async -> (image: NSImage, cost: Int)? {
        if let cg = await decodeImage(data, maxPixelSize: maxPixelSize) {
            guard !Task.isCancelled else { return nil }
            let image = makeImage(from: cg)
            return (image, max(cg.bytesPerRow * cg.height, 1))
        }
        guard !Task.isCancelled, let fallback = NSImage(data: data) else { return nil }
        return (fallback, imageCost(fallback))
    }

    private func browseImage(key: String, fetch: @escaping (LibrarianClient) async throws -> (image: NSImage, cost: Int)?) async -> NSImage? {
        if let hit = cache.object(forKey: key as NSString) { return hit }
        guard !isBlocked(key), let librarian else { return nil }
        let connection = generation
        return await sharedImageLoad(key: "\(key)|\(connection)") { [weak self] in
            do {
                let decoded = try await fetch(librarian)
                guard let self, self.generation == connection, !Task.isCancelled else { return nil }
                guard let decoded else { self.block(key); return nil }
                self.cache.setObject(decoded.image, forKey: key as NSString, cost: decoded.cost)
                return decoded.image
            } catch DiscairError.server(let status, _) where status == 404 {
                if let self, self.generation == connection, !Task.isCancelled { self.block(key) }
                return nil
            } catch {
                return nil
            }
        }
    }

    private func sharedImageLoad(key: String, fetch: @escaping @MainActor () async -> NSImage?) async -> NSImage? {
        guard !Task.isCancelled else { return nil }
        let connection = generation
        let load: AlbumLoad
        if let running = imageLoads[key], !running.task.isCancelled {
            load = running
        } else {
            load = AlbumLoad(task: Task { await fetch() })
            imageLoads[key] = load
        }
        let result = await awaitImage(load)
        if load.waiters.isEmpty, imageLoads[key] === load { imageLoads[key] = nil }
        return connection == generation ? result : nil
    }

    private func ownedCoverKey(_ id: String, px: Int, size: OwnedArtworkSize?) -> String {
        "owned|\(id)|\(choices[id] ?? 0)|\(size?.rawValue ?? String(px))"
    }

    private static func lookupCacheKey(artist: String, album: String, rgid: String?) -> String {
        let cleanRGID = rgid?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return cleanRGID.isEmpty
            ? "lookup|\(artist.lowercased())|\(album.lowercased())"
            : "lookup|\(artist.lowercased())|\(album.lowercased())|\(cleanRGID)"
    }

    private func readDiskData(key: String, ext: String) async -> Data? {
        guard let media else { return nil }
        return await Task.detached(priority: .utility) { media.data(for: key, ext: ext) }.value
    }

    private func writeDiskData(_ data: Data, key: String, ext: String) async {
        guard let media else { return }
        await Task.detached(priority: .utility) { media.store(data: data, key: key, ext: ext) }.value
    }

    /// Owned browse artwork is a relative Librarian route. Never use an arbitrary host from a payload.
    static func ownedArtworkID(_ url: URL) -> String? {
        let prefix = "/api/owned/artwork/"
        guard url.scheme == nil, url.host == nil, url.query == nil, url.fragment == nil,
              url.path.hasPrefix(prefix) else { return nil }
        let id = String(url.path.dropFirst(prefix.count))
        guard !id.isEmpty, id != ".", id != "..", !id.contains("/") else { return nil }
        return id
    }

    /// Owned artist portrait is a relative Librarian route. Never use an arbitrary host from a payload.
    static func ownedArtistPortraitID(_ url: URL) -> String? {
        let prefix = "/api/library/artists/"
        let suffix = "/portrait"
        guard url.scheme == nil, url.host == nil, url.query == nil, url.fragment == nil,
              url.path.hasPrefix(prefix), url.path.hasSuffix(suffix) else { return nil }
        let start = url.path.index(url.path.startIndex, offsetBy: prefix.count)
        let end = url.path.index(url.path.endIndex, offsetBy: -suffix.count)
        guard start < end else { return nil }
        let id = String(url.path[start..<end])
        guard !id.isEmpty, id != ".", id != "..", !id.contains("/") else { return nil }
        return id
    }

    /// Synchronously returns an already-cached cover image from memory, avoiding blank flashes and async hops while scrolling.
    func cachedCover(for album: AlbumItem, px: Int, size: OwnedArtworkSize? = nil) -> NSImage? {
        if let url = album.ownedArtworkURL {
            guard let id = Self.ownedArtworkID(url) else { return nil }
            return cache.object(forKey: ownedCoverKey(id, px: px, size: size) as NSString)
        }
        if album.owned {
            let id = album.remoteID.flatMap { $0.isEmpty ? nil : $0 }
            if let id, let choice = choices[id],
               let hit = cache.object(forKey: "owned|\(id)|\(choice)|\(px)" as NSString) {
                return hit
            }
            if let coverArt = album.coverArt,
               let hit = cache.object(forKey: "\(coverArt)@\(px)" as NSString),
               !(px >= 300 && Self.isSmall(hit)) {
                return hit
            }
            if let id {
                if let hit = cache.object(forKey: "al-\(id)@\(px)" as NSString),
                   !(px >= 300 && Self.isSmall(hit)) {
                    return hit
                }
                if let hit = cache.object(forKey: "owned|\(id)|\(choices[id] ?? 0)|\(px)" as NSString) {
                    return hit
                }
            }
            return nil
        }
        if let coverArt = album.coverArt {
            return cache.object(forKey: "\(coverArt)@\(px)" as NSString)
        }
        if album.id >= 0 {
            let key = Self.lookupCacheKey(artist: album.artist, album: album.title, rgid: album.releaseGroupMBID)
            return cache.object(forKey: key as NSString)
        }
        return nil
    }

    /// Synchronously returns an already-cached artist photo from memory.
    func cachedArtistImage(artistName: String) -> NSImage? {
        cache.object(forKey: "artist|\(artistName.lowercased())" as NSString)
    }

    /// The cover of an album that is not in the library, looked up by artist, title, and optional release-group MBID.
    public func image(artist: String, album: String, px: Int, rgid: String? = nil) async -> NSImage? {
        let cleanRGID = rgid?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let key = Self.lookupCacheKey(artist: artist, album: album, rgid: rgid)
        if let hit = cache.object(forKey: key as NSString) { return hit }
        let connection = generation
        let maxPixels = Self.coverMaxPixels(for: px)
        return await sharedImageLoad(key: "\(key)|\(connection)") { [self] in
            let diskKey = "cover2|\(key)"
            let cached = await readDiskData(key: diskKey, ext: "img")
            guard generation == connection, !Task.isCancelled else { return nil }
            if let cached, let decoded = await Self.makeImage(from: cached, maxPixelSize: maxPixels) {
                guard generation == connection, !Task.isCancelled else { return nil }
                cache.setObject(decoded.image, forKey: key as NSString, cost: decoded.cost)
                return decoded.image
            }
            guard !isBlocked(key), let librarian else { return nil }
            let delays: [Duration] = [.milliseconds(1500), .seconds(3)]
            for attempt in 0...delays.count {
                guard let lookup = try? await librarian.artworkLookup(artist: artist, album: album, rgid: cleanRGID),
                      generation == connection, !Task.isCancelled else { return nil }
                if let url = lookup.url {
                    guard let (data, decoded) = await fetchRemoteImage(url, maxPixelSize: maxPixels),
                          generation == connection, !Task.isCancelled else { return nil }
                    cache.setObject(decoded.image, forKey: key as NSString, cost: decoded.cost)
                    await writeDiskData(data, key: diskKey, ext: "img")
                    return decoded.image
                }
                if !lookup.retryable { block(key); return nil }
                guard attempt < delays.count else { return nil }
                try? await Task.sleep(for: delays[attempt])
                guard generation == connection, !Task.isCancelled else { return nil }
            }
            return nil
        }
    }

    func coverColorThumbnail(_ url: URL) async -> NSImage? {
        guard url.scheme == "https", url.host == "coverartarchive.org" else { return nil }
        let key = "cover-color|\(url.absoluteString)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let (_, decoded) = await fetchRemoteImage(url, maxPixelSize: 300) else { return nil }
        cache.setObject(decoded.image, forKey: key, cost: decoded.cost)
        return decoded.image
    }

    private func fetchRemoteImage(_ initialURL: URL, maxPixelSize: Int?) async -> (Data, (image: NSImage, cost: Int))? {
        var current = initialURL
        for _ in 0..<5 {
            var request = URLRequest(url: current)
            request.setValue("image/*", forHTTPHeaderField: "Accept")
            guard let (data, http) = try? await transport.send(request) else { return nil }
            if http.statusCode == 200, let decoded = await Self.makeImage(from: data, maxPixelSize: maxPixelSize) {
                return (data, decoded)
            }
            if [301, 302, 303, 307, 308].contains(http.statusCode),
               let loc = http.value(forHTTPHeaderField: "Location"),
               let next = URL(string: loc, relativeTo: current)?.absoluteURL,
               next.scheme == "https",
               Self.isAllowedArchiveRedirectHost(next.host) {
                current = next
                continue
            }
            return nil
        }
        return nil
    }

    private static func isAllowedArchiveRedirectHost(_ host: String?) -> Bool {
        guard let h = host?.lowercased(), !h.isEmpty else { return false }
        return h == "coverartarchive.org" || h.hasSuffix(".coverartarchive.org")
            || h == "archive.org" || h.hasSuffix(".archive.org")
    }

    /// An artist photo, from the address the server gave or else looked up by name.
    public func image(artistName: String, url: URL?) async -> NSImage? {
        let key = "artist|\(artistName.lowercased())"
        if let hit = cache.object(forKey: key as NSString) { return hit }
        let connection = generation
        let version = artistPhotoVersion
        return await sharedImageLoad(key: "artist-load|\(key)|\(connection)|\(version)") { [self] in
            if let hit = cache.object(forKey: key as NSString) { return hit }
            let diskKey = "cover2|\(key)"
            if let data = await readDiskData(key: diskKey, ext: "img"),
               let decoded = await Self.makeImage(from: data, maxPixelSize: Self.artistPhotoMaxPixels) {
                guard generation == connection, artistPhotoVersion == version, !Task.isCancelled else { return nil }
                cache.setObject(decoded.image, forKey: key as NSString, cost: decoded.cost)
                return decoded.image
            }
            guard generation == connection, artistPhotoVersion == version, !Task.isCancelled else { return nil }
            guard !isBlocked(key) else { return nil }
            var source = url
            if source == nil, let librarian { source = try? await librarian.artistImageURL(name: artistName) }
            guard generation == connection, artistPhotoVersion == version, !Task.isCancelled else { return nil }
            guard let source else { block(key); return nil }
            let data: Data
            if let portraitID = Self.ownedArtistPortraitID(source) {
                guard let librarian, let bytes = try? await librarian.ownedArtistPortrait(id: portraitID) else {
                    if generation == connection, artistPhotoVersion == version, !Task.isCancelled { block(key) }
                    return nil
                }
                data = bytes
            } else {
                var request = URLRequest(url: source)
                request.setValue("image/*", forHTTPHeaderField: "Accept")
                guard let (bytes, http) = try? await transport.send(request), http.statusCode == 200 else {
                    if generation == connection, artistPhotoVersion == version, !Task.isCancelled { block(key) }
                    return nil
                }
                data = bytes
            }
            guard let decoded = await Self.makeImage(from: data, maxPixelSize: Self.artistPhotoMaxPixels) else {
                if generation == connection, artistPhotoVersion == version, !Task.isCancelled { block(key) }
                return nil
            }
            guard generation == connection, artistPhotoVersion == version, !Task.isCancelled else { return nil }
            cache.setObject(decoded.image, forKey: key as NSString, cost: decoded.cost)
            await writeDiskData(data, key: diskKey, ext: "img")
            return decoded.image
        }
    }

    /// Bumped when the owner changes an artist photo so views reload the image.
    public private(set) var artistPhotoVersion: Int = 0

    public func artistImageOptions(name: String) async -> LibrarianClient.ArtistPhotoOptions? {
        guard let librarian else { return nil }
        return try? await librarian.artistImageOptions(name: name)
    }

    public func setArtistImageChoice(name: String, artworkURL: String, source: String) async -> Bool {
        guard let librarian else { return false }
        do {
            try await librarian.setArtistImageChoice(name: name, artworkURL: artworkURL, source: source)
            invalidateArtistImage(name: name)
            return true
        } catch {
            return false
        }
    }

    public func clearArtistImageChoice(name: String) async -> Bool {
        guard let librarian else { return false }
        do {
            try await librarian.clearArtistImageChoice(name: name)
            invalidateArtistImage(name: name)
            return true
        } catch {
            return false
        }
    }

    private func invalidateArtistImage(name: String) {
        let key = "artist|\(name.lowercased())"
        let diskKey = "cover2|\(key)"
        cache.removeObject(forKey: key as NSString)
        media?.remove(key: diskKey, ext: "img")
        failed[key] = nil
        artistPhotoVersion += 1
    }

    // MARK: Album images (artwork index)

    /// An album's images by MusicBrainz release group. Asks again while the server builds the index (`not_loaded`); a failure or
    /// a build that does not finish is `unavailable`, never `empty`. A built index is kept for the session, and concurrent
    /// callers for the same release group share one in-flight request.
    public func artworkIndex(rgid: String, release: String?) async -> ArtworkIndexResult {
        if let hit = indexes[rgid] { return .ready(hit) }
        guard !Task.isCancelled, let librarian else { return .unavailable }
        let connection = generation
        let loadKey = "\(rgid)|\(release ?? "")|\(connection)"
        let load: IndexLoad
        if let running = indexLoads[loadKey], !running.task.isCancelled {
            load = running
        } else {
            let task = Task<ArtworkIndexResult, Never> { [weak self] in
                let result = await ArtworkIndexResult.load { try await librarian.artworkIndex(rgid: rgid, release: release) }
                if let self, self.generation == connection, !Task.isCancelled, case .ready(let index) = result {
                    self.indexes[rgid] = index
                }
                return result
            }
            load = IndexLoad(task: task)
            indexLoads[loadKey] = load
        }
        let result = await awaitIndex(load)
        if load.waiters.isEmpty, indexLoads[loadKey] === load { indexLoads[loadKey] = nil }
        return connection == generation ? result : .unavailable
    }

    private func awaitIndex(_ load: IndexLoad) async -> ArtworkIndexResult {
        let waiter = UUID()
        load.waiters.insert(waiter)
        defer { load.waiters.remove(waiter) }
        let value = await withTaskCancellationHandler {
            await load.task.value
        } onCancel: {
            Task { @MainActor in
                if load.waiters.remove(waiter) != nil, load.waiters.isEmpty { load.task.cancel() }
            }
        }
        return Task.isCancelled ? .unavailable : value
    }

    /// The artist collage (docs/archive/completed/artwork.md, idea 8): the session and band pictures of up to `collageAlbumLimit` of the artist's albums.
    /// Indexes are asked one at a time (the server paces its own provider calls). An album whose index is empty, unavailable or still
    /// building after the usual waits adds nothing. Empty when there are too few pictures, so the page keeps its usual hero.
    public func artistCollage(_ sources: [CollageSource], minimum: Int = collageMinimum) async -> [CollageEntry] {
        var found: [(title: String, rgid: String, index: ArtworkIndex)] = []
        for source in sources.prefix(Self.collageAlbumLimit) {
            guard !Task.isCancelled else { return [] }
            if case .ready(let index) = await artworkIndex(rgid: source.rgid, release: nil) { found.append((source.title, source.rgid, index)) }
        }
        return DiscairLibrarian.artistCollage(from: found, minimum: minimum)
    }
    static let collageAlbumLimit = 8

    /// The artwork index of the album playing now. The release group comes from the Librarian's album page (once per album; a failed
    /// ask is not remembered). nil when the album has no title, the group is unknown or the index is empty, unavailable or still
    /// building: Now Playing then shows nothing extra.
    public func nowPlayingIndex(artist: String, album: String) async -> ArtworkIndex? {
        guard !album.isEmpty, let librarian else { return nil }
        let key = "\(artist.lowercased())|\(album.lowercased())"
        var rgid = releaseGroups[key]
        if rgid == nil {
            guard let page = try? await librarian.albumPage(artist: artist, album: album), let found = page.releaseGroupMBID, !found.isEmpty,
                  !Task.isCancelled else { return nil }
            releaseGroups[key] = found
            rgid = found
        }
        guard let rgid, case .ready(let index) = await artworkIndex(rgid: rgid, release: nil), !Task.isCancelled else { return nil }
        return index
    }

    /// An owned album's cover as every screen shows it: the owner's pick (docs/archive/completed/artwork.md, idea 7), else the library cover (the song's
    /// own cover id, then the album's), with the server's best front when the library has none or only a small one.
    public func libraryCover(albumID: String?, coverArt: String?, px: Int) async -> NSImage? {
        var image: NSImage?
        let id = albumID.flatMap { $0.isEmpty ? nil : $0 }
        if let id, choices[id] != nil {
            image = await ownedCover(albumID: id, px: px)
            if image != nil { return image }
        }
        if let coverArt {
            image = await self.image(coverArt: coverArt, px: px)
            // A song's own cover id that Navidrome no longer serves: its album's cover stands in.
            if image == nil, let id, coverArt != "al-\(id)" { image = await self.image(coverArt: "al-\(id)", px: px) }
        }
        if let id, image == nil || (px >= 300 && Self.isSmall(image)) {
            if let better = await ownedCover(albumID: id, px: px) { image = better }
        }
        return image
    }

    /// A library cover whose longer side is under 300 px (the server uses the same limit).
    static func isSmall(_ image: NSImage?) -> Bool {
        guard let rep = image?.representations.first, rep.pixelsWide > 0 else { return false }
        return max(rep.pixelsWide, rep.pixelsHigh) < 300
    }

    /// One album image as a bitmap. A PDF original (`size == .full`) is not a bitmap and gives nil: the PDF viewer fetches it whole.
    /// A 404 is remembered for five minutes; a 503 or a network error is not, so the next ask tries again. Cancelling the caller
    /// cancels the download once nobody else is waiting for it.
    public func albumImage(_ image: ArtworkPicture, size: ArtworkSize) async -> NSImage? {
        if image.isPDF && size == .full { return nil }
        let key = "album|\(image.imageID)|\(size.rawValue)"
        if let hit = albumCache.object(forKey: key as NSString) { return hit }
        let maxPixels = Self.albumImageMaxPixels(for: size)
        let diskKey = "cover2|\(key)"
        if let data = await readDiskData(key: diskKey, ext: "img"),
           let decoded = await Self.makeImage(from: data, maxPixelSize: maxPixels) {
            albumCache.setObject(decoded.image, forKey: key as NSString, cost: decoded.cost); return decoded.image
        }
        guard !isBlocked(key), let librarian else { return nil }
        let load: AlbumLoad
        if let running = imageLoads[key], !running.task.isCancelled { load = running } else {
            let task = Task<NSImage?, Never> { [weak self] in
                do {
                    let got = try await librarian.artworkImage(id: image.imageID, size: size)
                    guard !got.isPDF, let decoded = await Self.makeImage(from: got.data, maxPixelSize: maxPixels) else {
                        self?.markFailed(key); return nil
                    }
                    await self?.keep(decoded.image, cost: decoded.cost, data: got.data, key: key, diskKey: diskKey)
                    return decoded.image
                } catch DiscairError.server(let status, _) where status == 404 {
                    self?.markFailed(key); return nil
                } catch {
                    return nil
                }
            }
            load = AlbumLoad(task: task)
            imageLoads[key] = load
        }
        let value = await awaitImage(load)
        if load.waiters.isEmpty, imageLoads[key] === load { imageLoads[key] = nil }
        return value
    }

    private func awaitImage(_ load: AlbumLoad) async -> NSImage? {
        let waiter = UUID()
        load.waiters.insert(waiter)
        defer { load.waiters.remove(waiter) }
        let value = await withTaskCancellationHandler {
            await load.task.value
        } onCancel: {
            Task { @MainActor in
                if load.waiters.remove(waiter) != nil, load.waiters.isEmpty { load.task.cancel() }
            }
        }
        return Task.isCancelled ? nil : value
    }

    /// A PDF booklet's bytes (`size=full`), whole: it can be tens of MB, so only the last one is kept in memory (the media cache, when
    /// on, keeps it on disk). nil on any failure; cancelling the caller cancels the download. Never a bitmap: the PDF viewer reads it.
    public func albumPDF(_ image: ArtworkPicture) async -> Data? {
        let diskKey = "cover2|album|\(image.imageID)|pdf"
        if let hit = lastPDF, hit.id == image.imageID { return hit.data }
        if let data = await readDiskData(key: diskKey, ext: "pdf") { lastPDF = (image.imageID, data); return data }
        guard let librarian, let got = try? await librarian.artworkImage(id: image.imageID, size: .full), got.isPDF, !Task.isCancelled else { return nil }
        lastPDF = (image.imageID, got.data)
        await writeDiskData(got.data, key: diskKey, ext: "pdf")
        return got.data
    }
    @ObservationIgnored private var lastPDF: (id: Int, data: Data)?

    private func markFailed(_ key: String) { block(key) }
    private func keep(_ image: NSImage, cost: Int, data: Data, key: String, diskKey: String) async {
        albumCache.setObject(image, forKey: key as NSString, cost: cost)
        await writeDiskData(data, key: diskKey, ext: "img")
    }

    public func configure(_ builder: StreamURLBuilder?) {
        self.builder = builder
        cache.removeAllObjects()
        albumCache.removeAllObjects()
        indexes.removeAll()
        for load in indexLoads.values { load.task.cancel() }
        indexLoads.removeAll()
        failed.removeAll()
        generation += 1
    }

    public func image(coverArt: String, px: Int) async -> NSImage? {
        let key = "\(coverArt)@\(px)"
        if let hit = cache.object(forKey: key as NSString) { return hit }
        let connection = generation
        let maxPixels = Self.coverMaxPixels(for: px)
        return await sharedImageLoad(key: "navidrome|\(key)|\(connection)") { [self] in
            let diskKey = "cover2|\(key)"
            let cachedData = await readDiskData(key: diskKey, ext: "img")
            guard generation == connection, !Task.isCancelled else { return nil }
            if let cachedData, let decoded = await Self.makeImage(from: cachedData, maxPixelSize: maxPixels) {
                guard generation == connection, !Task.isCancelled else { return nil }
                cache.setObject(decoded.image, forKey: key as NSString, cost: decoded.cost)
                return decoded.image
            }
            guard !isBlocked(key), let builder,
                  let url = try? builder.coverArtURL(coverArtID: coverArt, size: px) else { return nil }
            var request = URLRequest(url: url)
            request.setValue("image/*", forHTTPHeaderField: "Accept")
            let response = try? await transport.send(request)
            guard generation == connection, !Task.isCancelled else { return nil }
            guard let (data, http) = response, http.statusCode == 200,
                  let decoded = await Self.makeImage(from: data, maxPixelSize: maxPixels) else {
                if generation == connection, !Task.isCancelled { block(key) }
                return nil
            }
            guard generation == connection, !Task.isCancelled else { return nil }
            cache.setObject(decoded.image, forKey: key as NSString, cost: decoded.cost)
            await writeDiskData(data, key: diskKey, ext: "img")
            return decoded.image
        }
    }
}

private struct ArtworkKey: EnvironmentKey { static let defaultValue: ArtworkStore? = nil }
extension EnvironmentValues {
    var artwork: ArtworkStore? {
        get { self[ArtworkKey.self] }
        set { self[ArtworkKey.self] = newValue }
    }
}

/// The album's cover art, loaded on demand; nothing is drawn until it arrives (the caller shows its placeholder under it).
struct ArtworkImage: View {
    let album: AlbumItem
    var px = 300
    var ownedSize: OwnedArtworkSize?
    @Environment(\.artwork) private var store
    @State private var image: NSImage?

    private var ownedArtworkID: String? { album.ownedArtworkURL.flatMap(ArtworkStore.ownedArtworkID) }
    private var pick: Int? { (ownedArtworkID ?? album.remoteID).flatMap { store?.choices[$0] } }
    private var artworkKey: String { album.ownedArtworkURL?.absoluteString ?? album.coverArt ?? album.remoteID ?? "" }

    var body: some View {
        let shown = image ?? store?.cachedCover(for: album, px: px, size: ownedSize)
        // A real (clear) view carries the task: a bare `Group` that is empty until the image arrives never starts it when
        // the view stands alone, which left the blurred backdrops without their artwork.
        Color.clear
            .overlay { if let shown { Image(nsImage: shown).resizable().scaledToFill().allowsHitTesting(false) } }
            .clipped()
            .task(id: "\(artworkKey)@\(ownedSize?.rawValue ?? String(px))|\(album.owned ? "" : album.artist + "|" + album.title + "|" + (album.releaseGroupMBID ?? ""))|\(store?.generation ?? 0)|\(pick ?? 0)") {
            guard let store else { image = nil; return }
            if let hit = store.cachedCover(for: album, px: px, size: ownedSize) {
                image = hit
                return
            }
            image = nil
            if album.ownedArtworkURL != nil {
                if let ownedArtworkID { image = await store.ownedCover(albumID: ownedArtworkID, px: px, size: ownedSize) }
            } else if album.owned {
                // The owner's pick wins on every screen, and a missing or small cover falls back to the best front (never an artist photo).
                image = await store.libraryCover(albumID: album.remoteID, coverArt: album.coverArt, px: px)
            } else if let id = album.coverArt {
                image = await store.image(coverArt: id, px: px)
            } else if album.id >= 0 {
                image = await store.image(artist: album.artist, album: album.title, px: px, rgid: album.releaseGroupMBID)
            }
        }
    }
}

/// A round artist photo with the first letter under it until (or unless) the photo arrives.
struct ArtistPhoto: View {
    let name: String
    var url: URL?
    var size: CGFloat = 72
    @Environment(\.artwork) private var store
    @State private var image: NSImage?

    var body: some View {
        let shown = image ?? store?.cachedArtistImage(artistName: name)
        ZStack {
            Circle().fill(Color(hue: LibraryModel.hue(for: name) / 360, saturation: 0.35, brightness: 0.8))
            Text(String(name.first.map(String.init) ?? "?")).font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white.opacity(0.9))
            if let shown { Image(nsImage: shown).resizable().scaledToFill() }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .allowsHitTesting(false)
        .task(id: "\(name)|\(store?.generation ?? 0)|\(store?.artistPhotoVersion ?? 0)") {
            guard let store else { image = nil; return }
            if let hit = store.cachedArtistImage(artistName: name) {
                image = hit
                return
            }
            image = nil
            image = await store.image(artistName: name, url: url)
        }
        .accessibilityHidden(true)
    }
}
