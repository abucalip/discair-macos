import AppKit
import DiscairCore
@testable import DiscairLibrarian
import Foundation
import SwiftUI
import Testing
@testable import DiscairUI

private func solidPNG(_ color: NSColor, width: Int = 64, height: Int = 64) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    color.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

private final class FakeLiveArtworkSource: StationLogoSource, @unchecked Sendable {
    let logoData: Data
    let covers: [String: Data]

    init(logoData: Data, covers: [String: Data] = [:]) {
        self.logoData = logoData
        self.covers = covers
    }

    func radioLogo(station: String, size: RadioLogoSize) async throws -> ArtworkImageData {
        ArtworkImageData(data: logoData, contentType: "image/png")
    }

    func radioCover(path: String) async throws -> ArtworkImageData {
        guard let data = covers[path] else {
            throw DiscairError.server(status: 404, message: nil)
        }
        return ArtworkImageData(data: data, contentType: "image/png")
    }
}

/// RM-4 (`navi-librarian/docs/plans/RADIO_METADATA_FEED.md`): live track cover art in `CupertinoPlayerBar`
/// and the On Air panel with `StationLogo` fallback.
@MainActor
@Suite("RM-4 live track cover art")
struct RadioLiveUITests {
    private func renderView<V: View>(_ view: V, size: NSSize) async throws -> NSBitmapImageRep {
        let saved = CUPalette.current
        CUPalette.current = .day
        defer { CUPalette.current = saved }

        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light).frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        host.layoutSubtreeIfNeeded()

        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    private func color(in rep: NSBitmapImageRep, point: CGPoint, viewSize: NSSize) -> NSColor? {
        let px = Int((point.x / viewSize.width) * CGFloat(rep.pixelsWide))
        let py = Int((point.y / viewSize.height) * CGFloat(rep.pixelsHigh))
        let clampedX = min(max(px, 0), rep.pixelsWide - 1)
        let clampedY = min(max(py, 0), rep.pixelsHigh - 1)
        return rep.colorAt(x: clampedX, y: clampedY)?.usingColorSpace(.sRGB)
    }

    @Test func liveArtworkRendersTrackCoverForPlayerBarAndOnAirSizes() async throws {
        let coverPath = "/api/radio/stations/fip/now-cover?v=abc123"
        let store = StationLogoStore(media: nil)
        store.configure(source: FakeLiveArtworkSource(
            logoData: solidPNG(.red),
            covers: [coverPath: solidPNG(.blue)]
        ))
        let station = RadioStation(id: "fip", name: "FIP", proxied: true, playableURL: "https://example.invalid/fip")

        // Pre-populate both logo and cover in memory.
        _ = await store.logo(station: station.id, size: .small)
        _ = await store.logo(station: station.id, size: .large)
        _ = await store.cover(path: coverPath)
        #expect(store.cachedCover(path: coverPath) != nil)

        for (size, radius): (CGFloat, CGFloat) in [(50, 0.16), (96, 0.22)] {
            let view = LiveStationArtwork(station: station, coverPath: coverPath, size: size, radiusFraction: radius)
                .environment(\.stationLogos, store)
            let rep = try await renderView(view, size: NSSize(width: size, height: size))
            let center = try #require(color(in: rep, point: CGPoint(x: size / 2, y: size / 2), viewSize: NSSize(width: size, height: size)))
            #expect(center.blueComponent > 0.8 && center.blueComponent - center.redComponent > 0.5,
                    "Expected blue track cover at size \(size), got \(center)")
        }
    }

    @Test func liveArtworkFallsBackToStationLogoWhenCoverIsNilOrMissing() async throws {
        let store = StationLogoStore(media: nil)
        store.configure(source: FakeLiveArtworkSource(logoData: solidPNG(.red)))
        let station = RadioStation(id: "fip", name: "FIP", proxied: true, playableURL: "https://example.invalid/fip")
        _ = await store.logo(station: station.id, size: .small)
        _ = await store.logo(station: station.id, size: .large)

        // Case 1: coverPath is nil -> falls back to red StationLogo.
        let nilView = LiveStationArtwork(station: station, coverPath: nil, size: 50, radiusFraction: 0.16)
            .environment(\.stationLogos, store)
        let nilRep = try await renderView(nilView, size: NSSize(width: 50, height: 50))
        let nilCenter = try #require(color(in: nilRep, point: CGPoint(x: 25, y: 25), viewSize: NSSize(width: 50, height: 50)))
        #expect(nilCenter.redComponent > 0.8 && nilCenter.redComponent - nilCenter.blueComponent > 0.5,
                "Expected red station logo fallback when coverPath is nil, got \(nilCenter)")

        // Case 2: coverPath returns 404 -> falls back to red StationLogo.
        let missingView = LiveStationArtwork(station: station, coverPath: "/api/radio/stations/fip/now-cover?v=missing", size: 96)
            .environment(\.stationLogos, store)
        let missingRep = try await renderView(missingView, size: NSSize(width: 96, height: 96))
        let missingCenter = try #require(color(in: missingRep, point: CGPoint(x: 48, y: 48), viewSize: NSSize(width: 96, height: 96)))
        #expect(missingCenter.redComponent > 0.8 && missingCenter.redComponent - missingCenter.blueComponent > 0.5,
                "Expected red station logo fallback when cover fetch fails, got \(missingCenter)")
    }
}
