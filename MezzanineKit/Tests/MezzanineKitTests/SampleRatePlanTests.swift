import Testing
import Foundation
@testable import MezzanineKit

@Suite struct SampleRatePlanTests {

    private let standardDiscrete: [ClosedRange<Double>] = [
        44_100...44_100,
        48_000...48_000,
        88_200...88_200,
        96_000...96_000,
        176_400...176_400,
        192_000...192_000,
    ]

    // MARK: Invalid / no-op inputs

    @Test func nilOrNonPositiveTrackRateReturnsNil() {
        #expect(SampleRatePlan.target(trackRate: nil, available: standardDiscrete, current: 48_000) == nil)
        #expect(SampleRatePlan.target(trackRate: 0, available: standardDiscrete, current: 48_000) == nil)
        #expect(SampleRatePlan.target(trackRate: -44_100, available: standardDiscrete, current: 48_000) == nil)
    }

    @Test func emptyAvailableReturnsNil() {
        #expect(SampleRatePlan.target(trackRate: 44_100, available: [], current: 48_000) == nil)
    }

    // MARK: Preference (a): exact rate

    @Test func exactRateMatchedWhenDifferentFromCurrent() {
        #expect(SampleRatePlan.target(trackRate: 44_100, available: standardDiscrete, current: 48_000) == 44_100)
        #expect(SampleRatePlan.target(trackRate: 96_000, available: standardDiscrete, current: 44_100) == 96_000)
    }

    @Test func exactRateAlreadyActiveReturnsNil() {
        #expect(SampleRatePlan.target(trackRate: 44_100, available: standardDiscrete, current: 44_100) == nil)
    }

    @Test func toleranceOfOneHertzAppliesToDeviceAndCurrent() {
        let slightlyOff: [ClosedRange<Double>] = [44_100.5...44_100.5, 48_000...48_000]
        #expect(SampleRatePlan.target(trackRate: 44_100, available: slightlyOff, current: 48_000) == 44_100.5)
        // Current within 1 Hz of chosen rate means no change needed.
        #expect(SampleRatePlan.target(trackRate: 44_100, available: standardDiscrete, current: 44_101) == nil)
        #expect(SampleRatePlan.target(trackRate: 44_100, available: standardDiscrete, current: 44_099.2) == nil)
        // Beyond 1 Hz triggers switch.
        #expect(SampleRatePlan.target(trackRate: 44_100, available: standardDiscrete, current: 44_102) == 44_100)
    }

    // MARK: Preference (b): integer multiples (x2, x4, x8)

    @Test func prefersSmallestSupportedIntegerMultiple() {
        let noBase: [ClosedRange<Double>] = [48_000...48_000, 88_200...88_200, 176_400...176_400]
        #expect(SampleRatePlan.target(trackRate: 44_100, available: noBase, current: 48_000) == 88_200)

        let onlyX4: [ClosedRange<Double>] = [48_000...48_000, 176_400...176_400]
        #expect(SampleRatePlan.target(trackRate: 44_100, available: onlyX4, current: 48_000) == 176_400)

        let onlyX8: [ClosedRange<Double>] = [48_000...48_000, 352_800...352_800]
        #expect(SampleRatePlan.target(trackRate: 44_100, available: onlyX8, current: 48_000) == 352_800)

        // Low-rate source upsampled to x4 = 44100.
        let cdRates: [ClosedRange<Double>] = [44_100...44_100, 48_000...48_000]
        #expect(SampleRatePlan.target(trackRate: 11_025, available: cdRates, current: 48_000) == 44_100)
    }

    @Test func integerMultipleInsideWideRangeIsUsed() {
        let range: [ClosedRange<Double>] = [88_200...192_000]
        #expect(SampleRatePlan.target(trackRate: 44_100, available: range, current: 96_000) == 88_200)
    }

    // MARK: Preference (c): smallest discrete rate above track rate

    @Test func fallsBackToSmallestDiscreteRateAboveTrackRate() {
        // 44.1 kHz track on a 48/96 kHz-only device: no x2/x4/x8 (88.2/176.4/352.8) -> picks 48 kHz.
        let fortyEightFamily: [ClosedRange<Double>] = [48_000...48_000, 96_000...96_000]
        #expect(SampleRatePlan.target(trackRate: 44_100, available: fortyEightFamily, current: 96_000) == 48_000)

        // 32 kHz track on 44.1/48 kHz device -> picks 44.1 kHz.
        let cdFamily: [ClosedRange<Double>] = [44_100...44_100, 48_000...48_000]
        #expect(SampleRatePlan.target(trackRate: 32_000, available: cdFamily, current: 48_000) == 44_100)
    }

    @Test func wideRangeUsesClampedRateOrCommonDiscreteRateAboveTrackRate() {
        // 44.1 kHz track with continuous range 50..70 kHz (no multiple, no common rate inside) -> clamped 50 kHz.
        let narrowRange: [ClosedRange<Double>] = [50_000...70_000]
        #expect(SampleRatePlan.target(trackRate: 44_100, available: narrowRange, current: 60_000) == 50_000)

        // 32 kHz track with continuous range 44.1..60 kHz -> 44.1 kHz.
        let wideRange: [ClosedRange<Double>] = [44_100...60_000]
        #expect(SampleRatePlan.target(trackRate: 32_000, available: wideRange, current: 48_000) == 44_100)
    }

    // MARK: Preference (d): highest supported rate

    @Test func fallsBackToHighestSupportedRateWhenAllAreBelowTrackRate() {
        let capped: [ClosedRange<Double>] = [44_100...44_100, 48_000...48_000]
        #expect(SampleRatePlan.target(trackRate: 192_000, available: capped, current: 44_100) == 48_000)
        #expect(SampleRatePlan.target(trackRate: 192_000, available: capped, current: 48_000) == nil)

        let rangedCap: [ClosedRange<Double>] = [44_100...96_000]
        #expect(SampleRatePlan.target(trackRate: 384_000, available: rangedCap, current: 48_000) == 96_000)
    }
}
