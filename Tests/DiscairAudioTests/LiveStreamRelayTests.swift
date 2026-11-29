import Foundation
import Network
import Testing
@testable import DiscairAudio

struct LiveStreamRelayTests {
    @Test func shouldRelaySelectsHTTPNonHLSStreamsOnly() {
        #expect(LiveStreamRelay.shouldRelay(URL(string: "http://radio.example.invalid:8000/fipgroove")!))
        #expect(LiveStreamRelay.shouldRelay(URL(string: "https://radio.example.invalid/stream.aac")!))
        #expect(!LiveStreamRelay.shouldRelay(URL(string: "https://radio.example.invalid/live.m3u8")!))
        #expect(!LiveStreamRelay.shouldRelay(URL(string: "https://radio.example.invalid/LIVE.M3U8?token=1")!))
        #expect(!LiveStreamRelay.shouldRelay(URL(fileURLWithPath: "/tmp/sample.mp3")))
    }

    @Test func servesProbeAndMainStreamFromSingleUpstreamConnection() async throws {
        let chunk = Data(repeating: 0xAB, count: 4096)
        let upstream = try await MockUpstreamServer.start(
            statusLine: "HTTP/1.0 200 OK",
            contentType: "audio/aac",
            chunks: [chunk, chunk, chunk]
        )
        defer { upstream.stop() }

        let relay = LiveStreamRelay()
        defer { relay.stop() }

        let result = try await relay.start(url: upstream.url)
        guard case .relayed(let localURL) = result else {
            Issue.record("Expected .relayed result, got \(result)")
            return
        }

        // Request 1: simulates AVPlayer's Range: bytes=0-1 probe that reads a prefix and closes.
        var probeReq = URLRequest(url: localURL)
        probeReq.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        let (probeBytes, probeResp) = try await URLSession.shared.bytes(for: probeReq)
        let probeHTTP = try #require(probeResp as? HTTPURLResponse)
        #expect(probeHTTP.statusCode == 200)
        #expect(probeHTTP.value(forHTTPHeaderField: "Content-Type") == "audio/aac")
        var probeCount = 0
        for try await _ in probeBytes {
            probeCount += 1
            if probeCount >= 16 { break }
        }
        #expect(probeCount == 16)

        // Request 2: simulates AVPlayer's main playback connection.
        let (mainData, mainResp) = try await URLSession.shared.data(from: localURL)
        let mainHTTP = try #require(mainResp as? HTTPURLResponse)
        #expect(mainHTTP.statusCode == 200)
        #expect(mainHTTP.value(forHTTPHeaderField: "Content-Type") == "audio/aac")
        #expect(mainData.count >= chunk.count)

        #expect(upstream.connectionCount == 1)
    }

    @Test func returnsDirectHLSForMPEGURLContentType() async throws {
        let upstream = try await MockUpstreamServer.start(
            statusLine: "HTTP/1.1 200 OK",
            contentType: "application/vnd.apple.mpegurl",
            chunks: [Data("#EXTM3U\n".utf8)]
        )
        defer { upstream.stop() }

        let relay = LiveStreamRelay()
        defer { relay.stop() }

        let result = try await relay.start(url: upstream.url)
        #expect(result == .directHLS(upstream.url))
    }

    @Test func failsFastOnUpstreamHTTPError() async throws {
        let upstream = try await MockUpstreamServer.start(
            statusLine: "HTTP/1.1 503 Service Unavailable",
            contentType: "text/plain",
            chunks: []
        )
        defer { upstream.stop() }

        let relay = LiveStreamRelay()
        defer { relay.stop() }

        await #expect(throws: LiveStreamRelayError.httpError) {
            _ = try await relay.start(url: upstream.url)
        }
    }

    @Test func rejectsUnknownLocalPathTokenWith404() async throws {
        let upstream = try await MockUpstreamServer.start(
            statusLine: "HTTP/1.0 200 OK",
            contentType: "audio/aac",
            chunks: [Data(repeating: 0xCD, count: 1024)]
        )
        defer { upstream.stop() }

        let relay = LiveStreamRelay()
        defer { relay.stop() }

        let result = try await relay.start(url: upstream.url)
        guard case .relayed(let localURL) = result else {
            Issue.record("Expected .relayed result")
            return
        }

        let wrongURL = localURL.deletingLastPathComponent().appendingPathComponent("wrong-token")
        let (_, resp) = try await URLSession.shared.data(from: wrongURL)
        let http = try #require(resp as? HTTPURLResponse)
        #expect(http.statusCode == 404)
    }

    @Test func acceptsShoutcastICY200Response() async throws {
        let chunk = Data(repeating: 0xEF, count: 2048)
        let upstream = try await MockUpstreamServer.start(
            statusLine: "ICY 200 OK",
            contentType: "audio/mpeg",
            chunks: [chunk]
        )
        defer { upstream.stop() }

        let relay = LiveStreamRelay()
        defer { relay.stop() }

        let result = try await relay.start(url: upstream.url)
        guard case .relayed(let localURL) = result else {
            Issue.record("Expected .relayed result, got \(result)")
            return
        }

        let (data, resp) = try await URLSession.shared.data(from: localURL)
        let http = try #require(resp as? HTTPURLResponse)
        #expect(http.statusCode == 200)
        #expect(http.value(forHTTPHeaderField: "Content-Type") == "audio/mpeg")
        #expect(data == chunk)
    }

    @Test func followsHTTPRedirectToTargetStream() async throws {
        let chunk = Data(repeating: 0x42, count: 2048)
        let target = try await MockUpstreamServer.start(
            statusLine: "HTTP/1.0 200 OK",
            contentType: "audio/aac",
            chunks: [chunk]
        )
        defer { target.stop() }

        let redirector = try await MockUpstreamServer.start(
            statusLine: "HTTP/1.1 302 Found",
            contentType: "text/plain",
            extraHeaders: ["Location": target.url.absoluteString],
            chunks: []
        )
        defer { redirector.stop() }

        let relay = LiveStreamRelay()
        defer { relay.stop() }

        let result = try await relay.start(url: redirector.url)
        guard case .relayed(let localURL) = result else {
            Issue.record("Expected .relayed result, got \(result)")
            return
        }

        let (data, resp) = try await URLSession.shared.data(from: localURL)
        let http = try #require(resp as? HTTPURLResponse)
        #expect(http.statusCode == 200)
        #expect(http.value(forHTTPHeaderField: "Content-Type") == "audio/aac")
        #expect(data == chunk)
        #expect(redirector.connectionCount == 1)
        #expect(target.connectionCount == 1)
    }
}

private final class MockUpstreamServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.discair.mock-upstream")
    private let lock = NSLock()
    private var _connectionCount = 0
    private var _port: UInt16 = 0

    var url: URL {
        let p = lock.withLock { _port }
        return URL(string: "http://127.0.0.1:\(p)/fipgroove")!
    }

    var connectionCount: Int {
        lock.withLock { _connectionCount }
    }

    private init(listener: NWListener) {
        self.listener = listener
    }

    private func setPort(_ port: UInt16) {
        lock.withLock { _port = port }
    }

    static func start(
        statusLine: String,
        contentType: String,
        extraHeaders: [String: String] = [:],
        chunks: [Data]
    ) async throws -> MockUpstreamServer {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params)
        let queue = DispatchQueue(label: "com.discair.mock-upstream-listener")
        let server = MockUpstreamServer(listener: listener)

        listener.newConnectionHandler = { [weak server] connection in
            guard let server else {
                connection.cancel()
                return
            }
            server.lock.withLock { server._connectionCount += 1 }
            connection.start(queue: server.queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                var header = "\(statusLine)\r\nContent-Type: \(contentType)\r\n"
                for (k, v) in extraHeaders {
                    header += "\(k): \(v)\r\n"
                }
                header += "Connection: close\r\n\r\n"
                var payload = Data(header.utf8)
                for chunk in chunks {
                    payload.append(chunk)
                }
                connection.send(content: payload, completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }

        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let once = NSLock()
            nonisolated(unsafe) var resumed = false
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let p = listener.port?.rawValue, p != 0 {
                        let shouldResume = once.withLock {
                            guard !resumed else { return false }
                            resumed = true
                            return true
                        }
                        if shouldResume { continuation.resume(returning: p) }
                    }
                case .failed(let err):
                    let shouldResume = once.withLock {
                        guard !resumed else { return false }
                        resumed = true
                        return true
                    }
                    if shouldResume { continuation.resume(throwing: err) }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }

        server.setPort(port)
        return server
    }

    func stop() {
        listener.cancel()
    }
}
