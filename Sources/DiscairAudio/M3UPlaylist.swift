import Foundation

/// Parses and resolves `.m3u` radio playlist files into a playable stream URL.
/// Stream URLs are never logged or included in error descriptions (contract principle 6).
public enum M3UPlaylist {
    public enum ParseResult: Equatable, Sendable {
        /// The playlist contains HLS `#EXT-X-` tags; `AVPlayer` plays the `.m3u` URL directly.
        case hls
        /// The first playable `http`/`https` stream URL found in the playlist.
        case stream(URL)
        /// No valid `http`/`https` stream URL was found.
        case empty
    }

    public static func isM3UURL(_ url: URL) -> Bool {
        url.path.lowercased().hasSuffix(".m3u")
    }

    public static func parse(_ text: String, relativeTo baseURL: URL) -> ParseResult {
        let cleaned = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        var firstStream: URL?
        for rawLine in cleaned.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                if line.uppercased().hasPrefix("#EXT-X-") { return .hls }
                continue
            }
            if firstStream == nil,
               let candidate = URL(string: line, relativeTo: baseURL)?.absoluteURL,
               let scheme = candidate.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                firstStream = candidate
            }
        }
        if let firstStream { return .stream(firstStream) }
        return .empty
    }
}

public enum M3UResolveError: Error, Equatable, Sendable {
    case httpError
    case emptyPlaylist
    case tooManyRedirects
}

/// Fetches and resolves `.m3u` playlist URLs, following nested `.m3u` links up to a bounded depth.
public struct M3UResolver: Sendable {
    public enum FetchResult: Equatable, Sendable {
        case playlist(String, finalURL: URL)
        case directStream(URL)
    }

    public typealias Fetcher = @Sendable (URL) async throws -> FetchResult

    public static let maxPlaylistBytes = 64 * 1024
    public static let defaultMaxDepth = 3

    private let fetch: Fetcher

    public init(fetch: @escaping Fetcher = M3UResolver.liveFetch) {
        self.fetch = fetch
    }

    public func resolve(_ url: URL, maxDepth: Int = M3UResolver.defaultMaxDepth) async throws -> URL {
        var current = url
        var visited: Set<URL> = [url]

        for _ in 0..<max(1, maxDepth) {
            switch try await fetch(current) {
            case .directStream(let streamURL):
                return streamURL
            case .playlist(let body, let finalURL):
                switch M3UPlaylist.parse(body, relativeTo: finalURL) {
                case .hls:
                    return finalURL
                case .empty:
                    throw M3UResolveError.emptyPlaylist
                case .stream(let next):
                    if M3UPlaylist.isM3UURL(next) {
                        guard visited.insert(next).inserted else { throw M3UResolveError.tooManyRedirects }
                        current = next
                        continue
                    }
                    return next
                }
            }
        }
        throw M3UResolveError.tooManyRedirects
    }

    /// Default network fetcher: checks HTTP status and Content-Type before reading at most 64 KiB,
    /// so an audio stream served at an `.m3u` URL is never buffered indefinitely.
    public static func liveFetch(url: URL) async throws -> FetchResult {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw M3UResolveError.httpError
        }
        let finalURL = http.url ?? url
        let mime = http.mimeType?.lowercased() ?? ""
        if mime.hasPrefix("audio/") || mime.hasPrefix("video/") {
            return .directStream(finalURL)
        }
        var data = Data()
        data.reserveCapacity(1024)
        for try await byte in bytes {
            data.append(byte)
            if data.count >= maxPlaylistBytes { break }
        }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        return .playlist(text, finalURL: finalURL)
    }
}
