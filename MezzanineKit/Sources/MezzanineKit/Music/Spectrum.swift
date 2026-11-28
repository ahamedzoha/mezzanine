import Accelerate
import Foundation

/// Turns a block of audio into band levels for the Now Playing room's spectrum: a Hann-windowed
/// FFT of the newest `size` samples, summed into log-spaced bands from 40 Hz to 16 kHz, each
/// mapped from −72…−6 dBFS to 0…1. Not thread-safe: one per tap, used from the tap's thread.
public final class SpectrumAnalyzer: @unchecked Sendable {
    public let bandCount: Int
    public let size: Int
    private let log2n: vDSP_Length
    private let fft: vDSP.FFT<DSPSplitComplex>
    private let window: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var magnitudes: [Float]
    private var edges: [Int] = []
    private var edgesRate: Double = 0

    static let floorDB: Float = -72
    static let ceilingDB: Float = -6
    static let lowest: Double = 40
    static let highest: Double = 16_000

    public init(bandCount: Int = 32, size: Int = 2048) {
        precondition(size.nonzeroBitCount == 1 && size >= 64)
        self.bandCount = bandCount
        self.size = size
        log2n = vDSP_Length(size.trailingZeroBitCount)
        fft = vDSP.FFT(log2n: log2n, radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        real = [Float](repeating: 0, count: size / 2)
        imag = [Float](repeating: 0, count: size / 2)
        magnitudes = [Float](repeating: 0, count: size / 2)
    }

    /// Levels 0…1 for mono `samples` (the newest `size` are used; fewer are zero-padded).
    public func levels(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double) -> [Float] {
        guard sampleRate > 0 else { return [Float](repeating: 0, count: bandCount) }
        var block = [Float](repeating: 0, count: size)
        let take = min(size, samples.count)
        if take > 0 {
            for i in 0..<take { block[size - take + i] = samples[samples.count - take + i] }
        }
        vDSP.multiply(block, window, result: &block)
        let half = size / 2
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                block.withUnsafeBufferPointer { bp in
                    bp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                fft.forward(input: split, output: &split)
                split.imagp[0] = 0 // the packed Nyquist term
                magnitudes.withUnsafeMutableBufferPointer { mp in
                    vDSP_zvabs(&split, 1, mp.baseAddress!, 1, vDSP_Length(half))
                }
            }
        }
        if edgesRate != sampleRate { makeEdges(sampleRate) }
        // vDSP's real FFT is scaled by 2, and the Hann window halves a sine's peak: a full-scale
        // sine reads about `size / 2` in its bin.
        let scale = 2 / Float(size)
        var out = [Float](repeating: 0, count: bandCount)
        for band in 0..<bandCount {
            let lo = edges[band], hi = max(edges[band + 1], lo + 1)
            var peak: Float = 0
            for bin in lo..<min(hi, half) { peak = max(peak, magnitudes[bin]) }
            let db = 20 * log10(max(peak * scale, 1e-9))
            out[band] = min(1, max(0, (db - Self.floorDB) / (Self.ceilingDB - Self.floorDB)))
        }
        return out
    }

    /// The FFT bin where each band starts (`bandCount + 1` edges, log-spaced).
    private func makeEdges(_ sampleRate: Double) {
        let binWidth = sampleRate / Double(size)
        let top = min(Self.highest, sampleRate / 2)
        let ratio = top / Self.lowest
        edges = (0...bandCount).map { i in
            let f = Self.lowest * pow(ratio, Double(i) / Double(bandCount))
            return max(1, Int((f / binWidth).rounded(.down)))
        }
        edgesRate = sampleRate
    }
}

/// Bars that rise at once and fall back slowly, so the spectrum reads as music, not noise.
public struct SpectrumSmoother: Sendable {
    public private(set) var levels: [Float]
    /// How much of the gap a falling bar closes per second.
    public var release: Float = 6

    public init(bandCount: Int) { levels = [Float](repeating: 0, count: bandCount) }

    public mutating func update(_ target: [Float], elapsed: TimeInterval) {
        if levels.count != target.count { levels = [Float](repeating: 0, count: target.count) }
        let fall = min(1, release * Float(elapsed))
        for i in levels.indices {
            levels[i] = target[i] >= levels[i] ? target[i] : levels[i] + (target[i] - levels[i]) * fall
        }
    }

    public mutating func reset() { levels = levels.map { _ in 0 } }
}
