import Foundation

extension FadeCurve {
    /// Calculates the outgoing envelope value at normalized progress.
    public func fadeOutGain(_ progress: Double) -> Float {
        let p = progress.isFinite ? min(max(progress, 0), 1) : 0
        if p == 0 { return 1 }
        if p == 1 { return 0 }
        switch self {
        case .equalPower: return Float(cos(p * .pi / 2))
        case .linear: return Float(1 - p)
        }
    }

    /// Calculates the incoming envelope value at normalized progress.
    public func fadeInGain(_ progress: Double) -> Float {
        let p = progress.isFinite ? min(max(progress, 0), 1) : 0
        if p == 0 { return 0 }
        if p == 1 { return 1 }
        switch self {
        case .equalPower: return Float(sin(p * .pi / 2))
        case .linear: return Float(p)
        }
    }
}

extension CrossfadeParameters {
    /// Gain of the outgoing track at `time` seconds on the outgoing track's clock.
    public func outgoingGain(at time: Double) -> Float {
        guard time.isFinite else { return 1 }
        guard outgoingFadeLength > 0 else { return time <= outgoingDuration ? 1 : 0 }
        if time < outgoingFadeStart { return 1 }
        let progress = (time - outgoingFadeStart) / outgoingFadeLength
        return curve.fadeOutGain(progress)
    }

    /// Gain of the incoming track at `time` on the same clock: 0 before incomingStart.
    public func incomingGain(at time: Double) -> Float {
        guard time.isFinite, time >= incomingStart else { return 0 }
        guard incomingFadeLength > 0 else { return 1 }
        return curve.fadeInGain((time - incomingStart) / incomingFadeLength)
    }
}
