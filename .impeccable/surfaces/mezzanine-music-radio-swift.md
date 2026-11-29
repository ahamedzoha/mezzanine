---
version: 1
slug: "mezzanine-music-radio-swift"
primary_target: "Mezzanine/Music/RadioPage.swift"
related_targets: ["Mezzanine/Music/MusicRadio.swift", "Mezzanine/Music/MusicRootView.swift", "Mezzanine/Navigation/Sidebar.swift", "Mezzanine/Navigation/AppCommands.swift"]
---

## Scope

Music M4: the Radio page (sidebar row under Music), the Radio shelf on the Music root, Start Radio in
menus. Mode: Operate with Experience tiles (the covers lead, one click plays). Radio is built on this
Mac from GET-only calls; no Plex play queues. Round run in-thread (owner's 2026-11-29 trial: no
agents); direction "Dial" chosen by the session, open to the owner's redirect.

## Direction contract

THESIS: A radio dial of the owner's own records: every station is a 2 × 2 of covers it would play,
named plainly, and one click puts it on. Refuses the category default: gradient tiles with big
genre words and neon colour per station.

OWN-WORLD: Bias Light and Sleeve unchanged. No hue per station; the covers are the colour. Lilac only
on the Bridge's Play button (the page's primary action) and the focused tile's title.

STORY: Open Radio, see four stations as cover quartets with a name and one line each; rest on one, it
lifts and shows the play disc; click and it plays (the bar picks it up). Below, the two DJs work from
what is playing. Last, Bridge: pick two songs, play the path between them.

WIREFRAME:
```
Radio                                   (22 pt, gutter)
Built on this Mac from 3,341 songs      (facts, secondary)

Stations                                (17 pt semibold)
[2x2 covers 150][2x2][2x2][2x2]
 Whole Library   Seldom Played  Year by Year  One Album
 one line tertiary each

DJs
[2x2][2x2]   Drift · Echo   (disabled with "Play a song first" when nothing plays)

Bridge
From [ song field / playing song ]   To [ song field ]   (Play Bridge) lilac
```

## Measurements

- Tiles: 150 pt square 2 × 2 cover mosaic (1 pt graphite seams, 12 pt outer radius), shelf spacing
  20 pt, title 12 pt semibold ink-secondary (lilac when focused), one description line 12 pt tertiary
  always shown (stations have no facts to hide). Lift, shadow, play disc as music cards. A click plays;
  Return and Space play. A starting station shows a small progress in place of the disc.
- Covers: albums the station would draw from (Whole Library: most played; Seldom Played: least
  listened; Year by Year: the oldest years; One Album: random). Missing art: raised well with a note.
- Year by Year: context menu and ⋯ "Start in the 1960s…2020s" (decades the library has).
- Bridge: two search fields (index search, songs only, a menu of 8 matches), From defaults to the
  playing song; Play Bridge (lilac capsule) disabled until both are set; a path with no songs says
  "No path between these two songs." on the gutter.
- Root: a "Radio" shelf of the four station tiles after the wall caption, before Plex's rows.

## Words

Whole Library — "Everything, leaning on what you play and rate". Seldom Played — "Songs few people
listen to". Year by Year — "Your library in year order". One Album — "A random album, then another".
Drift — "Each song leads to the nearest next". Echo — "A sound-alike after each song in Up Next".
Bridge — "From one song's sound to another's". Start Radio on an item: "<Title> Radio". After a queue
runs out: "Similar Music". Settings ▸ Music ▸ Playback: "Keep playing similar music" ("When the queue
ends, songs like the last ones play next.").

## Constraints

- Every action is a key and a menu item: Controls ▸ Start Radio ⌃⌘R (from the playing song), Item ▸
  Start Radio (artist, album, song) ⌥⇧⌘R, Go ▸ Radio ⌃⌘O. Echo and Drift in Controls ▸ Radio.
- No focus rings; left-aligned on the 40 pt gutter; ForEach identity by station; async loads drop
  stale answers; sidebar clicks through `Sidebar.deferredSelection`.
