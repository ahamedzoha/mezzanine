import Testing
@testable import MezzanineKit

struct FadeEnvelopeTests {
    @Test func curveEndpointsAndConstantPowerMidpoint() {
        #expect(FadeCurve.equalPower.fadeOutGain(0) == 1)
        #expect(FadeCurve.equalPower.fadeOutGain(1) == 0)
        #expect(FadeCurve.equalPower.fadeInGain(0) == 0)
        #expect(FadeCurve.equalPower.fadeInGain(1) == 1)
        let out = Double(FadeCurve.equalPower.fadeOutGain(0.5))
        let incoming = Double(FadeCurve.equalPower.fadeInGain(0.5))
        #expect(abs(out * out + incoming * incoming - 1) < 0.0001)
    }

    @Test func rampsAndZeroLengths() {
        let params = CrossfadeParameters(outgoingDuration: 10, outgoingFadeStart: 8, outgoingFadeLength: 2,
                                         incomingStart: 6, incomingFadeLength: 2, curve: .linear)
        #expect(params.outgoingGain(at: 7) == 1)
        #expect(params.outgoingGain(at: 8) == 1)
        #expect(params.outgoingGain(at: 10) == 0)
        #expect(params.incomingGain(at: 5) == 0)
        #expect(params.incomingGain(at: 6) == 0)
        #expect(params.incomingGain(at: 8) == 1)
        let noRamps = CrossfadeParameters(outgoingDuration: 10, outgoingFadeStart: 2, outgoingFadeLength: 0,
                                          incomingStart: 6, incomingFadeLength: 0)
        #expect(noRamps.outgoingGain(at: 9) == 1)
        #expect(noRamps.outgoingGain(at: 10) == 1)
        #expect(noRamps.outgoingGain(at: 10.1) == 0)
        #expect(noRamps.incomingGain(at: 6) == 1)
    }
}
