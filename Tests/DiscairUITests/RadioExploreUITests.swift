import AppKit
import DiscairCore
import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor struct RadioExploreUITests {
    @Test func rendersDirectoryAndResults() async throws {
        let state = AppState(themeID: .cupertino, screen: .stations, output: FakeOutput())
        let countries = [
            ("FR", "France"), ("US", "United States Of America"), ("DE", "Germany"), ("BR", "Brazil"),
            ("GB", "United Kingdom Of Great Britain And Northern Ireland"), ("IT", "Italy"), ("CA", "Canada"),
        ]
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example")!,
            credential: Credential(username: "owner", password: "test"),
            transport: DirectoryTransport(browseCountries: countries, customizeHub: Self.trendingFixture))
        state.radioExplore.configure(librarian: client)
        state.stations.pane = .explore
        await state.radioExplore.loadHub()?.value
        #expect(state.radioExplore.hub?.trending.count == 4)
        for night in [false, true] { try render(state, filtered: false, night: night, width: 540) }
        for filtered in [false, true] {
            if filtered { await state.radioExplore.setFilters(.init(tag: "ambient"))?.value }
            _ = try #require(state.radioExplore.selection)
            for night in [false, true] { try render(state, filtered: filtered, night: night) }
        }
        await state.radioExplore.setFilters(.init(query: "Ambient", countryCode: "FR", bitrateMin: 192,
                                                  relayReady: false, sort: .votes))?.value
        for night in [false, true] { try render(state, filtered: true, night: night, width: 540) }
    }

    nonisolated private static func trendingFixture(_ body: inout [String: Any]) {
        guard let template = (body["trending"] as? [[String: Any]])?.first else { return }
        let stations = [
            ("Christmas FM Non-stop!", "FI", "Finland", "Italian", "AAC", 128, 45_566),
            ("RTL", "FR", "France", "French", "AAC", 64, 31_200),
            ("Radio Armisa", "IT", "Italy", "Italian", "MP3", 128, 22_000),
            ("France Info", "FR", "France", "French", "AAC", 192, 19_800),
        ]
        body["trending"] = stations.enumerated().map { index, station in
            var sample = template
            sample["stationuuid"] = "962cc6df-0601-11e8-ae97-52543be04c8\(index)"
            sample["name"] = station.0
            sample["country_code"] = station.1
            sample["country"] = station.2
            sample["language"] = station.3
            sample["codec"] = station.4
            sample["bitrate"] = station.5
            sample["votes"] = station.6
            sample["homepage_url"] = "https://radio.example"
            sample["tags"] = ["advent", "carols", "christmas", "holiday", "music", "seasonal"]
            return sample
        }
    }

    private func render(_ state: AppState, filtered: Bool, night: Bool, width: CGFloat = 1210) throws {
        let previous = CUPalette.current
        CUPalette.current = night ? .night : .day
        defer { CUPalette.current = previous }
        let view = CupertinoStations(state: state).frame(width: width, height: 900)
            .background(CU.content).environment(\.colorScheme, night ? .dark : .light)
        let host = NSHostingView(rootView: view)
        let bounds = NSRect(x: 0, y: 0, width: width, height: 900)
        let window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DISCAIR_SCREENSHOT_DIR"] ?? NSTemporaryDirectory())
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let page = filtered ? "results" : "hub"
        let theme = night ? "night" : "day"
        let suffix = width < CupertinoStations.sideBySideWidth ? "-narrow" : ""
        try png.write(to: directory.appendingPathComponent("explore-\(page)-\(theme)\(suffix).png"))
    }
}
