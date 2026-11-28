import Testing
import Foundation
@testable import MezzanineKit

private extension QueuedTrack {
    static func invented(
        ratingKey: String,
        albumKey: String? = "8001",
        duration: TimeInterval = 210,
        partID: Int? = 1001,
        partKey: String? = "/library/parts/1001/1/file.flac",
        codec: String? = "flac",
        channels: Int? = 2,
        bitrate: Int? = 900
    ) -> QueuedTrack {
        QueuedTrack(
            ratingKey: ratingKey,
            title: "Track \(ratingKey)",
            artist: "Example Artist",
            album: "Example Album",
            albumKey: albumKey,
            duration: duration,
            partKey: partKey,
            partID: partID,
            codec: codec,
            channels: channels,
            bitrate: bitrate
        )
    }
}

@Suite struct DownloadPlanTests {

    // MARK: prefetch

    @Test func remoteNetworkPrefetchesOnlyAheadEntries() {
        let current = QueuedTrack.invented(ratingKey: "1", albumKey: "A", partID: 1, partKey: "/p/1")
        let upNext = [
            QueuedTrack.invented(ratingKey: "2", albumKey: "A", partID: 2, partKey: "/p/2"),
            QueuedTrack.invented(ratingKey: "3", albumKey: "A", partID: 3, partKey: "/p/3"),
            QueuedTrack.invented(ratingKey: "4", albumKey: "A", partID: 4, partKey: "/p/4"),
            QueuedTrack.invented(ratingKey: "5", albumKey: "A", partID: 5, partKey: "/p/5"),
        ]
        let plan = DownloadPlan.prefetch(current: current, upNext: upNext, isLocalNetwork: false)
        #expect(plan.map(\.ratingKey) == ["2", "3"])
    }

    @Test func localNetworkExtendsThroughUnbrokenAlbumRun() {
        let current = QueuedTrack.invented(ratingKey: "1", albumKey: "A", partID: 1, partKey: "/p/1")
        let upNext = [
            QueuedTrack.invented(ratingKey: "2", albumKey: "A", partID: 2, partKey: "/p/2"),
            QueuedTrack.invented(ratingKey: "3", albumKey: "A", partID: 3, partKey: "/p/3"),
            QueuedTrack.invented(ratingKey: "4", albumKey: "A", partID: 4, partKey: "/p/4"),
            QueuedTrack.invented(ratingKey: "5", albumKey: "B", partID: 5, partKey: "/p/5"),
            // Same album again after a break must not be included.
            QueuedTrack.invented(ratingKey: "6", albumKey: "A", partID: 6, partKey: "/p/6"),
        ]
        let plan = DownloadPlan.prefetch(current: current, upNext: upNext, isLocalNetwork: true)
        #expect(plan.map(\.ratingKey) == ["2", "3", "4"])
    }

    @Test func localNetworkCapsAtLimit() {
        let current = QueuedTrack.invented(ratingKey: "0", albumKey: "A", partID: 100, partKey: "/p/100")
        let upNext = (1...25).map { i in
            QueuedTrack.invented(ratingKey: "\(i)", albumKey: "A", partID: 200 + i, partKey: "/p/\(200 + i)")
        }
        let defaultCap = DownloadPlan.prefetch(current: current, upNext: upNext, isLocalNetwork: true)
        #expect(defaultCap.count == 16)
        #expect(defaultCap.last?.ratingKey == "16")

        let customCap = DownloadPlan.prefetch(current: current, upNext: upNext, isLocalNetwork: true, limit: 5)
        #expect(customCap.count == 5)
    }

    @Test func filtersToNativeWithPartIDAndPartKeyAndDeduplicatesByPartID() {
        let current = QueuedTrack.invented(ratingKey: "1", albumKey: "A", partID: 1, partKey: "/p/1")
        let upNext = [
            // Engine route (vorbis) -> skipped
            QueuedTrack.invented(ratingKey: "2", albumKey: "A", partID: 2, partKey: "/p/2", codec: "vorbis"),
            // Surround (>2 ch) -> engine route -> skipped
            QueuedTrack.invented(ratingKey: "3", albumKey: "A", partID: 3, partKey: "/p/3", codec: "flac", channels: 6),
            // Missing partID -> skipped
            QueuedTrack.invented(ratingKey: "4", albumKey: "A", partID: nil, partKey: "/p/4"),
            // Missing partKey -> skipped
            QueuedTrack.invented(ratingKey: "5", albumKey: "A", partID: 5, partKey: nil),
            // Valid native
            QueuedTrack.invented(ratingKey: "6", albumKey: "A", partID: 6, partKey: "/p/6"),
            // Duplicate partID 6 -> skipped
            QueuedTrack.invented(ratingKey: "7", albumKey: "A", partID: 6, partKey: "/p/6"),
            // Next valid native
            QueuedTrack.invented(ratingKey: "8", albumKey: "A", partID: 8, partKey: "/p/8"),
        ]
        let plan = DownloadPlan.prefetch(current: current, upNext: upNext, isLocalNetwork: true)
        #expect(plan.map(\.ratingKey) == ["6", "8"])
    }

    @Test func nilCurrentOrNilAlbumKeyDoesNotTreatNilAsMatchingAlbum() {
        let current = QueuedTrack.invented(ratingKey: "1", albumKey: nil, partID: 1, partKey: "/p/1")
        let upNext = [
            QueuedTrack.invented(ratingKey: "2", albumKey: nil, partID: 2, partKey: "/p/2"),
            QueuedTrack.invented(ratingKey: "3", albumKey: nil, partID: 3, partKey: "/p/3"),
            QueuedTrack.invented(ratingKey: "4", albumKey: nil, partID: 4, partKey: "/p/4"),
        ]
        let withNilAlbum = DownloadPlan.prefetch(current: current, upNext: upNext, isLocalNetwork: true, ahead: 2)
        #expect(withNilAlbum.map(\.ratingKey) == ["2", "3"])

        let withNilCurrent = DownloadPlan.prefetch(current: nil, upNext: upNext, isLocalNetwork: true, ahead: 1)
        #expect(withNilCurrent.map(\.ratingKey) == ["2"])
    }

    @Test func manualBreakInsideAheadStopsAlbumExtension() {
        let current = QueuedTrack.invented(ratingKey: "1", albumKey: "A", partID: 1, partKey: "/p/1")
        let upNext = [
            QueuedTrack.invented(ratingKey: "2", albumKey: "B", partID: 2, partKey: "/p/2"),
            QueuedTrack.invented(ratingKey: "3", albumKey: "A", partID: 3, partKey: "/p/3"),
            QueuedTrack.invented(ratingKey: "4", albumKey: "A", partID: 4, partKey: "/p/4"),
        ]
        let plan = DownloadPlan.prefetch(current: current, upNext: upNext, isLocalNetwork: true, ahead: 2)
        #expect(plan.map(\.ratingKey) == ["2", "3"])
    }

    // MARK: startRoute

    @Test func startRouteSwitchesUncachedSlowNativeToEngine() {
        #expect(DownloadPlan.startRoute(base: .native, isCached: false, estimatedSeconds: 3.0) == .engine)
        #expect(DownloadPlan.startRoute(base: .native, isCached: false, estimatedSeconds: 1.51) == .engine)
    }

    @Test func startRouteKeepsNativeWhenCachedFastAtBoundaryOrUnknown() {
        #expect(DownloadPlan.startRoute(base: .native, isCached: true, estimatedSeconds: 10.0) == .native)
        #expect(DownloadPlan.startRoute(base: .native, isCached: false, estimatedSeconds: 1.5) == .native)
        #expect(DownloadPlan.startRoute(base: .native, isCached: false, estimatedSeconds: 0.4) == .native)
        #expect(DownloadPlan.startRoute(base: .native, isCached: false, estimatedSeconds: nil) == .native)
    }

    @Test func startRouteKeepsEngineBaseRoute() {
        #expect(DownloadPlan.startRoute(base: .engine, isCached: true, estimatedSeconds: 0.1) == .engine)
        #expect(DownloadPlan.startRoute(base: .engine, isCached: false, estimatedSeconds: nil) == .engine)
    }

    @Test func equalizerOrCrossfadeWaitsForTheWholeFile() {
        #expect(DownloadPlan.maxStartWait(equalizerAudible: false, crossfadeOn: false) == 1.5)
        for (equalizer, crossfade) in [(true, false), (false, true), (true, true)] {
            let wait = DownloadPlan.maxStartWait(equalizerAudible: equalizer, crossfadeOn: crossfade)
            #expect(DownloadPlan.startRoute(base: .native, isCached: false, estimatedSeconds: 90, maxWait: wait) == .native)
        }
        // A file the native deck can't play still streams.
        let wait = DownloadPlan.maxStartWait(equalizerAudible: true, crossfadeOn: false)
        #expect(DownloadPlan.startRoute(base: .engine, isCached: false, estimatedSeconds: 1, maxWait: wait) == .engine)
    }

    // MARK: QueuedTrack.estimatedBytes

    @Test func estimatedBytesComputesSizeFromKbpsAndDuration() {
        // 320 kbps * 1000 / 8 = 40_000 B/s * 100 s = 4_000_000 bytes.
        let track = QueuedTrack.invented(ratingKey: "1", duration: 100, bitrate: 320)
        #expect(track.estimatedBytes == 4_000_000)
    }

    @Test func estimatedBytesNilWhenUnknownOrNonPositive() {
        #expect(QueuedTrack.invented(ratingKey: "1", duration: 100, bitrate: nil).estimatedBytes == nil)
        #expect(QueuedTrack.invented(ratingKey: "2", duration: 100, bitrate: 0).estimatedBytes == nil)
        #expect(QueuedTrack.invented(ratingKey: "3", duration: 100, bitrate: -128).estimatedBytes == nil)
        #expect(QueuedTrack.invented(ratingKey: "4", duration: 0, bitrate: 320).estimatedBytes == nil)
        #expect(QueuedTrack.invented(ratingKey: "5", duration: -5, bitrate: 320).estimatedBytes == nil)
    }
}
