import Foundation

/// A `CrossfadePlan` placed on the two files that are really playing, and on how far the
/// outgoing one has already got.
///
/// The planner works from Plex's metadata and assumes there is time to spare. The engine knows
/// the files' true lengths, and a follower can arrive late (still downloading, changed by the
/// user, resumed after a pause near the end). All times are seconds; the outgoing ones are on
/// the outgoing file's clock.
public struct CrossfadeTiming: Sendable, Hashable {
    /// Where the incoming track starts sounding.
    public var handover: Double
    public var outgoingFadeStart: Double
    /// 0: the outgoing track plays out with no ramp.
    public var outgoingFadeLength: Double
    /// 0: the incoming track starts at full level.
    public var incomingFadeLength: Double
    public var curve: FadeCurve

    /// Less than this left to overlap is not worth a crossfade: the join is plain.
    public static let minimumOverlap = 0.5

    public init(handover: Double, outgoingFadeStart: Double, outgoingFadeLength: Double,
                incomingFadeLength: Double, curve: FadeCurve = .equalPower) {
        self.handover = handover
        self.outgoingFadeStart = outgoingFadeStart
        self.outgoingFadeLength = outgoingFadeLength
        self.incomingFadeLength = incomingFadeLength
        self.curve = curve
    }

    /// The plan keeps its distances from the end of the outgoing track. `earliestStart` is the
    /// first moment on the outgoing clock the follower can still be started: after it, the
    /// overlap and both ramps shrink to what is left. Nil means join plainly.
    public static func resolve(_ parameters: CrossfadeParameters, outgoingDuration: Double,
                               incomingDuration: Double, earliestStart: Double) -> CrossfadeTiming? {
        guard outgoingDuration.isFinite, incomingDuration.isFinite, earliestStart.isFinite,
              outgoingDuration > 0, incomingDuration > 0 else { return nil }
        let overlap = min(parameters.overlap, outgoingDuration / 2, incomingDuration)
        guard overlap >= minimumOverlap else { return nil }
        let planned = outgoingDuration - overlap
        let late = earliestStart > planned
        let handover = late ? earliestStart : planned
        let remaining = outgoingDuration - handover
        // A hair of tolerance: `outDur - (outDur - x)` is not always `x` in floating point.
        guard remaining >= minimumOverlap - 1e-9 else { return nil }

        var fadeStart = max(handover, outgoingDuration - (parameters.outgoingDuration - parameters.outgoingFadeStart))
        var fadeLength = 0.0
        if parameters.outgoingFadeLength > 0 {
            let plannedEnd = outgoingDuration - (parameters.outgoingDuration - parameters.outgoingFadeStart)
                + parameters.outgoingFadeLength
            fadeLength = min(plannedEnd, outgoingDuration) - fadeStart
            if fadeLength < min(minimumOverlap, parameters.outgoingFadeLength) - 1e-9 {
                // Too late for the planned ramp: fade quickly over what is left.
                fadeStart = handover
                fadeLength = min(remaining, minimumOverlap)
            }
        } else {
            fadeStart = handover
        }
        var incoming = min(max(0, parameters.incomingFadeLength), incomingDuration / 2)
        if late { incoming = min(incoming, remaining) }
        return CrossfadeTiming(handover: handover, outgoingFadeStart: fadeStart, outgoingFadeLength: max(0, fadeLength),
                               incomingFadeLength: incoming, curve: parameters.curve)
    }
}
