---
version: 1
slug: "mezzanine-settings-music"
primary_target: "Mezzanine/Settings/MusicSettingsView.swift"
related_targets: ["Mezzanine/Settings/EqualizerControls.swift", "Mezzanine/Settings/SettingsView.swift", "Mezzanine/Music/MusicSoundSettings.swift", "Mezzanine/Music/MusicSoundWords.swift", "Mezzanine/Music/MusicKeys.swift", "Mezzanine/Navigation/AppCommands.swift"]
---

## Scope

Music M2: the sound settings. A Settings tab, "Music", after Sound, shown only when the server has a music library, and the Controls menu's Equalizer and Crossfade submenus with their keys. Mode: Operate. Design confirmed by the owner before the build.

Audience/job: the owner at his desk, setting up how music sounds on the output in front of him: leveling, crossfade, the equalizer by ear (with an A/B), and whether a DAC or receiver gets the file untouched. His wife: pointer-first, if at all; the defaults need nothing from her.

## Direction contract

THESIS: The nearest sibling is the Sound tab: a grouped form of native controls that states facts. No custom chrome, no lilac, no meters or curves.

OWN-WORLD: macOS Settings. System type, system controls tinted grey, tabular figures for numbers. The only drawn mark is the 1 pt line at 0 dB behind the sliders.

FIRST VIEWPORT: Playback (Volume leveling with a caption, Crossfade, After a video; footer "Albums played in order stay gapless."), then the head of "Output · <device name>". The tab scrolls to the equalizer.

STORY: pick leveling and crossfade once; look at the output to see its rate and why it isn't bit-perfect; switch the equalizer on, pick a preset, nudge bands, hold Compare to hear the difference. While listening, the same switches are in the Controls menu.

FORM: Equalizer inline: ten vertical sliders side by side, gain above, frequency below, dB marks at the leading edge. Everything else is a picker, a switch or a fact row.

## Measurements

- Window: the Settings window's own size; nothing clips at 520 × 420 (content). Eight toolbar tabs fit at 520.
- Equalizer: sliders 132 pt tall in equal columns, a 24 pt axis column, value and frequency in caption, monospaced digits, shrinking (never truncating) with larger text.
- Range ±12 dB, 1 dB per step: drag, arrow keys (Page Up/Down 3 dB, Home/End the ends), VoiceOver adjust.

## States

- No output: "No output. Connect one to set its sample rate and equalizer."; equalizer controls disabled.
- One-rate output: Match source sample rate disabled, "This output only runs at 48 kHz."
- Nothing playing: Bit-perfect says "Nothing playing" when the settings allow it, else "No" with the reasons.
- Streaming path: the Crossfade footer and a row in Equalizer say neither applies to this song.
- Equalizer off: sliders and Compare disabled. Comparing: "Stop Comparing", "The bands are bypassed."

## Constraints

- Every action is a rebindable `MusicKey` and a Controls menu item: Equalizer ⇧⌘E, Compare Without Equalizer ⌥⇧⌘E, Equalizer Settings… ⌥⌘E, Crossfade ⌥⌘X. Menu and key changes are announced.
- Hold to Compare must never stick: release, drag out, window or app focus loss, keyboard focus leaving, tab change and close all end it.
- Match source sample rate changes the real device: never switch it on in tests.
- Bit-perfect is words and a symbol, never colour alone.

## Open decisions

- No pre-amp slider (the headroom pre-amp is automatic). No user presets.
- Equalizer Settings… opens the tab at its top; it does not scroll to the equalizer.
