import AppKit
import DiscairAudio
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
struct ArtistAlbumHitTests {
    private final class Actions: DiscairActions {
        var requested: [Int] = []
        func get(album: AlbumItem) { requested.append(album.id) }
        func play(album: AlbumItem) {}
        func getSong(album: AlbumItem, title: String, trackNumber: Int?) {}
        func save(album: AlbumItem) {}
        func notForMe(album: AlbumItem) {}
        func resume() {}
    }

    @Test func missingCoverAndGetHaveIndependentClickTargets() async throws {
        let actions = Actions()
        let state = AppState(screen: .artist, actions: actions, output: FakeOutput())
        var album = try #require(Fixtures.albums.first { !$0.owned })
        let coverID = "tall-cover"
        album.coverArt = coverID
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(root: directory)
        cache.isEnabled = true
        cache.setScope("artist-album-hit-test")
        let image = NSImage(size: CGSize(width: 16, height: 64), flipped: false) { bounds in
            NSColor.systemBlue.setFill()
            NSBezierPath(rect: bounds).fill()
            return true
        }
        cache.store(data: try #require(image.tiffRepresentation), key: "cover2|\(coverID)@300", ext: "img")
        let artwork = ArtworkStore(media: cache)
        let loadedCover = await artwork.image(coverArt: coverID, px: 300)
        try #require(loadedCover != nil)
        let artist = CupertinoArtist(state: state)
        let tile = artist.albumTile(album).frame(width: 140)
        let tileHeight = NSHostingView(rootView: tile).fittingSize.height
        var neighbor = try #require(Fixtures.albums.first { !$0.owned && $0.id != album.id })
        neighbor.coverArt = coverID
        let grid = ScrollView {
            LazyVGrid(columns: [GridItem(.fixed(140))], spacing: 16) {
                artist.albumTile(neighbor)
                artist.albumTile(album)
            }
        }
        .frame(width: 140, height: 2 * tileHeight + 16)
        .environment(\.artwork, artwork)
        let host = NSHostingView(rootView: grid)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))

        func click(x: CGFloat, y: CGFloat) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: CGPoint(x: x, y: y), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                ))
                window.sendEvent(event)
            }
        }

        for distanceFromTop: CGFloat in [35, 105] {
            try click(x: 70, y: tileHeight - distanceFromTop)
            #expect(state.screen == .album)
            #expect(state.selectedAlbum.id == album.id)
            state.screen = .artist
        }
        #expect(actions.requested.isEmpty)

        try click(x: 8, y: 12)
        #expect(actions.requested == [album.id])
        #expect(state.screen == .artist)
    }
}
