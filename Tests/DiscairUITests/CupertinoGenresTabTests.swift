import AppKit
import DiscairCore
import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
@Suite(.serialized)
struct CupertinoGenresTabTests {
    @Test(arguments: [AppearanceMode.day, .night], [true, false])
    func rendersGenresTab(_ mode: AppearanceMode, hasTaste: Bool) async throws {
        let names = ["Jazz", "Hip-Hop", "Soul", "Electronic", "Afrobeat", "Abstract", "Acoustic", "African", "[Jazz]"]
        let counts = [48, 23, 28, 41, 12, 2, 3, 3, 1]
        let rows = names.enumerated().map { index, name -> [String: Any] in
            let covers = index == 7 ? [] : (0..<(index == 0 ? 9 : min(counts[index], 4))).map { "\(index)-\($0)" }
            return ["name": name, "tag": name.lowercased(), "album_count": counts[index],
                    "song_count": counts[index] * 13, "cover_ids": covers]
        }
        let genres = try JSONDecoder().decode([LibraryGenre].self, from: JSONSerialization.data(withJSONObject: rows))
        let entries = names.prefix(5).enumerated().map { index, name in
            TasteEntry(value: name, count: 1284 - index * 210, share: 0)
        }
        let profiles = hasTaste ? TasteProfiles(windows: [
            "recent": TasteWindow(listens: 4000, lowSample: true, dimensions: ["genre": entries]),
            "mid": TasteWindow(listens: 8000, lowSample: false, dimensions: ["genre": entries]),
        ]) : nil

        let transport = GenresArtworkTransport(images: try makeArtwork(genres))
        let client = try LibrarianClient(baseURL: #require(URL(string: "https://librarian.invalid")),
                                     credential: Credential(username: "fixture", password: "fixture"), transport: transport)
        let store = ArtworkStore()
        store.configure(librarian: client)
        for genre in genres {
            for id in genre.coverIDs {
                let image = await store.ownedCover(albumID: id, px: 300, size: .thumb)
                #expect(image != nil)
                if genre.tag == "jazz" {
                    let image = await store.ownedCover(albumID: id, px: 300, size: .display)
                    #expect(image != nil)
                }
            }
        }

        let priorRenderMode = RenderMode.offscreenScreenshot
        defer { RenderMode.offscreenScreenshot = priorRenderMode }
        let palette = mode == .day ? "day" : "night"
        let view = CupertinoGenresTab(genres: genres, profiles: profiles, query: "", open: { _ in }, shuffle: { _ in })
            .environment(\.artwork, store)
        try CupertinoPagesRenderTests().render("genres-\(hasTaste ? "taste" : "biggest")-\(palette)",
                                              width: 1050, height: 910, view, mode: mode) { _ in }
    }

    private func makeArtwork(_ genres: [LibraryGenre]) throws -> [String: Data] {
        var images: [String: Data] = [:]
        for (genreIndex, genre) in genres.enumerated() {
            for (index, id) in genre.coverIDs.enumerated() {
                let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
                                                           bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                let hue = Double((genreIndex * 21 + index * 7) % 100) / 100
                for y in 0..<32 {
                    for x in 0..<32 {
                        let brightness = (x + y + index * 6) % 32 < 16 ? 0.79 : 0.44
                        bitmap.setColor(NSColor(deviceHue: hue, saturation: 0.53, brightness: brightness, alpha: 1), atX: x, y: y)
                    }
                }
                images[id] = try #require(bitmap.representation(using: .png, properties: [:]))
            }
        }
        return images
    }
}

private struct GenresArtworkTransport: HTTPTransport {
    let images: [String: Data]

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(request.url)
        if url.path == "/api/artwork/choices" {
            return (Data("{}".utf8), try response(url, type: "application/json"))
        }
        #expect(url.path.hasPrefix("/api/owned/artwork/"))
        #expect(url.query == "size=thumb" || url.query == "size=display")
        return (try #require(images[url.lastPathComponent]), try response(url, type: "image/png"))
    }

    private func response(_ url: URL, type: String) throws -> HTTPURLResponse {
        try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": type]))
    }
}
