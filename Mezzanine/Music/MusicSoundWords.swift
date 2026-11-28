import SwiftUI
import MezzanineKit

/// How the sound settings are written, for Settings ▸ Music and the Controls menu.
enum MusicSoundWords {
    static func caption(_ mode: LoudnessMode) -> String {
        switch mode {
        case .off: "Songs play at their own level."
        case .track: "Each song is brought to the same level."
        case .album: "Each album is leveled as a whole."
        case .auto: "Album for albums in order, Track otherwise."
        }
    }

    /// The crossfade lengths offered (2, 4 … 12 s), with `length` among them when it falls between.
    static func crossfadeChoices(including length: Double) -> [Double] {
        let offered = Array(stride(from: MusicSoundSettings.crossfadeLengths.lowerBound,
                                   through: MusicSoundSettings.crossfadeLengths.upperBound, by: 2))
        if offered.contains(where: { sameLength($0, length) }) { return offered }
        return (offered + [length]).sorted()
    }

    static func sameLength(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.05 }

    /// "6 seconds", "4.5 seconds".
    static func seconds(_ length: Double) -> String {
        let number = length.formatted(.number.precision(.fractionLength(0...1)))
        return sameLength(length, 1) ? "1 second" : "\(number) seconds"
    }

    /// "44.1 kHz", "48 kHz".
    static func rate(_ hertz: Double) -> String {
        "\((hertz / 1000).formatted(.number.precision(.fractionLength(0...1)))) kHz"
    }

    /// A band's gain as shown over its slider: "+3", "0", "−3".
    static func gain(_ db: Double) -> String {
        let value = Int(db.rounded())
        return value > 0 ? "+\(value)" : value < 0 ? "−\(-value)" : "0"
    }

    /// A band's gain as VoiceOver says it: "+3 decibels".
    static func spokenGain(_ db: Double) -> String {
        let value = Int(db.rounded())
        return "\(value > 0 ? "+" : "")\(value) \(abs(value) == 1 ? "decibel" : "decibels")"
    }

    /// A band's frequency as written under its slider: "32", "1k".
    static func frequency(_ hertz: Double) -> String {
        hertz < 1000 ? "\(Int(hertz))" : "\(Int(hertz / 1000))k"
    }
}

/// Changes made from a key, a menu item or the compare button: each is said to VoiceOver,
/// since nothing on screen may show it.
extension MusicSoundSettings {
    var canCompare: Bool { hasOutput && equalizer.isEnabled }

    func toggleEqualizer() {
        guard hasOutput else { return }
        setEqualizerEnabled(!equalizer.isEnabled)
        announce(equalizer.isEnabled ? "Equalizer on" : "Equalizer off")
    }

    /// A preset chosen from the menu; it switches the equalizer on.
    func choosePreset(_ preset: EqualizerSettings.Preset) {
        guard hasOutput else { return }
        applyPreset(preset)
        announce("Equalizer: \(preset.label)")
    }

    func toggleCompare() {
        guard canCompare else { return }
        isComparing.toggle()
        announce(isComparing ? "Comparing without the equalizer" : "Equalizer back in")
    }

    func chooseCrossfade(_ setting: CrossfadeSetting) {
        crossfade = setting
        announce(crossfade.length.map { "Crossfade \(Self.words($0))" } ?? "Crossfade off")
    }

    func toggleCrossfade() {
        chooseCrossfade(isCrossfadeOn ? .off : .seconds(crossfadeLength))
    }

    private static func words(_ length: Double) -> String { MusicSoundWords.seconds(length) }

    private func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }
}
