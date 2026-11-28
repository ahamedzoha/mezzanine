import Testing
@testable import MezzanineKit

@Suite struct BitPerfectStatusTests {
    private func status(leveling: LoudnessMode = .off, equalizer: EqualizerSettings = .flat,
                        crossfade: CrossfadeSetting = .off, volume: Float = 1, muted: Bool = false,
                        trackRate: Int? = 44_100, deviceRate: Double? = 44_100, streaming: Bool = false) -> BitPerfectStatus {
        BitPerfectStatus.evaluate(leveling: leveling, equalizer: equalizer, crossfade: crossfade, volume: volume,
                                  isMuted: muted, trackRate: trackRate, deviceRate: deviceRate,
                                  isStreamingPath: streaming)
    }

    @Test func untouchedIsBitPerfect() {
        #expect(status().isBitPerfect)
        #expect(status().reasons.isEmpty)
    }

    @Test func eachSettingNamesItsReason() {
        #expect(status(leveling: .auto).reasons == [.leveling])
        #expect(status(equalizer: EqualizerSettings(isEnabled: true, gains: [3])).reasons == [.equalizer])
        #expect(status(crossfade: .seconds(4)).reasons == [.crossfade])
        #expect(status(volume: 0.8).reasons == [.volume])
        #expect(status(muted: true).reasons == [.volume])
        #expect(status(deviceRate: 48_000).reasons == [.sampleRate])
    }

    @Test func anEqualizerThatChangesNothingIsNoReason() {
        #expect(status(equalizer: EqualizerSettings(isEnabled: true)).isBitPerfect)
        #expect(status(equalizer: EqualizerSettings(isEnabled: false, gains: [6])).isBitPerfect)
    }

    @Test func unknownRatesRaiseNoObjection() {
        #expect(status(trackRate: nil, deviceRate: 48_000).isBitPerfect)
        #expect(status(deviceRate: nil).isBitPerfect)
    }

    @Test func streamingPathLeavesOutWhatDoesNotApplyToIt() {
        let result = status(leveling: .track, equalizer: EqualizerSettings(isEnabled: true, gains: [3]),
                            crossfade: .seconds(6), volume: 0.5, deviceRate: 48_000, streaming: true)
        #expect(result.reasons == [.leveling, .volume, .sampleRate, .streaming])
        #expect(!result.isBitPerfect)
    }
}
