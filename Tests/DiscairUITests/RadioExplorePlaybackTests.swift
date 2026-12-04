import DiscairAudio
import DiscairCore
import DiscairLibrarian
import Foundation
import Testing
@testable import DiscairUI

@MainActor @Suite struct RadioExplorePlaybackTests {
    private let transport = DirectoryTransport()
    private let output = FakeLiveOutput()
    private let client: LibrarianClient
    private let player: PlayerModel

    init() throws {
        client = try LibrarianClient(baseURL: URL(string: "https://lib.example")!,
            credential: Credential(username: "owner", password: "test"), transport: transport)
        player = PlayerModel(output: FakeOutput(), defaults: UserDefaults(suiteName: "discair-preview-\(UUID())")!, liveOutput: output)
    }

    @Test func auditionUsesMintedURLWithoutOwnedStationTracking() async throws {
        let station = try #require(try await client.radioExploreHub().trending.first)
        let songs = ["one", "two"].map { QueueItem(songID: $0, title: $0, artist: "Artist") }
        player.play(songs)
        var plays: [String] = []
        player.onStationPlayed = { plays.append($0) }
        await player.togglePreview(station, librarian: client)?.value
        output.report(.playing)

        #expect(output.started.map(\.absoluteString) == ["https://lib.example/radio/preview/example"])
        #expect(player.preview?.status == "Auditioning")
        #expect(player.live == nil && player.liveNow == nil && plays.isEmpty)
        #expect(player.lastStationID == nil)
        #expect(player.current == songs[0])
        #expect(player.queue.upNext == [songs[1]])

        _ = player.togglePreview(station, librarian: client)
        #expect(player.preview == nil)
        #expect(output.stops == 1)
    }

    @Test func latePreviewResponseCannotReplaceOwnedPlayback() async throws {
        let station = try #require(try await client.radioExploreHub().trending.first)
        await transport.hold("preview")
        let pending = player.togglePreview(station, librarian: client)
        await transport.waitForRequest()
        player.playStation(RadioStation(id: "owned", name: "Owned", proxied: false,
                                       playableURL: "https://station.example/stream"))
        await transport.release()
        await pending?.value

        #expect(player.preview == nil && player.live?.stationID == "owned")
        #expect(output.started.map(\.absoluteString) == ["https://station.example/stream"])
    }

    @Test func failureIsShownAndLibraryPlaybackClearsPreview() async throws {
        let station = try #require(try await client.radioExploreHub().trending.first)
        await transport.failNext("preview")
        await player.togglePreview(station, librarian: client)?.value
        #expect(player.preview?.status == "Could not connect to this stream.")
        #expect(output.started.isEmpty)

        await player.togglePreview(station, librarian: client)?.value
        output.report(.failed)
        #expect(player.preview?.status == "Could not connect to this stream.")
        player.play([QueueItem(songID: "song", title: "Song", artist: "Artist", album: "Album", duration: 180)])
        #expect(player.preview == nil && player.current?.songID == "song")
    }
}
