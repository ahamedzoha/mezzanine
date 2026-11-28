import Testing
import Foundation
@testable import MezzanineKit

private extension QueuedTrack {
    static func invented(
        ratingKey: String,
        albumKey: String? = "8001",
        index: Int? = 1,
        discIndex: Int? = 1
    ) -> QueuedTrack {
        QueuedTrack(
            ratingKey: ratingKey,
            title: "Track \(ratingKey)",
            artist: "Example Artist",
            album: "Example Album",
            albumKey: albumKey,
            duration: 200,
            index: index,
            discIndex: discIndex
        )
    }
}

@Suite struct AlbumOrderLoudnessTests {

    @Test func trueWhenPreviousOrNextIsConsecutiveOnSameAlbum() {
        let t1 = QueuedTrack.invented(ratingKey: "1", index: 1, discIndex: 1)
        let t2 = QueuedTrack.invented(ratingKey: "2", index: 2, discIndex: 1)
        let t3 = QueuedTrack.invented(ratingKey: "3", index: 3, discIndex: 1)

        // First track with consecutive next
        #expect(LoudnessPlan.playsInAlbumOrder(t1, previous: nil, next: t2, isShuffled: false))
        // Middle track with only previous matching
        #expect(LoudnessPlan.playsInAlbumOrder(t2, previous: t1, next: nil, isShuffled: false))
        // Last track with consecutive previous
        #expect(LoudnessPlan.playsInAlbumOrder(t3, previous: t2, next: nil, isShuffled: false))
    }

    @Test func discBoundaryCountsAsConsecutive() {
        let disc1Last = QueuedTrack.invented(ratingKey: "10", index: 8, discIndex: 1)
        let disc2First = QueuedTrack.invented(ratingKey: "11", index: 1, discIndex: 2)

        #expect(LoudnessPlan.playsInAlbumOrder(disc1Last, previous: nil, next: disc2First, isShuffled: false))
        #expect(LoudnessPlan.playsInAlbumOrder(disc2First, previous: disc1Last, next: nil, isShuffled: false))
    }

    @Test func falseWhenShuffledEvenIfNeighboursAreConsecutive() {
        let t1 = QueuedTrack.invented(ratingKey: "1", index: 1, discIndex: 1)
        let t2 = QueuedTrack.invented(ratingKey: "2", index: 2, discIndex: 1)
        let t3 = QueuedTrack.invented(ratingKey: "3", index: 3, discIndex: 1)

        #expect(!LoudnessPlan.playsInAlbumOrder(t2, previous: t1, next: t3, isShuffled: true))
    }

    @Test func falseWhenAlbumKeyIsNil() {
        let t1 = QueuedTrack.invented(ratingKey: "1", albumKey: nil, index: 1, discIndex: 1)
        let t2 = QueuedTrack.invented(ratingKey: "2", albumKey: nil, index: 2, discIndex: 1)

        #expect(!LoudnessPlan.playsInAlbumOrder(t2, previous: t1, next: nil, isShuffled: false))
    }

    @Test func falseForDifferentAlbumsSkippedTracksReversedOrderOrMissingIndices() {
        let t1 = QueuedTrack.invented(ratingKey: "1", albumKey: "8001", index: 1, discIndex: 1)
        let otherAlbumT2 = QueuedTrack.invented(ratingKey: "2", albumKey: "8002", index: 2, discIndex: 1)
        let skippedT3 = QueuedTrack.invented(ratingKey: "3", albumKey: "8001", index: 3, discIndex: 1)
        let unnumbered = QueuedTrack.invented(ratingKey: "4", albumKey: "8001", index: nil, discIndex: 1)

        // Different album even with consecutive track numbers
        #expect(!LoudnessPlan.playsInAlbumOrder(t1, previous: nil, next: otherAlbumT2, isShuffled: false))
        // Non-consecutive track numbers (1 -> 3)
        #expect(!LoudnessPlan.playsInAlbumOrder(t1, previous: nil, next: skippedT3, isShuffled: false))
        // Reversed order (2 -> 1)
        #expect(!LoudnessPlan.playsInAlbumOrder(t1, previous: QueuedTrack.invented(ratingKey: "2b", index: 2, discIndex: 1), next: nil, isShuffled: false))
        // Isolated track with no neighbours
        #expect(!LoudnessPlan.playsInAlbumOrder(t1, previous: nil, next: nil, isShuffled: false))
        // Missing index
        #expect(!LoudnessPlan.playsInAlbumOrder(unnumbered, previous: t1, next: nil, isShuffled: false))
    }
}
