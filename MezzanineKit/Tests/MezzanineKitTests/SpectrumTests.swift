import Foundation
import Testing
@testable import MezzanineKit

@Suite struct SpectrumTests {
    func sine(_ frequency: Double, amplitude: Float = 1, rate: Double = 48_000, count: Int = 4096) -> [Float] {
        (0..<count).map { amplitude * Float(sin(2 * .pi * frequency * Double($0) / rate)) }
    }

    @Test func aFullScaleToneLightsItsBandOnly() {
        let analyzer = SpectrumAnalyzer(bandCount: 32)
        let levels = sine(1000).withUnsafeBufferPointer { analyzer.levels($0, sampleRate: 48_000) }
        let loudest = levels.indices.max { levels[$0] < levels[$1] }!
        #expect(levels[loudest] > 0.9)
        // 1 kHz on a 40 Hz…16 kHz log scale sits a little past the middle.
        #expect((15...19).contains(loudest))
        #expect(levels[0] < 0.3)
        #expect(levels[31] < 0.3)
    }

    @Test func quieterIsLowerAndSilenceIsZero() {
        let analyzer = SpectrumAnalyzer()
        let loud = sine(200).withUnsafeBufferPointer { analyzer.levels($0, sampleRate: 44_100) }.max()!
        let soft = sine(200, amplitude: 0.05).withUnsafeBufferPointer { analyzer.levels($0, sampleRate: 44_100) }.max()!
        #expect(soft < loud - 0.2)
        let silence = [Float](repeating: 0, count: 100).withUnsafeBufferPointer { analyzer.levels($0, sampleRate: 44_100) }
        #expect(silence.allSatisfy { $0 == 0 })
    }

    @Test func smootherRisesAtOnceAndFallsSlowly() {
        var smoother = SpectrumSmoother(bandCount: 2)
        smoother.update([1, 0.5], elapsed: 1 / 60)
        #expect(smoother.levels == [1, 0.5])
        smoother.update([0, 0], elapsed: 1 / 60)
        #expect(smoother.levels[0] > 0.85 && smoother.levels[0] < 1)
        for _ in 0..<120 { smoother.update([0, 0], elapsed: 1 / 60) }
        #expect(smoother.levels[0] < 0.01)
    }
}
