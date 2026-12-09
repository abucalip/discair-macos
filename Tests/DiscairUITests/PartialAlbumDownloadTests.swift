import DiscairCore
import DiscairLibrarian
import DiscairNavidrome
import Foundation
import Testing
@testable import DiscairLibrarian
@testable import DiscairUI

@MainActor
private final class RecordingActions: DiscairActions {
    var albumGets: [AlbumItem] = []
    var songGets: [(album: AlbumItem, title: String, trackNumber: Int?)] = []
    func play(album: AlbumItem) {}
    func get(album: AlbumItem) { albumGets.append(album) }
    func getSong(album: AlbumItem, title: String, trackNumber: Int?) { songGets.append((album, title, trackNumber)) }
    func save(album: AlbumItem) {}
    func notForMe(album: AlbumItem) {}
    func resume() {}
}

private func makeNavidromeSong(id: String, title: String, track: Int?, duration: Int?, suffix: String? = "flac") throws -> NavidromeSong {
    var obj: [String: Any] = ["id": id, "title": title]
    if let track { obj["track"] = track }
    if let duration { obj["duration"] = duration }
    if let suffix { obj["suffix"] = suffix }
    let data = try JSONSerialization.data(withJSONObject: obj)
    return try JSONDecoder().decode(NavidromeSong.self, from: data)
}

@MainActor
struct PartialAlbumDownloadTests {
    @Test func albumPagePathIncludesNavidromeID() {
        let path = LibrarianClient.albumPagePath(artist: "Can", album: "Tago Mago", id: "al-42", year: 1971, mbid: "rg-1")
        #expect(path.contains("id=al-42"))
        #expect(path.contains("year=1971"))
        #expect(path.contains("mbid=rg-1"))
    }

    @Test func relatedTrackDecodesOwnedFlag() throws {
        let json = """
        [
          {"title":"Paperhouse","track_number":1,"duration_seconds":448,"owned":true},
          {"title":"Mushroom","track_number":2,"duration_seconds":243,"owned":false},
          {"title":"Oh Yeah","track_number":3,"duration_seconds":443}
        ]
        """
        let decoded = try JSONDecoder().decode([RelatedTrack].self, from: Data(json.utf8))
        #expect(decoded.map(\.owned) == [true, false, nil])
    }

    @Test func mergeTracksExposesMissingSongsWhilePreservingOwnedNavidromeMetadata() throws {
        let owned = [try makeNavidromeSong(id: "song-2", title: "Mushroom", track: 2, duration: 243, suffix: "flac")]
        let listed = [
            RelatedTrack(title: "Paperhouse", number: 1, durationSeconds: 448, owned: false),
            RelatedTrack(title: "Mushroom", number: 2, durationSeconds: 243, owned: true),
            RelatedTrack(title: "Oh Yeah", number: 3, durationSeconds: 443, owned: false),
        ]
        let merged = LibraryModel.mergeTracks(owned: owned, listed: listed)
        #expect(merged.count == 3)
        #expect(merged[0].title == "Paperhouse" && !merged[0].owned && merged[0].songID == nil && merged[0].trackNumber == 1)
        #expect(merged[1].title == "Mushroom" && merged[1].owned && merged[1].songID == "song-2" && merged[1].format == "FLAC" && merged[1].trackNumber == 2)
        #expect(merged[2].title == "Oh Yeah" && !merged[2].owned && merged[2].songID == nil && merged[2].trackNumber == 3)
    }

    @Test func mergeTracksMatchesByNumberAndDurationAndKeepsExtraOwnedSongs() throws {
        let owned = [
            try makeNavidromeSong(id: "song-1", title: "Paperhouse (2011 Remaster)", track: 1, duration: 449, suffix: "flac"),
            try makeNavidromeSong(id: "song-bonus", title: "Bonus Outtake", track: 9, duration: 120, suffix: "flac"),
        ]
        let listed = [
            RelatedTrack(title: "Paperhouse", number: 1, durationSeconds: 448, owned: true),
            RelatedTrack(title: "Mushroom", number: 2, durationSeconds: 243, owned: false),
        ]
        let merged = LibraryModel.mergeTracks(owned: owned, listed: listed)
        #expect(merged.count == 3)
        #expect(merged[0].owned && merged[0].songID == "song-1")
        #expect(!merged[1].owned && merged[1].title == "Mushroom")
        #expect(merged[2].owned && merged[2].songID == "song-bonus" && merged[2].title == "Bonus Outtake")
    }

    @Test func stateForSongReadsExistingTrackJobFromServer() throws {
        let album = AlbumItem(id: 1, title: "Tago Mago", artist: "Can", year: 1971, genre: "", format: "", owned: true, hue: 100, remoteID: "al-1")
        let json = """
        {"acquisitions":[
          {"artist":"Can","album":"Paperhouse (song on Tago Mago)","status":"downloading","details":{"kind":"track","album_name":"Tago Mago","track_title":"Paperhouse","live_progress":{"available":true,"percent":50.0}}},
          {"artist":"Can","album":"Oh Yeah (song on Tago Mago)","status":"no_matches","details":{"kind":"track","album_name":"Tago Mago","track_title":"Oh Yeah","message":"No source found."}}
        ]}
        """
        struct Payload: Decodable { let acquisitions: [Acquisition] }
        let jobs = try JSONDecoder().decode(Payload.self, from: Data(json.utf8)).acquisitions

        let model = AcquisitionModel(defaults: UserDefaults(suiteName: "discair-partial-\(UUID().uuidString)")!)
        model.showJobs(jobs)

        #expect(model.buttonLabel(for: album, song: "Paperhouse") == "Requested")
        #expect(!model.canGet(album, song: "Paperhouse"))
        #expect(model.detail(for: album, song: "Paperhouse") == "Downloading 50%")

        #expect(model.buttonLabel(for: album, song: "Oh Yeah") == "Retry")
        #expect(model.canGet(album, song: "Oh Yeah"))

        #expect(model.buttonLabel(for: album, song: "Halleluhwah") == "Get")
        #expect(model.canGet(album, song: "Halleluhwah"))
    }

    @Test func missingSongsButtonReflectsAggregateTrackStates() throws {
        let album = AlbumItem(id: 1, title: "Tago Mago", artist: "Can", year: 1971, genre: "", format: "", owned: true, hue: 100, remoteID: "al-1")
        let model = AcquisitionModel(defaults: UserDefaults(suiteName: "discair-partial-\(UUID().uuidString)")!)

        #expect(model.missingSongsButton(for: album, missingTracks: []) == nil)

        let one = [TrackItem(id: 0, title: "Paperhouse", duration: "7:28", format: "", owned: false, playing: false, trackNumber: 1)]
        let oneAction = try #require(model.missingSongsButton(for: album, missingTracks: one))
        #expect(oneAction.label == "Get missing track" && oneAction.enabled)

        let three = [
            TrackItem(id: 0, title: "Paperhouse", duration: "7:28", format: "", owned: false, playing: false, trackNumber: 1),
            TrackItem(id: 2, title: "Oh Yeah", duration: "7:23", format: "", owned: false, playing: false, trackNumber: 3),
            TrackItem(id: 3, title: "Halleluhwah", duration: "18:32", format: "", owned: false, playing: false, trackNumber: 4),
        ]
        let threeAction = try #require(model.missingSongsButton(for: album, missingTracks: three))
        #expect(threeAction.label == "Get 3 missing tracks" && threeAction.enabled)

        // One already downloading on the server, two still idle -> offers the remaining 2.
        let partialJSON = """
        {"acquisitions":[
          {"artist":"Can","album":"Paperhouse (song on Tago Mago)","status":"downloading","details":{"kind":"track","album_name":"Tago Mago","track_title":"Paperhouse"}}
        ]}
        """
        struct Payload: Decodable { let acquisitions: [Acquisition] }
        model.showJobs(try JSONDecoder().decode(Payload.self, from: Data(partialJSON.utf8)).acquisitions)
        let twoLeft = try #require(model.missingSongsButton(for: album, missingTracks: three))
        #expect(twoLeft.label == "Get 2 missing tracks" && twoLeft.enabled)

        // All three requested -> disabled "Requested".
        let allRequestedJSON = """
        {"acquisitions":[
          {"artist":"Can","album":"Paperhouse (song on Tago Mago)","status":"downloading","details":{"kind":"track","album_name":"Tago Mago","track_title":"Paperhouse"}},
          {"artist":"Can","album":"Oh Yeah (song on Tago Mago)","status":"queued","details":{"kind":"track","album_name":"Tago Mago","track_title":"Oh Yeah"}},
          {"artist":"Can","album":"Halleluhwah (song on Tago Mago)","status":"queued","details":{"kind":"track","album_name":"Tago Mago","track_title":"Halleluhwah"}}
        ]}
        """
        model.showJobs(try JSONDecoder().decode(Payload.self, from: Data(allRequestedJSON.utf8)).acquisitions)
        let allRequested = try #require(model.missingSongsButton(for: album, missingTracks: three))
        #expect(allRequested.label == "Requested" && !allRequested.enabled)

        // All three failed -> enabled "Retry 3 missing songs".
        let allFailedJSON = """
        {"acquisitions":[
          {"artist":"Can","album":"Paperhouse (song on Tago Mago)","status":"no_matches","details":{"kind":"track","album_name":"Tago Mago","track_title":"Paperhouse","message":"No source found."}},
          {"artist":"Can","album":"Oh Yeah (song on Tago Mago)","status":"no_matches","details":{"kind":"track","album_name":"Tago Mago","track_title":"Oh Yeah","message":"No source found."}},
          {"artist":"Can","album":"Halleluhwah (song on Tago Mago)","status":"no_matches","details":{"kind":"track","album_name":"Tago Mago","track_title":"Halleluhwah","message":"No source found."}}
        ]}
        """
        model.showJobs(try JSONDecoder().decode(Payload.self, from: Data(allFailedJSON.utf8)).acquisitions)
        let allFailed = try #require(model.missingSongsButton(for: album, missingTracks: three))
        #expect(allFailed.label == "Retry 3 missing tracks" && allFailed.enabled)
    }

    @Test func getMissingSongsRequestsOnlyUnownedGettableTracks() throws {
        let actions = RecordingActions()
        let state = AppState(screen: .album, actions: actions)
        let album = AlbumItem(id: 1, title: "Tago Mago", artist: "Can", year: 1971, genre: "", format: "", owned: true, hue: 100, remoteID: "al-1")
        let downloadingJSON = """
        {"acquisitions":[
          {"artist":"Can","album":"Oh Yeah (song on Tago Mago)","status":"downloading","details":{"kind":"track","album_name":"Tago Mago","track_title":"Oh Yeah"}}
        ]}
        """
        struct Payload: Decodable { let acquisitions: [Acquisition] }
        state.acquisition.showJobs(try JSONDecoder().decode(Payload.self, from: Data(downloadingJSON.utf8)).acquisitions)

        let tracks = [
            TrackItem(id: 0, title: "Paperhouse", duration: "7:28", format: "", owned: false, playing: false, trackNumber: 1),
            TrackItem(id: 1, title: "Mushroom", duration: "4:03", format: "FLAC", owned: true, playing: false, songID: "song-2", trackNumber: 2),
            TrackItem(id: 2, title: "Oh Yeah", duration: "7:23", format: "", owned: false, playing: false, trackNumber: 3),
            TrackItem(id: 3, title: "Halleluhwah", duration: "18:32", format: "", owned: false, playing: false, trackNumber: 4),
        ]

        state.getMissingSongs(of: album, tracks: tracks)

        #expect(actions.albumGets.isEmpty)
        #expect(actions.songGets.map(\.title) == ["Paperhouse", "Halleluhwah"])
        #expect(actions.songGets.map(\.trackNumber) == [1, 4])
    }
}
