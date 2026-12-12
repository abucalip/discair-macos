import Foundation
import Testing
@testable import DiscairAudio

/// Same shuffle every run.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state >> 11 }
}

private func songs(_ n: Int) -> [QueueItem] { (0..<n).map { QueueItem(songID: "s\($0)", title: "T\($0)", artist: "A") } }
private func titles(_ q: PlayQueue) -> [String] { ([q.current].compactMap { $0 } + q.upNext).map(\.title) }

@Suite("Play queue") struct PlayQueueTests {
    @Test func directAccessFollowsPlayOrder() {
        var q = PlayQueue()
        #expect(q.firstUpNext == nil && q.upNextCount == 0)
        q.set(songs(10))
        var rng = Seeded(state: 12)
        q.setShuffle(true, using: &rng)
        for _ in 0..<10 {
            #expect(q.firstUpNext == q.upNext.first)
            #expect(q.upNextCount == q.upNext.count)
            _ = q.advance(natural: true)
        }
    }

    @Test func startsAtTheChosenSongAndWalksForwardThenStops() {
        var q = PlayQueue(); q.set(songs(4), startAt: 1)
        #expect(q.current?.title == "T1" && q.upNext.map(\.title) == ["T2", "T3"])
        #expect(q.advance(natural: true)?.title == "T2")
        #expect(q.advance(natural: true)?.title == "T3")
        #expect(q.advance(natural: true) == nil && q.current?.title == "T3")   // finished; stays on the last song
    }

    @Test func repeatAllWrapsAndRepeatOneReplaysOnlyWhenTheSongEnds() {
        var q = PlayQueue(); q.set(songs(2), startAt: 1); q.repeatMode = .all
        #expect(q.advance(natural: true)?.title == "T0")
        q.repeatMode = .one
        #expect(q.advance(natural: true)?.title == "T0")      // ended by itself: same song
        #expect(q.advance(natural: false)?.title == "T1")     // owner pressed next: moves on
    }

    @Test func backStepsAndWrapsOnlyWithRepeatAll() {
        var q = PlayQueue(); q.set(songs(3), startAt: 1)
        #expect(q.back()?.title == "T0" && q.back()?.title == "T0")
        q.repeatMode = .all
        #expect(q.back()?.title == "T2")
    }

    @Test func playNextGoesRightAfterTheCurrentSongAndAppendGoesLast() {
        var q = PlayQueue(); q.set(songs(3), startAt: 0)
        q.playNext(QueueItem(songID: "n", title: "Next", artist: "A"))
        q.append(QueueItem(songID: "e", title: "End", artist: "A"))
        #expect(titles(q) == ["T0", "Next", "T1", "T2", "End"])
        #expect(q.items.map(\.title) == ["T0", "Next", "T1", "T2", "End"])
    }

    @Test func playNextOnAnEmptyQueueSelectsIt() {
        var q = PlayQueue(); q.playNext(QueueItem(songID: "n", title: "Only", artist: "A"))
        #expect(q.current?.title == "Only")
    }

    @Test func reorderAndRemoveWorkInUpNext() {
        var q = PlayQueue(); q.set(songs(5), startAt: 0)
        q.moveUpNext(from: 0, to: 2)
        #expect(q.upNext.map(\.title) == ["T2", "T3", "T1", "T4"])
        q.removeUpNext(at: 1)
        #expect(q.upNext.map(\.title) == ["T2", "T1", "T4"] && q.current?.title == "T0")
        #expect(q.advance(natural: true)?.title == "T2")
    }

    @Test func shuffleKeepsTheCurrentSongFirstAndPlaysEverythingOnce() {
        var rng = Seeded(state: 7)
        var q = PlayQueue(); q.set(songs(8), startAt: 3, using: &rng)
        q.setShuffle(true, using: &rng)
        #expect(q.current?.title == "T3" && q.upNext.count == 7)
        #expect(Set(titles(q)).count == 8)
        q.setShuffle(false, using: &rng)
        #expect(q.current?.title == "T3" && q.upNext.map(\.title) == ["T4", "T5", "T6", "T7"])   // back to list order from here
    }

    @Test func selectJumpsToASongInTheList() {
        var q = PlayQueue(); q.set(songs(4), startAt: 0)
        q.select(index: 2)
        #expect(q.current?.title == "T2" && q.upNext.map(\.title) == ["T3"])
    }

    @Test func peekNextFollowsRepeatAndShuffleWithoutMoving() {
        var q = PlayQueue(); q.set(songs(3), startAt: 1)
        #expect(q.peekNext?.title == "T2" && q.current?.title == "T1")
        q.set(songs(3), startAt: 2)
        #expect(q.peekNext == nil)
        q.repeatMode = .all
        #expect(q.peekNext?.title == "T0")
        q.repeatMode = .one
        #expect(q.peekNext == nil)
    }

    @Test func jumpKeepsSkippedSongsBehindTheNewCurrentOne() {
        var q = PlayQueue(); q.set(songs(5), startAt: 0)
        q.jump(upNext: 2)
        #expect(q.current?.title == "T3" && q.upNext.map(\.title) == ["T4"])
    }

    @Test func clearUpNextKeepsTheCurrentSongAndTheOnesAlreadyPlayed() {
        var q = PlayQueue(); q.set(songs(4), startAt: 1)
        q.clearUpNext()
        #expect(q.current?.title == "T1" && q.upNext.isEmpty && q.items.count == 2 && q.played.map(\.title) == ["T0"])
    }

    @Test func playedSongsStayInTheQueueAndCanBePlayedAgain() {
        var q = PlayQueue(); q.set(songs(4), startAt: 0)
        q.advance(natural: true); q.advance(natural: true)
        #expect(q.played.map(\.title) == ["T0", "T1"] && q.current?.title == "T2" && q.items.count == 4)
        q.jump(played: 0)
        #expect(q.current?.title == "T0" && q.played.isEmpty && q.upNext.map(\.title) == ["T1", "T2", "T3"])
    }

    @Test func aSnapshotRestoresTheListTheCurrentSongAndTheModes() throws {
        var q = PlayQueue(); q.set(songs(5), startAt: 2); q.repeatMode = .all
        let back = try JSONDecoder().decode(PlayQueue.Snapshot.self, from: JSONEncoder().encode(q.snapshot))
        let r = PlayQueue(snapshot: back)
        #expect(r.current?.title == "T2" && r.upNext.map(\.title) == ["T3", "T4"] && r.repeatMode == .all && !r.shuffle)
        #expect(PlayQueue(snapshot: .init(items: [], index: nil, shuffle: false, repeatMode: .off)).isEmpty)
        var s = PlayQueue(); s.set(songs(6), startAt: 1); s.setShuffle(true)
        let rs = PlayQueue(snapshot: s.snapshot)
        #expect(rs.shuffle && rs.current?.title == "T1" && rs.upNext.count == 5)
    }
}


@Suite struct QueueItemDecodingTests {
    @Test func aSongSavedWithoutACoverShowsItsAlbumsCover() throws {
        // A queue saved before songs carried a cover id: no `coverArt` key at all.
        let json = #"{"id":"6F0C1B7E-0000-4000-8000-000000000001","songID":"s1","title":"T","artist":"A","album":"B","albumID":"alb9","duration":10}"#
        let item = try JSONDecoder().decode(QueueItem.self, from: Data(json.utf8))
        #expect(item.coverArt == "al-alb9")
        let own = #"{"id":"6F0C1B7E-0000-4000-8000-000000000002","songID":"s2","title":"T","artist":"A","coverArt":"mf-1","albumID":"alb9"}"#
        #expect(try JSONDecoder().decode(QueueItem.self, from: Data(own.utf8)).coverArt == "mf-1")
        let round = try JSONDecoder().decode(QueueItem.self, from: JSONEncoder().encode(item))
        #expect(round == item)
    }
}
