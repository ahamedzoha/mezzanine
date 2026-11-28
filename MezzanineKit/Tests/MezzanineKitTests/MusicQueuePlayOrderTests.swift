import Testing
import Foundation
@testable import MezzanineKit

private func song(_ key: String, album: String = "801", index: Int) -> QueuedTrack {
    QueuedTrack(ratingKey: key, title: "Invented Song \(key)", artist: "The Example Band", album: "Invented Album",
                albumKey: album, duration: 200, index: index, discIndex: 1)
}

private func queue(_ tracks: [QueuedTrack], kind: QueueContext.Kind = .album, at index: Int = 0,
                   shuffled: Bool = false) -> MusicQueue {
    var queue = MusicQueue()
    queue.start(context: QueueContext(kind: kind, title: "Invented"), tracks: tracks, at: index, shuffled: shuffled)
    return queue
}

@Suite struct MusicQueuePlayOrderTests {
    let album = [song("1", index: 1), song("2", index: 2), song("3", index: 3)]

    @Test func peekAfterNextFollowsThePlayOrder() {
        var q = queue(album)
        #expect(q.peekAfterNext?.ratingKey == "3")
        q.advance()
        #expect(q.peekAfterNext == nil)
        q.repeatMode = .all
        #expect(q.peekAfterNext?.ratingKey == "1")
        q.advance()
        #expect(q.peekAfterNext?.ratingKey == "2")
        q.repeatMode = .one
        #expect(q.peekAfterNext?.ratingKey == "3")
    }

    @Test func anAlbumInAPlaylistPlaysInAlbumOrder() {
        let q = queue([song("9", album: "900", index: 4)] + album, kind: .playlist, at: 1)
        #expect(q.currentPlaysInAlbumOrder)
        #expect(q.nextPlaysInAlbumOrder)
    }

    @Test func aStrangerBetweenAlbumTracksIsNotInOrder() {
        let q = queue([album[0], song("9", album: "900", index: 4), album[1]], kind: .playlist)
        #expect(!q.currentPlaysInAlbumOrder)
        #expect(!q.nextPlaysInAlbumOrder)
    }

    @Test func shuffleAndRepeatOneAreNeverAlbumOrder() {
        var q = queue(album)
        q.repeatMode = .one
        #expect(!q.currentPlaysInAlbumOrder)
        #expect(!q.nextPlaysInAlbumOrder)
        q.repeatMode = .off
        q.setShuffled(true)
        #expect(!q.currentPlaysInAlbumOrder)
    }

    @Test func theLastTrackIsStillInOrderBecauseOfTheOneBefore() {
        var q = queue(album)
        q.advance()
        q.advance()
        #expect(q.current?.ratingKey == "3")
        #expect(q.currentPlaysInAlbumOrder)
    }

    @Test func anAlbumQueuedWithPlayNextStaysGapless() {
        var q = queue([song("9", album: "900", index: 1)], kind: .songs)
        q.playNext(album)
        q.advance()
        #expect(!q.isPlayingContextInOrder)
        #expect(CrossfadePlanner.tracksAreInAlbumOrder(q.current!, q.peekNext!, queue: q))
        let plan = CrossfadePlanner().plan(outgoing: q.current!, incoming: q.peekNext!, setting: .seconds(6), queue: q)
        #expect(plan == .gapless)
    }

    @Test func nextIsUnpredictableOnlyAtAShuffledWrap() {
        var q = queue(album)
        q.repeatMode = .all
        #expect(q.isNextPredictable)
        q.setShuffled(true)
        #expect(q.isNextPredictable)
        q.advance()
        q.advance()
        #expect(!q.isNextPredictable)
        q.repeatMode = .off
        #expect(q.isNextPredictable)
    }

    @Test func followMovesExactlyOnce() {
        var q = queue(album)
        #expect(q.follow(q.current!) == .current)
        #expect(q.current?.ratingKey == "1")
        let next = q.peekNext!
        #expect(q.follow(next) == .advanced)
        #expect(q.follow(next) == .current)
        #expect(q.current?.ratingKey == "2")
        #expect(q.history.count == 1)
    }

    @Test func followKeepsTheSongThroughARepeatAllWrap() {
        var q = queue(album, at: 2)
        q.repeatMode = .all
        // Starting at the last track, nothing is left: the follower is the context's first.
        let follower = q.peekNext!
        #expect(q.follow(follower) == .advanced)
        #expect(q.current?.ratingKey == "1")
        #expect(q.current?.id != follower.id)
    }

    @Test func repeatOneFollowsItself() {
        var q = queue(album)
        q.repeatMode = .one
        #expect(q.follow(q.peekNext!) == .current)
        #expect(q.history.isEmpty)
    }

    @Test func aStaleFollowerIsAMismatchAndStillMovesOnce() {
        var q = queue(album)
        let stale = q.peekNext!
        q.playNext([song("7", album: "700", index: 1)])
        #expect(q.follow(stale) == .mismatch)
        #expect(q.current?.ratingKey == "7")
        #expect(q.history.count == 1)
    }
}
