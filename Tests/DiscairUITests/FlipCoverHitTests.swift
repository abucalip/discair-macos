import AppKit
import DiscairAudio
import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor
struct FlipCoverHitTests {
    private func artworkIndexWithSpineAndEditions() throws -> ArtworkIndex {
        let body: [String: Any] = [
            "status": "ok",
            "rgid": "rg-1",
            "best_front": NSNull(),
            "slots": [
                "Spine": [
                    "image_id": 99,
                    "release": "r1",
                    "releases": ["r1"],
                    "edition": "1999 US CD",
                    "types": ["Spine"],
                    "comment": "",
                    "approved": true,
                    "format": "jpg",
                ]
            ],
            "booklet": NSNull(),
            "images": [
                [
                    "image_id": 1,
                    "release": "r1",
                    "releases": ["r1"],
                    "edition": "1999 US CD",
                    "types": ["Front"],
                    "comment": "",
                    "approved": true,
                    "format": "jpg",
                ],
                [
                    "image_id": 2,
                    "release": "r2",
                    "releases": ["r2"],
                    "edition": "2001 JP CD",
                    "types": ["Front"],
                    "comment": "",
                    "approved": true,
                    "format": "jpg",
                ],
                [
                    "image_id": 3,
                    "release": "r1",
                    "releases": ["r1"],
                    "edition": "1999 US CD",
                    "types": ["Back"],
                    "comment": "",
                    "approved": true,
                    "format": "jpg",
                ],
                [
                    "image_id": 99,
                    "release": "r1",
                    "releases": ["r1"],
                    "edition": "1999 US CD",
                    "types": ["Spine"],
                    "comment": "",
                    "approved": true,
                    "format": "jpg",
                ],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        guard case .ready(let index) = ArtworkIndexResult.decode(data) else {
            Issue.record("Expected ready ArtworkIndex")
            throw CancellationError()
        }
        return index
    }

    @Test func editionPickerButtonIsClickableWithSpineStripAndBackFace() async throws {
        let index = try artworkIndexWithSpineAndEditions()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }

        let cache = MediaCache(root: directory)
        cache.isEnabled = true
        cache.setScope("flip-cover-hit-test")

        // A wide spine scan whose rotated scaledToFill image overflows the 12 pt strip if hit-testing is not disabled.
        let spineImage = NSImage(size: CGSize(width: 200, height: 150), flipped: false) { bounds in
            NSColor.systemGreen.setFill()
            NSBezierPath(rect: bounds).fill()
            return true
        }
        cache.store(data: try #require(spineImage.tiffRepresentation), key: "cover2|album|99|display", ext: "img")

        let artwork = ArtworkStore(media: cache)
        let loadedSpine = await artwork.albumImage(try #require(index.slotImage("Spine")), size: .display)
        try #require(loadedSpine != nil)

        var openedCount = 0
        let view = FlipCover(
            rgid: nil,
            cornerRadius: 12,
            spineStrip: true,
            albumID: "alb-1",
            index: index,
            onOpenEditionPicker: { openedCount += 1 }
        ) {
            Color.blue.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(width: 170, height: 170)
        .environment(\.artwork, artwork)

        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: CGSize(width: 170, height: 170)),
            styleMask: [.titled, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }

        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))

        // Click the left and middle of the "2 covers" pill at bottom-leading (8 pt inset).
        let point = CGPoint(x: 24, y: 18)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            ))
            window.sendEvent(event)
        }
        try await Task.sleep(for: .milliseconds(100))

        #expect(openedCount == 1)
    }
}
