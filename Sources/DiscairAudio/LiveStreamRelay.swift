import Foundation
import Network

/// Errors from `LiveStreamRelay`. Never include stream URLs (contract principle 6).
public enum LiveStreamRelayError: Error, Equatable, Sendable {
    case httpError
    case listenerFailed
    case cancelled
}

/// Bridges a single upstream HTTP(S) radio connection to a local loopback URL for `AVPlayer`.
///
/// `AVPlayer` sends a `Range: bytes=0-1` probe request, closes it, and immediately opens a second
/// request for the stream. Icecast/proxy servers that rate-limit rapid consecutive connections from
/// the same IP stall or reject the second request. Keeping one upstream `URLSession` connection and
/// answering both local requests from it avoids the duplicate connection.
public final class LiveStreamRelay: @unchecked Sendable {
    public enum StartResult: Equatable, Sendable {
        /// Play this local loopback URL; the relay owns the single upstream connection.
        case relayed(URL)
        /// Upstream returned an HLS playlist; play `finalURL` directly in `AVPlayer`.
        case directHLS(URL)
    }

    private static let maxPrefixBytes = 64 * 1024
    private static let headerReadLimit = 8 * 1024
    private static let maxRedirects = 5
    private static let upstreamHeaderTimeoutSeconds: TimeInterval = 15

    private let queue = DispatchQueue(label: "com.discair.live-stream-relay")
    private let token = UUID().uuidString.lowercased()
    private let sessionConfig: URLSessionConfiguration

    private var listener: NWListener?
    private var port: UInt16 = 0
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var delegateProxy: UpstreamDelegate?
    private var upstreamConnection: NWConnection?
    private var upstreamTimeout: DispatchWorkItem?
    private var upstreamHeaderBuffer = Data()

    private var contentType = "application/octet-stream"
    private var streamInfo = LiveStreamInfo()
    private var prefixBuffer = Data()
    private var keepPrefix = true
    private var upstreamFinished = false
    private var stopped = false

    private var clients: [ObjectIdentifier: Client] = [:]
    private var startContinuation: CheckedContinuation<StartResult, Error>?

    private final class Client: @unchecked Sendable {
        let connection: NWConnection
        var requestBuffer = Data()
        var headersSent = false
        var isRangeProbe = false

        init(connection: NWConnection) {
            self.connection = connection
        }
    }

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        self.sessionConfig = configuration
    }

    public var detectedStreamInfo: LiveStreamInfo {
        queue.sync { streamInfo }
    }

    /// Returns `true` when `url` is an `http`/`https` progressive/live stream that should use the relay.
    public static func shouldRelay(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return false
        }
        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" { return false }
        return true
    }

    static func isHLSMimeType(_ mime: String) -> Bool {
        let lower = mime.lowercased()
        return lower.contains("mpegurl")
    }

    /// Opens the local loopback listener and a single upstream connection, returning once the
    /// upstream HTTP response headers are validated.
    public func start(url: URL) async throws -> StartResult {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    if self.stopped {
                        continuation.resume(throwing: LiveStreamRelayError.cancelled)
                        return
                    }
                    self.startContinuation = continuation
                    self.startListenerThenUpstream(url: url)
                }
            }
        } onCancel: {
            self.stop()
        }
    }

    public func stop() {
        queue.async {
            guard !self.stopped else { return }
            self.stopped = true
            self.finishStart(with: .failure(LiveStreamRelayError.cancelled))
            self.task?.cancel()
            self.task = nil
            self.session?.invalidateAndCancel()
            self.session = nil
            self.delegateProxy = nil
            self.upstreamTimeout?.cancel()
            self.upstreamTimeout = nil
            self.upstreamConnection?.cancel()
            self.upstreamConnection = nil
            self.upstreamHeaderBuffer.removeAll(keepingCapacity: false)
            self.listener?.cancel()
            self.listener = nil
            for client in self.clients.values {
                client.connection.cancel()
            }
            self.clients.removeAll()
            self.prefixBuffer.removeAll(keepingCapacity: false)
        }
    }

    // MARK: - Listener

    private func startListenerThenUpstream(url: URL) {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        guard let listener = try? NWListener(using: params) else {
            finishStart(with: .failure(LiveStreamRelayError.listenerFailed))
            return
        }
        self.listener = listener

        listener.stateUpdateHandler = { [weak self] state in
            guard let self, !self.stopped else { return }
            switch state {
            case .ready:
                guard let boundPort = listener.port?.rawValue, boundPort != 0 else {
                    self.finishStart(with: .failure(LiveStreamRelayError.listenerFailed))
                    return
                }
                self.port = boundPort
                self.startUpstream(url: url)
            case .failed:
                self.finishStart(with: .failure(LiveStreamRelayError.listenerFailed))
            default:
                break
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }

        listener.start(queue: queue)
    }

    private func accept(_ connection: NWConnection) {
        guard !stopped else {
            connection.cancel()
            return
        }
        let client = Client(connection: connection)
        let id = ObjectIdentifier(client)
        clients[id] = client

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .failed, .cancelled:
                self.clients.removeValue(forKey: id)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receiveRequest(for: client, id: id)
    }

    private func receiveRequest(for client: Client, id: ObjectIdentifier) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self, !self.stopped, self.clients[id] != nil else { return }
            if let data, !data.isEmpty {
                client.requestBuffer.append(data)
            }
            if let headerEnd = client.requestBuffer.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = client.requestBuffer.subdata(in: 0..<headerEnd.lowerBound)
                client.requestBuffer.removeAll(keepingCapacity: false)
                self.handleHTTPRequest(headerData, for: client, id: id)
                return
            }
            if isComplete || error != nil || client.requestBuffer.count > Self.headerReadLimit {
                self.closeClient(id)
                return
            }
            self.receiveRequest(for: client, id: id)
        }
    }

    private func handleHTTPRequest(_ headerData: Data, for client: Client, id: ObjectIdentifier) {
        let headerText = String(data: headerData, encoding: .utf8) ?? ""
        let lines = headerText.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let requestLine = lines.first else {
            closeClient(id)
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2,
              parts[0] == "GET" || parts[0] == "HEAD",
              parts[1] == "/\(token)" else {
            let notFound = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            client.connection.send(content: notFound, completion: .contentProcessed { [weak self] _ in
                self?.closeClient(id)
            })
            return
        }

        let isHead = parts[0] == "HEAD"
        let hasRange = lines.dropFirst().contains { $0.lowercased().hasPrefix("range:") }
        client.isRangeProbe = hasRange

        let responseHeaders =
            "HTTP/1.1 200 OK\r\n" +
            "Content-Type: \(contentType)\r\n" +
            "Cache-Control: no-cache, no-store\r\n" +
            "Connection: close\r\n\r\n"

        var initialPayload = Data(responseHeaders.utf8)
        if !isHead && !prefixBuffer.isEmpty {
            initialPayload.append(prefixBuffer)
        }
        client.headersSent = true

        // Once the main (non-Range) stream client has received the startup prefix, drop it to keep memory O(1).
        if !isHead && !hasRange {
            keepPrefix = false
            prefixBuffer.removeAll(keepingCapacity: false)
        }

        client.connection.send(content: initialPayload, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            if error != nil || isHead || self.upstreamFinished {
                self.closeClient(id)
            }
        })
    }

    private func closeClient(_ id: ObjectIdentifier) {
        guard let client = clients.removeValue(forKey: id) else { return }
        client.connection.cancel()
    }

    // MARK: - Upstream

    private func startUpstream(url: URL, redirectsRemaining: Int = maxRedirects) {
        if url.scheme?.lowercased() == "http" {
            startUpstreamHTTP(url: url, redirectsRemaining: redirectsRemaining)
            return
        }
        startUpstreamURLSession(url: url)
    }

    /// Connects to plain `http://` radio streams over a raw TCP `NWConnection`.
    ///
    /// `Discair.app` keeps App Transport Security enabled (no global `NSAllowsArbitraryLoads`),
    /// which causes `URLSession` to reject public `http://` radio hostnames with `-1022`.
    /// Using `NWConnection` here unblocks `http://` Icecast/Shoutcast streams without weakening ATS
    /// for the rest of the app, and also accepts Shoutcast `ICY 200 OK` responses.
    private func startUpstreamHTTP(url: URL, redirectsRemaining: Int) {
        guard let host = url.host, !host.isEmpty else {
            finishStart(with: .failure(LiveStreamRelayError.httpError))
            return
        }
        let portNumber = url.port ?? 80
        guard (1...65535).contains(portNumber), let nwPort = NWEndpoint.Port(rawValue: UInt16(portNumber)) else {
            finishStart(with: .failure(LiveStreamRelayError.httpError))
            return
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let rawPath = components?.percentEncodedPath ?? ""
        let path = rawPath.isEmpty ? "/" : rawPath
        let target: String
        if let query = components?.percentEncodedQuery, !query.isEmpty {
            target = "\(path)?\(query)"
        } else {
            target = path
        }
        let hostHeader = portNumber == 80 ? host : "\(host):\(portNumber)"
        let requestText =
            "GET \(target) HTTP/1.0\r\n" +
            "Host: \(hostHeader)\r\n" +
            "User-Agent: Discair\r\n" +
            "Accept: */*\r\n" +
            "Connection: close\r\n\r\n"

        upstreamTimeout?.cancel()
        upstreamConnection?.cancel()
        upstreamHeaderBuffer.removeAll(keepingCapacity: false)

        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        self.upstreamConnection = connection

        let timeout = DispatchWorkItem { [weak self] in
            guard let self, !self.stopped, self.upstreamConnection === connection else { return }
            self.upstreamConnection = nil
            connection.cancel()
            self.finishStart(with: .failure(LiveStreamRelayError.httpError))
        }
        self.upstreamTimeout = timeout
        queue.asyncAfter(deadline: .now() + Self.upstreamHeaderTimeoutSeconds, execute: timeout)

        connection.stateUpdateHandler = { [weak self] state in
            guard let self, !self.stopped, self.upstreamConnection === connection else { return }
            switch state {
            case .ready:
                connection.send(content: Data(requestText.utf8), completion: .contentProcessed { [weak self] error in
                    guard let self, !self.stopped, self.upstreamConnection === connection else { return }
                    if error != nil {
                        self.failUpstreamHTTP(connection)
                        return
                    }
                    self.receiveUpstreamHTTPHeaders(on: connection, url: url, redirectsRemaining: redirectsRemaining)
                })
            case .failed:
                self.failUpstreamHTTP(connection)
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func receiveUpstreamHTTPHeaders(on connection: NWConnection, url: URL, redirectsRemaining: Int) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self, !self.stopped, self.upstreamConnection === connection else { return }
            if let data, !data.isEmpty {
                self.upstreamHeaderBuffer.append(data)
            }
            if let headerEnd = self.upstreamHeaderBuffer.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = self.upstreamHeaderBuffer.subdata(in: 0..<headerEnd.lowerBound)
                let remainder = self.upstreamHeaderBuffer.subdata(in: headerEnd.upperBound..<self.upstreamHeaderBuffer.endIndex)
                self.upstreamHeaderBuffer.removeAll(keepingCapacity: false)
                self.handleUpstreamHTTPHeaders(
                    headerData,
                    remainder: remainder,
                    on: connection,
                    url: url,
                    redirectsRemaining: redirectsRemaining
                )
                return
            }
            if isComplete || error != nil || self.upstreamHeaderBuffer.count > Self.headerReadLimit {
                self.failUpstreamHTTP(connection)
                return
            }
            self.receiveUpstreamHTTPHeaders(on: connection, url: url, redirectsRemaining: redirectsRemaining)
        }
    }

    private func handleUpstreamHTTPHeaders(
        _ headerData: Data,
        remainder: Data,
        on connection: NWConnection,
        url: URL,
        redirectsRemaining: Int
    ) {
        let headerText = String(data: headerData, encoding: .utf8) ?? String(data: headerData, encoding: .isoLatin1) ?? ""
        let lines = headerText.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let statusLine = lines.first else {
            failUpstreamHTTP(connection)
            return
        }
        let statusParts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard statusParts.count >= 2, let statusCode = Int(statusParts[1]) else {
            failUpstreamHTTP(connection)
            return
        }

        if [301, 302, 303, 307, 308].contains(statusCode) {
            guard redirectsRemaining > 0,
                  let locationValue = Self.headerValue("location", in: lines.dropFirst()),
                  let nextURL = URL(string: locationValue, relativeTo: url)?.absoluteURL,
                  let scheme = nextURL.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                failUpstreamHTTP(connection)
                return
            }
            upstreamTimeout?.cancel()
            upstreamTimeout = nil
            upstreamConnection = nil
            connection.cancel()
            startUpstream(url: nextURL, redirectsRemaining: redirectsRemaining - 1)
            return
        }

        guard (200..<300).contains(statusCode) else {
            failUpstreamHTTP(connection)
            return
        }

        upstreamTimeout?.cancel()
        upstreamTimeout = nil

        let mime = Self.headerValue("content-type", in: lines.dropFirst()) ?? "application/octet-stream"
        if Self.isHLSMimeType(mime) {
            upstreamConnection = nil
            connection.cancel()
            finishStart(with: .success(.directHLS(url)))
            return
        }

        contentType = mime
        streamInfo = LiveStreamInfo.from(contentType: mime, icyBitrate: Self.headerValue("icy-br", in: lines.dropFirst()))
        if !remainder.isEmpty {
            appendAndForwardUpstreamData(remainder)
        }
        if let localURL = URL(string: "http://127.0.0.1:\(port)/\(token)") {
            finishStart(with: .success(.relayed(localURL)))
        } else {
            failUpstreamHTTP(connection)
            return
        }
        receiveUpstreamHTTPBody(on: connection)
    }

    private func receiveUpstreamHTTPBody(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self, !self.stopped, self.upstreamConnection === connection else { return }
            if let data, !data.isEmpty {
                self.appendAndForwardUpstreamData(data)
            }
            if isComplete || error != nil {
                self.upstreamConnection = nil
                connection.cancel()
                self.upstreamFinished = true
                for id in Array(self.clients.keys) {
                    self.closeClient(id)
                }
                return
            }
            self.receiveUpstreamHTTPBody(on: connection)
        }
    }

    private func failUpstreamHTTP(_ connection: NWConnection) {
        upstreamTimeout?.cancel()
        upstreamTimeout = nil
        if upstreamConnection === connection {
            upstreamConnection = nil
        }
        connection.cancel()
        upstreamFinished = true
        finishStart(with: .failure(LiveStreamRelayError.httpError))
        for id in Array(clients.keys) {
            closeClient(id)
        }
    }

    private static func headerValue(_ name: String, in lines: ArraySlice<Substring>) -> String? {
        let needle = name.lowercased()
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            if key == needle {
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { return value }
            }
        }
        return nil
    }

    private func startUpstreamURLSession(url: URL) {
        let config = sessionConfig.copy() as? URLSessionConfiguration ?? .ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15

        let proxy = UpstreamDelegate(relay: self)
        self.delegateProxy = proxy
        let session = URLSession(configuration: config, delegate: proxy, delegateQueue: nil)
        self.session = session

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let task = session.dataTask(with: request)
        self.task = task
        task.resume()
    }

    fileprivate func handleUpstreamResponse(_ response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        queue.async {
            guard !self.stopped else {
                completionHandler(.cancel)
                return
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                completionHandler(.cancel)
                self.finishStart(with: .failure(LiveStreamRelayError.httpError))
                return
            }
            let mime = http.value(forHTTPHeaderField: "Content-Type") ?? http.mimeType ?? "application/octet-stream"
            if Self.isHLSMimeType(mime) {
                let finalURL = http.url ?? response.url
                completionHandler(.cancel)
                if let finalURL {
                    self.finishStart(with: .success(.directHLS(finalURL)))
                } else {
                    self.finishStart(with: .failure(LiveStreamRelayError.httpError))
                }
                return
            }
            self.contentType = mime
            self.streamInfo = LiveStreamInfo.from(contentType: mime, icyBitrate: http.value(forHTTPHeaderField: "icy-br"))
            completionHandler(.allow)
            if let localURL = URL(string: "http://127.0.0.1:\(self.port)/\(self.token)") {
                self.finishStart(with: .success(.relayed(localURL)))
            } else {
                self.finishStart(with: .failure(LiveStreamRelayError.listenerFailed))
            }
        }
    }

    fileprivate func handleUpstreamData(_ data: Data) {
        queue.async {
            self.appendAndForwardUpstreamData(data)
        }
    }

    private func appendAndForwardUpstreamData(_ data: Data) {
        guard !stopped, !data.isEmpty else { return }
        if keepPrefix, prefixBuffer.count < Self.maxPrefixBytes {
            let remaining = Self.maxPrefixBytes - prefixBuffer.count
            prefixBuffer.append(data.prefix(remaining))
        }
        for (id, client) in clients where client.headersSent {
            client.connection.send(content: data, completion: .contentProcessed { [weak self] error in
                if error != nil {
                    self?.closeClient(id)
                }
            })
        }
    }

    fileprivate func handleUpstreamComplete(error: Error?) {
        queue.async {
            guard !self.stopped else { return }
            self.upstreamFinished = true
            if self.startContinuation != nil {
                self.finishStart(with: .failure(error ?? LiveStreamRelayError.httpError))
            }
            for id in Array(self.clients.keys) {
                self.closeClient(id)
            }
        }
    }

    private func finishStart(with result: Result<StartResult, Error>) {
        guard let continuation = startContinuation else { return }
        startContinuation = nil
        continuation.resume(with: result)
    }
}

private final class UpstreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    weak var relay: LiveStreamRelay?

    init(relay: LiveStreamRelay) {
        self.relay = relay
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let relay else {
            completionHandler(.cancel)
            return
        }
        relay.handleUpstreamResponse(response, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        relay?.handleUpstreamData(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        relay?.handleUpstreamComplete(error: error)
    }
}
