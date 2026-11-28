import Foundation

/// Chooses the output device's nominal sample rate for a track ("Match source sample rate").
public enum SampleRatePlan {
    private static let commonRates: [Double] = [
        44_100, 48_000, 88_200, 96_000, 176_400, 192_000, 352_800, 384_000,
    ]
    private static let tolerance: Double = 1.0

    /// `available`: the device's supported nominal rates as ranges (a single rate is lower == upper).
    /// Returns the rate the device should run at, or nil when it should be left alone.
    public static func target(trackRate: Int?, available: [ClosedRange<Double>], current: Double) -> Double? {
        guard let trackRate, trackRate > 0, !available.isEmpty else { return nil }
        let rate = Double(trackRate)

        let chosen =
            supportedRate(near: rate, in: available)
            ?? [2.0, 4.0, 8.0].lazy.compactMap { supportedRate(near: rate * $0, in: available) }.first
            ?? smallestDiscreteAbove(rate, in: available)
            ?? available.map(\.upperBound).max()

        guard let chosen, abs(chosen - current) > tolerance else { return nil }
        return chosen
    }

    private static func supportedRate(near target: Double, in available: [ClosedRange<Double>]) -> Double? {
        available
            .map { clamp(target, to: $0) }
            .filter { abs($0 - target) <= tolerance }
            .min { abs($0 - target) < abs($1 - target) }
    }

    private static func smallestDiscreteAbove(_ rate: Double, in available: [ClosedRange<Double>]) -> Double? {
        var candidates: [Double] = []
        for range in available {
            if range.lowerBound == range.upperBound {
                candidates.append(range.lowerBound)
            } else {
                // Wide ranges don't enumerate every step; check standard rates and the clamped track rate.
                for common in commonRates {
                    let clamped = clamp(common, to: range)
                    if abs(clamped - common) <= tolerance {
                        candidates.append(clamped)
                    }
                }
                candidates.append(clamp(rate, to: range))
            }
        }
        return candidates.filter { $0 > rate + tolerance }.min()
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
