import SwiftUI
import MezzanineKit

/// Settings ▸ Music: how songs play (leveling, crossfade, what follows a video), the output
/// they play on (sample rate, whether they reach it bit-perfect) and that output's equalizer.
struct MusicSettingsView: View {
    @Environment(MusicSoundSettings.self) private var sound
    @Environment(MusicSession.self) private var music
    @AppStorage("revealMusicEqualizer") private var revealEqualizer = false
    @AppStorage(LyricsService.lookupsKey) private var lyricsLookups = true
    @AppStorage(MusicMenuBar.settingKey) private var showsMenuBar = true
    @AppStorage(MusicRadio.keepPlayingKey) private var keepPlayingSimilar = true

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                playbackSection
                outputSection
                equalizerSection.id("equalizer")
                lyricsSection
                menuBarSection
            }
            .formStyle(.grouped)
            .tint(Color(nsColor: .systemGray))
            .onAppear { reveal(proxy) }
            .onChange(of: revealEqualizer) { reveal(proxy) }
        }
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        guard revealEqualizer else { return }
        proxy.scrollTo("equalizer", anchor: .top)
        revealEqualizer = false
    }

    // MARK: Playback

    private var playbackSection: some View {
        @Bindable var sound = sound
        return Section {
            Picker(selection: $sound.loudnessMode) {
                ForEach(LoudnessMode.allCases, id: \.self) { Text($0.label).tag($0) }
            } label: {
                Text("Volume leveling")
                Text(MusicSoundWords.caption(sound.loudnessMode))
            }
            Picker("Crossfade", selection: Binding(
                get: { sound.crossfade.length ?? 0 },
                set: { sound.crossfade = $0 > 0 ? .seconds($0) : .off })) {
                Text("Off").tag(0.0)
                ForEach(MusicSoundWords.crossfadeChoices(including: sound.crossfadeLength), id: \.self) {
                    Text(MusicSoundWords.seconds($0)).tag($0)
                }
            }
            Picker("After a video", selection: $sound.afterVideo) {
                ForEach(MusicSoundSettings.AfterVideo.allCases) { Text($0.label).tag($0) }
            }
            Toggle(isOn: $keepPlayingSimilar) {
                Text("Keep playing similar music")
                Text("When the queue ends, songs like the last ones play next.")
            }
        } header: {
            Text("Playback")
        } footer: {
            Text(sound.streamingPathActive
                 ? "Albums played in order stay gapless. Crossfade doesn’t apply to this song: it plays on the streaming path."
                 : "Albums played in order stay gapless.")
        }
    }

    // MARK: Lyrics and menu bar

    private var lyricsSection: some View {
        Section {
            Toggle(isOn: $lyricsLookups) {
                Text("Look up lyrics online")
                Text("Sends the song’s title, artist, album and length to lrclib.net. Lyrics the server has are always used first.")
            }
            .onChange(of: lyricsLookups) { _, on in
                if !on { Task { await LyricsService.finder.clear() } }
            }
        } header: {
            Text("Lyrics")
        }
    }

    private var menuBarSection: some View {
        Section {
            Toggle(isOn: $showsMenuBar) {
                Text("Show in menu bar")
                Text("A small player in the menu bar while music is queued.")
            }
        } header: {
            Text("Menu Bar")
        }
    }

    // MARK: Output

    private var outputSection: some View {
        Section {
            if sound.hasOutput {
                Toggle(isOn: Binding(get: { sound.supportsRateSwitching && sound.matchSampleRate },
                                     set: { sound.matchSampleRate = $0 })) {
                    Text("Match source sample rate")
                    Text(matchCaption)
                }
                .disabled(!sound.supportsRateSwitching)
                LabeledContent("Sample rate") {
                    Text(sound.deviceRate.map(MusicSoundWords.rate) ?? "Unknown").monospacedDigit()
                }
                bitPerfectRow
            } else {
                Text("No output. Connect one to set its sample rate and equalizer.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(sound.hasOutput ? "Output · \(sound.deviceName)" : "Output")
        }
    }

    private var matchCaption: String {
        if sound.supportsRateSwitching {
            return "Switches this output to each song’s rate, and back afterwards."
        }
        guard let rate = sound.fixedRate else { return "This output doesn’t offer other sample rates." }
        return "This output only runs at \(MusicSoundWords.rate(rate))."
    }

    private var bitPerfectRow: some View {
        let status = sound.bitPerfect
        let hasSong = music.status == .playing || music.status == .paused
        let answer: (text: String, symbol: String) = !status.isBitPerfect ? ("No", "minus.circle")
            : hasSong ? ("Yes", "checkmark.circle.fill")
            : music.status == .loading ? ("Loading", "arrow.trianglehead.2.clockwise") : ("Nothing playing", "pause.circle")
        var lines = status.reasons.map(\.label)
        if status.isBitPerfect {
            lines = [music.status == .loading ? "Checked when the song starts."
                    : hasSong ? "The song reaches the output unchanged."
                    : "Your settings leave the sound unchanged. A song’s sample rate is checked when it plays."]
        }
        return LabeledContent {
            Label(answer.text, systemImage: answer.symbol).labelStyle(.titleAndIcon)
        } label: {
            Text("Bit-perfect")
            Text(lines.joined(separator: "\n"))
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Equalizer

    private var equalizerSection: some View {
        let equalizer = sound.equalizer
        let preset = equalizer.matchingPreset
        return Section {
            if sound.streamingPathActive {
                Label("The equalizer doesn’t apply to this song: it plays on the streaming path.",
                      systemImage: "info.circle")
            }
            Group {
                Toggle("On", isOn: Binding(get: { sound.equalizer.isEnabled },
                                           set: { sound.setEqualizerEnabled($0) }))
                    .accessibilityLabel("Equalizer")
                Picker("Preset", selection: Binding(get: { sound.equalizer.matchingPreset },
                                                    set: { if let next = $0 { sound.applyPreset(next) } })) {
                    if preset == nil { Text("Custom").tag(EqualizerSettings.Preset?.none) }
                    ForEach(EqualizerSettings.Preset.allCases, id: \.self) {
                        Text($0.label).tag(Optional($0))
                    }
                }
            }
            .disabled(!sound.hasOutput)
            EqualizerBands(gains: equalizer.gains) { sound.setBandGain($0, band: $1) }
                .disabled(!sound.canCompare)
            LabeledContent {
                CompareButton(sound: sound, isComparing: sound.isComparing)
                    .fixedSize()
            } label: {
                Text("Compare")
                Text(sound.streamingPathActive ? "No effect on this song."
                     : !sound.canCompare ? "Switch the equalizer on to compare."
                     : sound.isComparing ? "The bands are bypassed." : "Hear the song without the bands.")
            }
            .disabled(!sound.canCompare || sound.streamingPathActive)
        } header: {
            Text("Equalizer")
        } footer: {
            Text("Boosted bands lower the overall level so nothing clips. Mezzanine remembers the equalizer for each output.")
        }
    }
}
