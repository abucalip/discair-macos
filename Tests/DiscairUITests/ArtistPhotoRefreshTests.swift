import AppKit
import DiscairAudio
import DiscairCore
import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

private final class ArtistPhotoStubTransport: HTTPTransport, @unchecked Sendable {
    var chosenURL: String?
    let firstPNG: Data
    let secondPNG: Data

    init() {
        self.firstPNG = Self.makePNG(color: .systemRed)
        self.secondPNG = Self.makePNG(color: .systemBlue)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        if url.path == "/api/artist-image/choice", request.httpMethod == "PUT" {
            if let body = request.httpBody,
               let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
               let picked = obj["artwork_url"] as? String {
                chosenURL = picked
            }
            let data = Data(#"{"ok":true}"#.utf8)
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        if url.path == "/api/artist-image" {
            let current = chosenURL ?? "https://cdn.example/first.png"
            let data = Data("{\"artwork_url\":\"\(current)\"}".utf8)
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        if url.absoluteString == "https://cdn.example/second.png" {
            return (secondPNG, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        return (firstPNG, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    private static func makePNG(color: NSColor) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 4, height: 4)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }
}

@MainActor
struct ArtistPhotoRefreshTests {
    @Test func pickingNewArtistPhotoClearsDiskCacheAndReloadsNewImage() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("artist-photo-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let transport = ArtistPhotoStubTransport()
        let media = MediaCache(root: dir)
        let librarian = try LibrarianClient(
            baseURL: URL(string: "https://lib.example.ts.net")!,
            credential: Credential(username: "o", password: "p"),
            transport: transport
        )
        let store = ArtworkStore(transport: transport, media: media)
        store.configure(librarian: librarian)

        let before = await store.image(artistName: "Santana", url: URL?.none)
        #expect(before != nil)
        let beforeTIFF = try #require(before?.tiffRepresentation)
        let versionBefore = store.artistPhotoVersion

        let saved = await store.setArtistImageChoice(
            name: "Santana",
            artworkURL: "https://cdn.example/second.png",
            source: "apple_music"
        )
        #expect(saved)
        #expect(store.artistPhotoVersion == versionBefore + 1)

        // Disk cache must have been evicted so the next lookup fetches the newly chosen photo.
        let diskKey = "cover2|artist|santana"
        #expect(media.data(for: diskKey, ext: "img") == nil)

        let after = await store.image(artistName: "Santana", url: URL?.none)
        #expect(after != nil)
        let afterTIFF = try #require(after?.tiffRepresentation)
        #expect(afterTIFF != beforeTIFF)
    }
}
