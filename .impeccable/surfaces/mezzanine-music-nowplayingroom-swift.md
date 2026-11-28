---
version: 1
slug: "mezzanine-music-nowplayingroom-swift"
primary_target: "Mezzanine/Music/NowPlayingRoom.swift"
related_targets: ["Mezzanine/Music/NowPlayingBar.swift","Mezzanine/Music/MusicSession.swift"]
---

## Scope

Music M3: the Now Playing room (full window, slid up from the Now Playing bar or ⌘L), its lyrics / Up Next / History panels, the spectrum, the music sleep timer and the menu-bar mini player. Mode: Experience (the cover leads). Audience: the owner at his desk in a dim room with an album on; his wife pointer-first.

Chosen sketch: `.impeccable/review/music-m3/screen.html` ("Lit screen", owner's pick 2026-11-29 over Gatefold and Lyric wall; local, gitignored). Seed seed:89ba116211495b33.

## Direction contract

THESIS: The cover is the lit screen in a dark room, and the music is its bias light. The room stays graphite; the only colour comes off the cover's edges as spectrum bars in the cover's own UltraBlur colours. Words run one line at a time beneath it, like subtitles. Refuses the category default: a blurred-art backdrop under a centred cover with a full lyrics wall.

OWN-WORLD: Bias Light unchanged (graphite, ink, one lilac nowhere here except a focused Up Next title; Liquid Glass none: the room is content, not chrome). The wash is a radial bloom from the cover's centre (top-left corner colour inside, top-right outside, 0.55 → 0.25 → 0), not the four-corner room light; the floor ramp darkens the bottom.

FORM: Lit screen. Two columns as one group, centred in the window: the stage (cover with its spectrum) and the side column (400 pt, 100 pt gap; 320 pt and 56 pt gap below 1,180 pt of window width).

## Measurements

- Cover: square, 12 pt radius, deep shadow (`0 22 44 / .6` + `0 4 10 / .4`), no coloured glow. Side = min(600, window height − 300, window width − 80 − column − gap), at least 220. Top at 96 pt.
- Spectrum: 20 bars along the top edge rising up to 46 pt, 20 mirrored along the bottom falling up to 46 pt, 6 pt gaps, 10 pt inset, 3 pt top corners; top bars in the top-left colour, bottom bars in the bottom-right colour, each fading to clear at its tip (0.85 alpha at the root). Bars rise at once and fall back slowly (smoother release 6/s). Paused or stopped: bars settle to nothing. Reduce Motion: bars hold still at a low fixed curve (no animation); the wash stays. The tap runs only while the room is on screen.
- Lyric line: 22 pt semibold ink under the stage (stage bottom + 60), the next line 15 pt medium secondary below it; left-aligned with the cover; hidden when the Lyrics panel is open, when there are no timed lyrics (plain lyrics show only in the panel), and before the first line starts.
- Side column default: "Playing from <context>" 12 pt secondary; title 34 pt bold, −0.3 tracking, 2 lines max; "Artist · Album" 15 pt secondary (each a link: Go to Artist / Go to Album, closes the room); 48 × 1 hairline; caption "Track 4 of 11 · FLAC · 24-bit · 96 kHz" 13 pt medium secondary, tabular; scrub (3 pt ink on 20 % ink, 20 pt hit strip) 44 pt below, times 12 pt secondary tabular ("1:38" and "−2:21"); transport 22 pt below: shuffle, previous, 52 pt ink play disc (graphite glyph), next, repeat, 30 pt apart (shuffle / repeat ink when on, secondary when off, with a dot under them, never lilac); volume row (speaker, 160 pt slider); "Up Next" 12 pt semibold secondary then two rows (36 pt art, 6 pt radius; title 13 medium; "Artist · 3:52" 12 secondary) and "N more" 12 secondary; nothing queued: "Nothing up next" secondary.
- Floor row (left edge of the side column, 40 pt from the bottom): Lyrics (Y), Up Next (Q), History (H), Sleep, AirPlay, as 12 pt secondary text buttons with a symbol; the open panel's button is ink. Sleep reads "Sleep" or the time left ("23 min", "End of Song", "End of Queue").
- Panels (Y / Q / H, or the floor buttons): the side column keeps title (17 pt semibold), "Artist · Album" and a compact transport row (scrub + 34 pt disc) at its top, and the panel fills the rest, scrolling:
  - Lyrics: every line 20 pt semibold, past and future secondary-ink, the current line ink; keeps the current line a third of the way down; a click on a timed line seeks there; plain lyrics scroll freely; "Lyrics from LRCLIB" / "Lyrics from Plex" 12 pt tertiary at the end. States: looking ("Looking for lyrics…"), none ("No lyrics for this song."), instrumental ("Instrumental."), off ("Lyrics lookups are off. Settings ▸ Music"). Real lyrics never in logs or pictures.
  - Up Next: "Playing Next" (the added songs) then "From <context>"; 44 pt rows (36 pt art), drag to reorder within a part, ⌫ or the row's ⋯ ▸ Remove from Up Next, double-click plays it now (skips to it). Clear Up Next in the panel's ⋯.
  - History: newest first, same rows; double-click plays it again (Play Next then skip).
- Top: close (⌄, 30 pt graphite 45 % circle) top-left on the 40 pt gutter, ⋯ top-right (Go to Album, Go to Artist, Rating ▸, Sleep Timer ▸, Lyrics ▸ Show Lyrics / Look Up Online toggle). Both inside the window's title-bar zone below the traffic lights (top 52).
- Motion: the room slides up from the bar's edge with a fade (0.35 s, ease out); closing slides down (0.25 s). Reduce Motion: 0.2 s crossfade. The toolbar hides with animations off when the room opens (filmOwnsToolbar rule) and comes back when it closes.
- Narrow and short windows: the side column drops the Up Next rows below 640 pt of height; below 900 pt of width the lyric line drops and the cover shrinks first.

## Sleep timer (music)

Off · End of Song · End of Queue · 15 / 30 / 45 / 60 / 90 Minutes. The last 20 s fade the volume; at the end playback pauses (never quits) and the timer clears. End of Song / End of Queue stop "keep playing similar" from adding more. In the room's floor row, Controls ▸ Sleep Timer, the room's ⋯ and the menu-bar player.

## Menu-bar player

MenuBarExtra (window style), shown while a queue exists (Settings ▸ Music ▸ Show in Menu Bar, on by default). Symbol `music.note` (playing: `waveform`, still). Window 300 pt: 56 pt art + title (13 semibold, 1 line) + artist (12 secondary); scrub line with times; previous / play disc 34 / next; Open Now Playing (opens the main window and the room); sleep line when a timer runs. Graphite on the system menu material; no lilac.

## Keys

⌘L Now Playing (toggle) · ⌥⌘U Up Next · ⌥⌘Y Lyrics · Esc closes the room (or the open panel first). In the room, bare keys: Space play/pause, ←/→ 10 s, ⌘←/⌘→ previous/next, ↑/↓ volume, Y lyrics, Q Up Next, H History, S shuffle, R repeat. All `MusicKey`s, rebindable, listed in the ⌘/ sheet.

## Constraints

- No centred messages: empty states sit in the side column, left-aligned.
- Every room action has a key and a pointer path; VoiceOver: the spectrum is hidden from accessibility; lyrics lines are buttons ("Go to 1 minute 38 seconds").
- Async lyrics loads drop stale answers (compare the track after the await).
