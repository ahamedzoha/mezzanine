import Foundation
import Testing
@testable import MezzanineKit

struct EqualizerSettingsTests {
    @Test func normalizesBandsAndPreamp() {
        var settings = EqualizerSettings(isEnabled: true, preampDB: 30, gains: [15, -.infinity, -15])
        #expect(settings.preampDB == 12)
        #expect(settings.gains.count == 10)
        #expect(settings.gains[0] == 12)
        #expect(settings.gains[1] == 0)
        #expect(settings.gains[2] == -12)
        settings.setGain(3, band: 10)
        settings.setPreamp(.nan)
        #expect(settings.preampDB == 0)
    }

    @Test func lenientDecodingNormalizesAndDefaultsMissingKeys() throws {
        let decoded = try JSONDecoder().decode(EqualizerSettings.self, from: Data(#"{"isEnabled":true,"preampDB":99,"gains":[1,2]}"#.utf8))
        #expect(decoded.isEnabled)
        #expect(decoded.preampDB == 12)
        #expect(decoded.gains.count == 10)
        #expect(decoded.gains[1] == 2)
        let defaults = try JSONDecoder().decode(EqualizerSettings.self, from: Data("{}".utf8))
        #expect(defaults == .flat)
    }

    @Test func presetsRoundTripAndHeadroom() {
        var settings = EqualizerSettings(isEnabled: true, preampDB: 2)
        settings.apply(.bassBoost)
        #expect(settings.matchingPreset == .bassBoost)
        #expect(settings.preampDB == 0)
        #expect(settings.headroomPreampDB == -5)
        #expect(settings.isAudible)
        settings.apply(.flat)
        #expect(settings.isFlat)
        #expect(!settings.isAudible)
    }
}
