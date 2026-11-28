import Foundation

/// Whether the samples in the file reach the output device unchanged, and if not, why.
///
/// It judges what Mezzanine does to the signal; the device's own volume and other apps sharing
/// the output are outside it.
public struct BitPerfectStatus: Sendable, Equatable {
    public enum Reason: String, Sendable, CaseIterable {
        case leveling, equalizer, crossfade, volume, sampleRate, streaming

        public var label: String {
            switch self {
            case .leveling: "Volume leveling is on"
            case .equalizer: "The equalizer is on"
            case .crossfade: "Crossfade is on"
            case .volume: "Volume is below 100 % or muted"
            case .sampleRate: "The output’s sample rate differs from the song’s"
            case .streaming: "This song plays on the streaming path"
            }
        }
    }

    /// Empty when the output is bit-perfect; in `Reason`'s order.
    public var reasons: [Reason]
    public var isBitPerfect: Bool { reasons.isEmpty }

    public init(reasons: [Reason]) { self.reasons = reasons }

    /// `trackRate` and `deviceRate` in Hz; an unknown one raises no objection. On the streaming
    /// path the equalizer and crossfade don't apply, so they are not listed.
    public static func evaluate(leveling: LoudnessMode, equalizer: EqualizerSettings, crossfade: CrossfadeSetting,
                                volume: Float, isMuted: Bool, trackRate: Int?, deviceRate: Double?,
                                isStreamingPath: Bool) -> BitPerfectStatus {
        var reasons: [Reason] = []
        if leveling != .off { reasons.append(.leveling) }
        if equalizer.isAudible, !isStreamingPath { reasons.append(.equalizer) }
        if crossfade.length != nil, !isStreamingPath { reasons.append(.crossfade) }
        if isMuted || volume < 0.9995 { reasons.append(.volume) }
        if let trackRate, trackRate > 0, let deviceRate, deviceRate > 0, abs(Double(trackRate) - deviceRate) > 1 {
            reasons.append(.sampleRate)
        }
        if isStreamingPath { reasons.append(.streaming) }
        return BitPerfectStatus(reasons: reasons)
    }
}
