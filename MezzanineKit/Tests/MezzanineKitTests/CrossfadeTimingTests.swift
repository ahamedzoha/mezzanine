import Testing
import Foundation
@testable import MezzanineKit

@Suite struct CrossfadeTimingTests {
    /// A 6 s crossfade between two 240 s tracks.
    let plain = CrossfadeParameters(outgoingDuration: 240, outgoingFadeStart: 234, outgoingFadeLength: 6,
                                    incomingStart: 234, incomingFadeLength: 6)

    private func resolve(_ p: CrossfadeParameters, out: Double = 240, inc: Double = 240, earliest: Double = 0) -> CrossfadeTiming? {
        CrossfadeTiming.resolve(p, outgoingDuration: out, incomingDuration: inc, earliestStart: earliest)
    }

    @Test func inTimeKeepsThePlan() throws {
        let t = try #require(resolve(plain))
        #expect(t == CrossfadeTiming(handover: 234, outgoingFadeStart: 234, outgoingFadeLength: 6, incomingFadeLength: 6))
    }

    @Test func distancesHoldFromTheEndOfTheRealFile() throws {
        // The file is 0.4 s shorter than Plex said.
        let t = try #require(resolve(plain, out: 239.6))
        #expect(abs(t.handover - 233.6) < 1e-9)
        #expect(abs(t.outgoingFadeStart - 233.6) < 1e-9)
        #expect(abs(t.outgoingFadeLength - 6) < 1e-9)
    }

    @Test func aLateFollowerShrinksTheOverlap() throws {
        let t = try #require(resolve(plain, earliest: 237))
        #expect(t.handover == 237)
        #expect(t.outgoingFadeStart == 237)
        #expect(abs(t.outgoingFadeLength - 3) < 1e-9)
        #expect(abs(t.incomingFadeLength - 3) < 1e-9)
    }

    @Test func tooLateIsAPlainJoin() {
        #expect(resolve(plain, earliest: 239.8) == nil)
        #expect(resolve(plain, earliest: 241) == nil)
    }

    @Test func aTrackTooShortToOverlapIsAPlainJoin() {
        #expect(resolve(plain, inc: 0.3) == nil)
        #expect(resolve(plain, out: 0) == nil)
        #expect(resolve(plain, inc: .nan) == nil)
    }

    @Test func overlapNeverPassesHalfTheOutgoingFile() throws {
        let t = try #require(resolve(plain, out: 8))
        #expect(t.handover == 4)
        #expect(t.outgoingFadeStart >= t.handover)
        #expect(t.outgoingFadeStart + t.outgoingFadeLength <= 8 + 1e-9)
    }

    @Test func quietIntroStartsTheFollowerBeforeTheFadeOut() throws {
        let p = CrossfadeParameters(outgoingDuration: 240, outgoingFadeStart: 234, outgoingFadeLength: 6,
                                    incomingStart: 230, incomingFadeLength: 2)
        let t = try #require(resolve(p))
        #expect(t.handover == 230)
        #expect(t.outgoingFadeStart == 234)
        #expect(t.outgoingFadeLength == 6)
        #expect(t.incomingFadeLength == 2)
    }

    @Test func quietTailHasNoOutgoingRamp() throws {
        let p = CrossfadeParameters(outgoingDuration: 240, outgoingFadeStart: 232, outgoingFadeLength: 0,
                                    incomingStart: 232, incomingFadeLength: 6)
        let t = try #require(resolve(p))
        #expect(t.outgoingFadeLength == 0)
        #expect(t.handover == 232)
    }

    @Test func lateAfterAFinishedRampFadesQuickly() throws {
        // The planned ramp ends 5 s before the end (a quiet tail follows) and has passed.
        let p = CrossfadeParameters(outgoingDuration: 240, outgoingFadeStart: 232, outgoingFadeLength: 3,
                                    incomingStart: 232, incomingFadeLength: 6)
        let t = try #require(resolve(p, earliest: 237))
        #expect(t.handover == 237)
        #expect(t.outgoingFadeStart == 237)
        #expect(abs(t.outgoingFadeLength - CrossfadeTiming.minimumOverlap) < 1e-9)
    }
}
