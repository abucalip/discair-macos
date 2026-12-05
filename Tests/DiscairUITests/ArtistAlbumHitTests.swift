import AppKit
import DiscairAudio
import DiscairLibrarian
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

    @Test func albumAbovePlayerRemainsClickableWithPipelineClearance() async throws {
        let state = AppState(screen: .artist, actions: Actions(), output: FakeOutput())
        let view = CupertinoWindow(state: state)
            .environment(\.pipelineDockClearance, 200)
            .frame(width: 1368, height: 902)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        // Lower part of the first fixture album, above the player and inside the 200-point clearance.
        let point = CGPoint(x: 340, y: 160)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        #expect(state.screen == .album)
    }

    @Test func stationNearPlayerBarRemainsClickableWithPipelineClearance() async throws {
        let state = AppState(screen: .stations, actions: Actions(), output: FakeOutput())
        state.stations.pane = .stations
        // Populate enough stations so rows sit right above the player bar inside the bottom safeAreaInset clearance.
        let source = FakeStationsSource()
        source.stations = (0..<24).map { i in
            RadioStation(id: "st-\(i)", name: "Station \(i)", proxied: true,
                         playableURL: "https://relay.example/st-\(i)", favourite: false, tags: ["Jazz"])
        }
        state.stations.configure(source: source)
        await state.stations.reload()
        let view = CupertinoWindow(state: state)
            .environment(\.pipelineDockClearance, 200)
            .frame(width: 1368, height: 902)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        #expect(state.stations.phase == .loaded)
        #expect(state.stations.stations.count == 24)
        // Click in the "All stations" list just above the player bar (player bar is 92pt tall; y=130 is inside the 200pt clearance).
        let point = CGPoint(x: 420, y: 130)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        #expect(state.player.live != nil, "notice=\(state.player.notice ?? "nil") hit=\(String(describing: host.hitTest(point)))")
    }

    @Test(arguments: [false, true])
    func heroDoesNotBlockAlbumOrGet(owned: Bool) async throws {
        let actions = Actions()
        let state = AppState(screen: .artist, actions: actions, output: FakeOutput())
        var album = try #require(Fixtures.albums.first { $0.owned == owned })
        let coverID = "tall-cover"
        album.coverArt = coverID
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(root: directory)
        cache.isEnabled = true
        cache.setScope("artist-album-hit-test")
        // A tall photo fills the portrait circle but its unclipped hit area reaches into the album rows.
        let image = NSImage(size: CGSize(width: 8, height: 64), flipped: false) { bounds in
            NSColor.systemBlue.setFill()
            NSBezierPath(rect: bounds).fill()
            return true
        }
        cache.store(data: try #require(image.tiffRepresentation), key: "cover2|\(coverID)@300", ext: "img")
        cache.store(data: try #require(image.tiffRepresentation),
                    key: "cover2|artist|\(state.selectedArtist.name.lowercased())", ext: "img")
        let artwork = ArtworkStore(media: cache)
        let photo = await artwork.image(artistName: state.selectedArtist.name, url: nil)
        try #require(photo != nil)
        let loadedCover = await artwork.image(coverArt: coverID, px: 300)
        try #require(loadedCover != nil)
        let artist = CupertinoArtist(state: state)
        let tile = artist.albumTile(album).frame(width: 140)
        let tileHeight = NSHostingView(rootView: tile).fittingSize.height
        var neighbor = try #require(Fixtures.albums.first { !$0.owned && $0.id != album.id })
        neighbor.coverArt = coverID
        // Include the overlaid hero used by the real page; isolated tiles cannot catch this regression.
        let grid = ScrollView {
            LazyVGrid(columns: [GridItem(.fixed(140))], spacing: 16) {
                artist.albumTile(neighbor)
                artist.albumTile(album)
            }
        }
        .frame(width: 140)
        .padding(.leading, 280)
        .padding(.top, CupertinoArtistLayout.bannerHeight)
        .frame(width: 1000, height: 2 * tileHeight + 16 + CupertinoArtistLayout.bannerHeight, alignment: .leading)
        .overlay(alignment: .topLeading) { CupertinoArtistBanner(state: state) }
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

        for distanceFromTop: CGFloat in [35, 105, tileHeight - (owned ? 20 : 60)] {
            try click(x: 350, y: tileHeight - distanceFromTop)
            #expect(state.screen == .album)
            #expect(state.selectedAlbum.id == album.id)
            state.screen = .artist
        }
        #expect(actions.requested.isEmpty)

        if !owned {
            try click(x: 288, y: 12)
            #expect(actions.requested == [album.id])
            #expect(state.screen == .artist)
        }
    }
}
