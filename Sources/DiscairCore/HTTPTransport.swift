import Foundation

/// One Server-Sent Event frame (`event:` and `data:` lines).
public struct ServerSentEvent: Equatable, Sendable {
    public let event: String?
    public let data: String

    public init(event: String?, data: String) {
        self.event = event
        self.data = data
    }
}

/// Incremental parser for `text/event-stream` lines. Preserves empty lines as event delimiters.
public struct SSEParser: Sendable {
    private var eventName: String?
    private var dataLines: [String] = []

    public init() {}

    public mutating func feed(line rawLine: String) -> ServerSentEvent? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
        if line.isEmpty { return flush() }
        if line.hasPrefix(":") { return nil }
        if let rest = fieldValue(line, name: "event") {
            eventName = rest
        } else if let rest = fieldValue(line, name: "data") {
            dataLines.append(rest)
        }
        return nil
    }

    public mutating func finish() -> ServerSentEvent? { flush() }

    private mutating func flush() -> ServerSentEvent? {
        guard !dataLines.isEmpty else {
            eventName = nil
            return nil
        }
        let event = ServerSentEvent(event: eventName, data: dataLines.joined(separator: "\n"))
        eventName = nil
        dataLines.removeAll(keepingCapacity: true)
        return event
    }

    private func fieldValue(_ line: String, name: String) -> String? {
        guard line.hasPrefix(name) else { return nil }
        let after = line.dropFirst(name.count)
        guard after.first == ":" else { return nil }
        let value = after.dropFirst()
        return value.first == " " ? String(value.dropFirst()) : String(value)
    }
}

/// One request in, one answer out. Tests supply a fake; the app uses `URLSessionTransport`.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
    func stream(_ request: URLRequest) async throws -> (AsyncThrowingStream<ServerSentEvent, Error>, HTTPURLResponse)
}

public extension HTTPTransport {
    func stream(_ request: URLRequest) async throws -> (AsyncThrowingStream<ServerSentEvent, Error>, HTTPURLResponse) {
        let (data, http) = try await send(request)
        let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let text = String(decoding: data, as: UTF8.self)
        let stream = AsyncThrowingStream<ServerSentEvent, Error> { continuation in
            if contentType.contains("text/event-stream") {
                var parser = SSEParser()
                for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                    if let ev = parser.feed(line: String(line)) { continuation.yield(ev) }
                }
                if let ev = parser.finish() { continuation.yield(ev) }
            } else if !text.isEmpty {
                continuation.yield(ServerSentEvent(event: nil, data: text))
            }
            continuation.finish()
        }
        return (stream, http)
    }
}

/// `URLSession` with no redirects, no cache and no credential storage of its own.
/// Cookies are kept in memory only when asked for (the Librarian session cookie).
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(keepCookies: Bool, requestTimeout: TimeInterval = 30) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = requestTimeout
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        // An ephemeral configuration already has its own in-memory jar; a bare `HTTPCookieStorage()` never stores anything.
        if !keepCookies { cfg.httpCookieStorage = nil }
        cfg.httpShouldSetCookies = keepCookies
        session = URLSession(configuration: cfg, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DiscairError.serverUnreachable }
        return (data, http)
    }

    public func stream(_ request: URLRequest) async throws -> (AsyncThrowingStream<ServerSentEvent, Error>, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw DiscairError.serverUnreachable }
        let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let events = AsyncThrowingStream<ServerSentEvent, Error> { continuation in
            let task = Task {
                do {
                    if contentType.contains("text/event-stream") {
                        var parser = SSEParser()
                        var buffer: [UInt8] = []
                        for try await byte in bytes {
                            if byte == 0x0A {
                                let line = String(decoding: buffer, as: UTF8.self)
                                buffer.removeAll(keepingCapacity: true)
                                if let ev = parser.feed(line: line) { continuation.yield(ev) }
                            } else {
                                buffer.append(byte)
                            }
                        }
                        if !buffer.isEmpty {
                            let line = String(decoding: buffer, as: UTF8.self)
                            if let ev = parser.feed(line: line) { continuation.yield(ev) }
                        }
                        if let ev = parser.finish() { continuation.yield(ev) }
                    } else {
                        var body: [UInt8] = []
                        for try await byte in bytes { body.append(byte) }
                        if !body.isEmpty {
                            continuation.yield(ServerSentEvent(event: nil, data: String(decoding: body, as: UTF8.self)))
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return (events, http)
    }
}
