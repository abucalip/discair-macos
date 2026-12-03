import AppKit
import DiscairCore
import DiscairLibrarian
import SwiftUI
import Testing
@testable import DiscairUI

@MainActor struct RadioExploreUITests {
    @Test func rendersDirectoryAndResults() async throws {
        let state = AppState(themeID: .cupertino, screen: .stations)
        let client = try LibrarianClient(baseURL: URL(string: "https://lib.example")!,
            credential: Credential(username: "owner", password: "test"), transport: DirectoryTransport())
        state.radioExplore.configure(librarian: client)
        state.stations.pane = .explore
        await state.radioExplore.loadHub()?.value
        for filtered in [false, true] {
            if filtered { await state.radioExplore.setFilters(.init(tag: "ambient"))?.value }
            _ = try #require(state.radioExplore.selection)
            for night in [false, true] { try render(state, filtered: filtered, night: night) }
        }
    }

    private func render(_ state: AppState, filtered: Bool, night: Bool) throws {
        let previous = CUPalette.current
        CUPalette.current = night ? .night : .day
        defer { CUPalette.current = previous }
        let view = CupertinoStations(state: state).frame(width: 1040, height: 900)
            .background(CU.content).environment(\.colorScheme, night ? .dark : .light)
        let host = NSHostingView(rootView: view)
        let bounds = NSRect(x: 0, y: 0, width: 1040, height: 900)
        let window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        let directory = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DISCAIR_SCREENSHOT_DIR"] ?? NSTemporaryDirectory())
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png.write(to: directory.appendingPathComponent("explore-\(filtered ? "results" : "hub")-\(night ? "night" : "day").png"))
    }
}
