import AppKit
@testable import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

/// Radio header, Heard sidebar and Stations playback hero.
@MainActor
struct D59RadioOnAirAddStationTests {
    @Test func emptyHeardSidebarShrinksToContent() {
        let state = AppState(themeID: .cupertino, screen: .stations, output: FakeOutput())
        state.stations.pane = .heard
        let view = OnAirPanel(state: state)
            .frame(width: CupertinoStations.panelWidth)
            .fixedSize(horizontal: false, vertical: true)
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        let height = host.fittingSize.height
        #expect(height > 40 && height < 90, "Empty On Air panel should hug its content (< 90 pt), got \(height) pt")
    }

    @Test(arguments: AppearanceMode.allCases)
    func addStationSitsInHeaderToolbarRow(_ mode: AppearanceMode) throws {
        RenderMode.offscreenScreenshot = true
        let saved = CUPalette.current
        CUPalette.current = mode == .night ? .night : .day
        defer { CUPalette.current = saved }

        let state = AppState(themeID: .cupertino, screen: .stations, output: FakeOutput())
        state.stations.showForPreview(stations: [
            RadioStation(id: "1", name: "FIP", proxied: true, playableURL: "https://example.invalid/1", tags: ["Eclectic"]),
            RadioStation(id: "2", name: "KEXP", proxied: true, playableURL: "https://example.invalid/2", tags: ["Indie"]),
        ])

        let size = NSSize(width: 1100, height: 640)
        let host = NSHostingView(
            rootView: CupertinoStations(state: state, selected: "1")
                .frame(width: size.width, height: size.height)
                .background(CU.content)
                .environment(\.colorScheme, mode == .night ? .dark : .light)
        )
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / size.width

        func rgb(_ x: Int, _ y: Int) -> (CGFloat, CGFloat, CGFloat) {
            let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) ?? .black
            return (c.redComponent, c.greenComponent, c.blueComponent)
        }
        func dist(_ a: (CGFloat, CGFloat, CGFloat), _ b: (CGFloat, CGFloat, CGFloat)) -> CGFloat {
            abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2)
        }

        let bg = rgb(2, 2)

        // Add station and the segmented control share a vertical centre in the header.
        let headerYRange = Int(4 * scale)..<Int(64 * scale)
        let segmentedXRange = Int(920 * scale)..<Int(1068 * scale)
        let addButtonXRange = Int(780 * scale)..<Int(905 * scale)
        let segYs = headerYRange.filter { y in segmentedXRange.contains { x in dist(rgb(x, y), bg) > 0.03 } }
        let addYs = headerYRange.filter { y in addButtonXRange.contains { x in dist(rgb(x, y), bg) > 0.03 } }
        let segTopPt = CGFloat(try #require(segYs.first, "Expected Stations | Heard in header")) / scale
        let segBottomPt = CGFloat(try #require(segYs.last)) / scale
        let addTopPt = CGFloat(try #require(addYs.first, "Expected Add station capsule in header row")) / scale
        let addBottomPt = CGFloat(try #require(addYs.last)) / scale
        let segMidPt = (segTopPt + segBottomPt) / 2
        let addMidPt = (addTopPt + addBottomPt) / 2

        #expect(addTopPt < 50, "Add station should be in the top header row, got top=\(addTopPt)")
        #expect(abs(addMidPt - segMidPt) <= 6,
                "Add station midY=\(addMidPt) should align with Stations|Heard midY=\(segMidPt) (\(mode))")
    }

    @Test func heroUsesDistinctDownloadGlyphsAndLabels() {
        let states: [DownloadState] = [.ready, .working, .done, .owned, .failed]
        let glyphs = states.compactMap { StationsNowPlayingHero.downloadGlyph(for: $0) }
        #expect(glyphs.map(\.icon) == ["arrow.down", "clock", "checkmark", "checkmark.circle", "arrow.clockwise"])
        #expect(Set(glyphs.map(\.label)).count == states.count)
        #expect(StationsNowPlayingHero.downloadGlyph(for: .none) == nil)
        #expect(StationsNowPlayingHero.downloadGlyph(for: .waiting) == nil)
    }

    @Test(arguments: AppearanceMode.allCases)
    func rendersStationsHero(_ mode: AppearanceMode) async throws {
        let state = AppState(themeID: .cupertino, screen: .stations, output: FakeOutput())
        let now = Date()
        let station = RadioStation(id: "1", name: "FIP Groove", proxied: true,
                                   playableURL: "https://example.invalid/1", favourite: true, tags: ["Groove"])
        state.stations.showForPreview(stations: [
            station,
            RadioStation(id: "2", name: "Radio Krimi", playableURL: "https://example.invalid/2", tags: ["Jazz"]),
            RadioStation(id: "3", name: "La Patate Douce", playableURL: "https://example.invalid/3", tags: ["Eclectic"]),
            RadioStation(id: "4", name: "KEXP Seattle", playableURL: "https://example.invalid/4", tags: ["Indie"]),
        ])
        state.player.live = LiveSession(stationID: station.id, name: station.name, logoPath: "",
                                        startedAt: now.addingTimeInterval(-32), phase: .playing)
        state.player.liveNow = RadioNow(state: .ok, artist: "Don Karate", title: "Ice age")
        state.player.liveSongSince = now.addingTimeInterval(-7)
        state.showHomeFeeds(radio: [
            RadioPlay(id: 1, stationName: station.name, artist: "Kool & The Gang", title: "We Got to Get It Together",
                      heardAt: now.timeIntervalSince1970 - 60),
            RadioPlay(id: 2, stationName: station.name, artist: "Ado", title: "New Genesis",
                      heardAt: now.timeIntervalSince1970 - 300, grabbed: true),
            RadioPlay(id: 3, stationName: station.name, artist: nil, title: "Can't Understand",
                      heardAt: now.timeIntervalSince1970 - 540, inLibrary: true),
        ])

        let image = NSImage(size: NSSize(width: 120, height: 120), flipped: false) { rect in
            NSGradient(starting: .systemPink, ending: .systemTeal)?.draw(in: rect, angle: -45)
            let disc = NSBezierPath(ovalIn: rect.insetBy(dx: 27, dy: 27))
            NSColor.white.withAlphaComponent(0.9).setStroke()
            disc.lineWidth = 3
            disc.stroke()
            NSBezierPath(ovalIn: rect.insetBy(dx: 52, dy: 52)).stroke()
            return true
        }
        let data = try #require(image.tiffRepresentation)
        state.stationLogos.configure(source: HeroLogo(data: data))
        _ = await state.stationLogos.logo(station: station.id, size: .large)
        let suffix = mode == .night ? "night" : "day"
        for width in [1100, 640] {
            try CupertinoPagesRenderTests().render("stations-hero-\(suffix)-\(width)", width: CGFloat(width), height: 640,
                                                   CupertinoStations(state: state).environment(\.stationLogos, state.stationLogos),
                                                   mode: mode) { _ in }
        }
    }

    @Test func addStationHiddenOnHeardTabAndVisibleWhenStationsEmpty() throws {
        RenderMode.offscreenScreenshot = true
        let saved = CUPalette.current
        CUPalette.current = .day
        defer { CUPalette.current = saved }

        let state = AppState(themeID: .cupertino, screen: .stations, output: FakeOutput())
        state.stations.showForPreview(stations: [])

        let size = NSSize(width: 1100, height: 640)
        func headerRightClusterLeadingX() throws -> CGFloat {
            let host = NSHostingView(
                rootView: CupertinoStations(state: state)
                    .frame(width: size.width, height: size.height)
                    .background(CU.content)
                    .environment(\.colorScheme, .light)
            )
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.orderBack(nil)
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))

            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let scale = CGFloat(rep.pixelsWide) / size.width
            func rgb(_ x: Int, _ y: Int) -> (CGFloat, CGFloat, CGFloat) {
                let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) ?? .black
                return (c.redComponent, c.greenComponent, c.blueComponent)
            }
            let bg = rgb(2, 2)
            let headerYRange = Int(8 * scale)..<Int(56 * scale)
            let rightClusterXRange = Int(500 * scale)..<Int(1068 * scale)
            let firstX = try #require(rightClusterXRange.first { x in
                headerYRange.contains { y in
                    let c = rgb(x, y)
                    return abs(c.0 - bg.0) + abs(c.1 - bg.1) + abs(c.2 - bg.2) > 0.03
                }
            })
            return CGFloat(firstX) / scale
        }

        let stationsLeadingX = try headerRightClusterLeadingX()
        state.stations.pane = .heard
        let heardLeadingX = try headerRightClusterLeadingX()

        #expect(heardLeadingX - stationsLeadingX > 60,
                "Add station capsule should appear left of the segmented control on Stations (x=\(stationsLeadingX)) and disappear on Heard (x=\(heardLeadingX))")
    }
}

private struct HeroLogo: StationLogoSource {
    let data: Data

    func radioLogo(station: String, size: RadioLogoSize) async throws -> ArtworkImageData {
        guard station == "1" else { throw URLError(.resourceUnavailable) }
        return ArtworkImageData(data: data, contentType: "image/tiff")
    }
}
