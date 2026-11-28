import Foundation
import Testing
@testable import DiscairAudio

struct M3UPlaylistTests {
    private let base = URL(string: "https://radio.example.invalid/streams/fip.m3u")!

    @Test func detectsM3UURLsCaseInsensitivelyAndExcludesM3U8() {
        #expect(M3UPlaylist.isM3UURL(URL(string: "https://radio.example.invalid/live.m3u")!))
        #expect(M3UPlaylist.isM3UURL(URL(string: "https://radio.example.invalid/LIVE.M3U?token=abc")!))
        #expect(!M3UPlaylist.isM3UURL(URL(string: "https://radio.example.invalid/live.m3u8")!))
        #expect(!M3UPlaylist.isM3UURL(URL(string: "https://radio.example.invalid/live.mp3")!))
    }

    @Test func parsesExtendedM3UWithBOMAndCRLF() {
        let body = "\u{FEFF}#EXTM3U\r\n#EXTINF:-1,FIP\r\nhttps://icecast.example.invalid/fip-hifi.aac\r\nhttps://backup.example.invalid/fip.mp3\r\n"
        #expect(M3UPlaylist.parse(body, relativeTo: base) == .stream(URL(string: "https://icecast.example.invalid/fip-hifi.aac")!))
    }

    @Test func resolvesRelativeStreamURLsAgainstPlaylistBase() {
        let body = "#EXTM3U\nlive-128.mp3\n"
        #expect(M3UPlaylist.parse(body, relativeTo: base) == .stream(URL(string: "https://radio.example.invalid/streams/live-128.mp3")!))
    }

    @Test func detectsHLSPlaylistInM3UFile() {
        let body = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-STREAM-INF:BANDWIDTH=128000\nchunklist.m3u8\n"
        #expect(M3UPlaylist.parse(body, relativeTo: base) == .hls)
    }

    @Test func ignoresNonHTTPURLsAndReturnsEmptyWhenNoneValid() {
        let body = "#EXTM3U\nfile:///etc/passwd\nftp://example.invalid/stream.mp3\n"
        #expect(M3UPlaylist.parse(body, relativeTo: base) == .empty)
    }

    @Test func resolverFollowsNestedM3UUpToLimit() async throws {
        let first = URL(string: "https://radio.example.invalid/outer.m3u")!
        let second = URL(string: "https://radio.example.invalid/inner.m3u")!
        let target = URL(string: "https://stream.example.invalid/live.aac")!

        let resolver = M3UResolver { url in
            if url == first { return .playlist(second.absoluteString, finalURL: first) }
            if url == second { return .playlist(target.absoluteString, finalURL: second) }
            throw M3UResolveError.httpError
        }

        let resolved = try await resolver.resolve(first)
        #expect(resolved == target)
    }

    @Test func resolverReturnsDirectStreamWhenServerSendsAudioContentType() async throws {
        let url = URL(string: "https://radio.example.invalid/stream.m3u")!
        let redirected = URL(string: "https://cdn.example.invalid/live.mp3")!
        let resolver = M3UResolver { _ in .directStream(redirected) }
        #expect(try await resolver.resolve(url) == redirected)
    }

    @Test func resolverRejectsCyclicNestedM3U() async {
        let url = URL(string: "https://radio.example.invalid/loop.m3u")!
        let resolver = M3UResolver { u in .playlist(u.absoluteString, finalURL: u) }
        await #expect(throws: M3UResolveError.tooManyRedirects) {
            _ = try await resolver.resolve(url)
        }
    }

    @Test func resolverThrowsOnEmptyPlaylist() async {
        let url = URL(string: "https://radio.example.invalid/empty.m3u")!
        let resolver = M3UResolver { u in .playlist("#EXTM3U\n", finalURL: u) }
        await #expect(throws: M3UResolveError.emptyPlaylist) {
            _ = try await resolver.resolve(url)
        }
    }
}
