# Progress

## Where things stand (2026-12-20: 1.8.3, Music M8 shipped in 1.8.0)

1.8.3 moves Ogg Vorbis (94 library songs) from `EngineDeck` to the native deck. The M0 note "seeks 896
frames off" was a single sample: measured against ffmpeg on 39 library files, `AVAudioFile` decodes
Vorbis exactly in order (the same 128-frame start in every file, exact length), but a seek lands 128,
576 or 1024 frames late depending on the block there, so no constant fixes it. `TrackCache` now keeps
a `decodesToPCM` source (`MusicRoute.needsDecodedCopy`) as `<partID>.caf`, 32-bit float decoded in
order by `DecodedCopy` (ExtAudioFile: `AVAudioFile.read` drops the last read past a file's real end,
and decoded Vorbis peaks reach 1.23, so no integer format). Cost: ~21 MB per minute in the 4 GB cache;
decode 0.3–0.7 s per song. A copy that fails throws `TrackCacheError.undecodable` (not retried) and
the song streams on `EngineDeck`. Found from the owner's "why no visualizer" on a Vorbis song: the
spectrum tap, the equalizer and the boost (engine deck volume caps at 1) never reached that deck.
WMA (11) and E-AC-3 / surround (24) still play there.

1.8.2 (from the 2026-12-20 music pipeline check): listens carry a MusicBrainz `recording_mbid`
(kit `MusicBrainzLookup`: Plex's `mbid://` track guid is a release-track id, so it reads the
album's release, follows merge redirects, matches by position then title, and falls back to a
`tid:` search; looked up while the song plays, at most 1 s wait when it ends); quit sends queued
listens for up to 3 s (`ScrobbleCenter.flushBeforeQuit`); Aurral's admin key (user −1) is refused
with `AurralClient.sharedKeyMessage`, and Discover shows it; queue entries take the on-screen
item's cover over the index's older copy (`LibraryStore.queuedTracks`). The owner chose to switch
Mezzanine's ListenBrainz off (LB's Last.fm import already brings every device's plays; keeping both
counted Mac plays twice), so the recording ids now reach Last.fm only when it's set up in Mezzanine.

1.8.1 fixes songs stuck silent at 0:00 in mixed-rate playlists: an idle deck that had just changed
rate was timed by its old clock, because a render's host time lies in the future
(`MusicEngine.settledHostTime`). Regression test, on the real device and muted:
`MEZZANINE_LIVE_AUDIO=1 swift test --filter everySongOfAMixedRatePlaylist`.

Done and installed: M1–M9, M11–M13, multi-source Find Subtitles, app icon, stability sweep,
picture size, prewarm, mini player, new-episode notifications, Google Cast, full-screen chrome
watch, and distribution: Sparkle updates, the DMG installer and release CI (see below).
Ship with `Scripts/release.sh <x.y.z>` (CLAUDE.md ▸ Releases and updates). Next features:
`docs/ROADMAP.md`; the owner picks the order. **Music is in progress** (plan in
`~/.claude/plans/let-s-make-a-plan-kind-seahorse-of-5ad056f4-2273-4581-b78a-320a2ea6c15c.md`):
M0–M1 shipped in 1.1.0, M2 (engine depth) in 1.2.0, **M3 (Now Playing room, lyrics, menu-bar
player, sleep timer) in 1.3.0** (release run 46196287548, DMG on both repos). **M4 (client-side
radio) in 1.4.0** (CHANGELOG ▸ 1.4.0). **M5 (organize) in 1.5.0**, with the owner's Space and
seek-bar fixes (release run 46235843650, DMG on both repos, appcast has 1.5.0). Next: **M6**
(services framework and ListenBrainz / Last.fm scrobbling), **shipped in 1.6.0**. **M7 (Stats, Year in Review,
Tautulli) in 1.7.0.** Next: M8 (Aurral discovery), or the owner's pick. See "Handoff: next session" below.

## Handoff: next session

### How to work (owner, 2026-11-29: a trial to compare pace and token use with M2)

- **No subagents and no other agents** (no Sonnet, Luna or Gemini, no Orca worktrees). The main
  session does everything itself on **Opus 5**, one task after another.
- `/impeccable` and the HIG review still happen, in-thread (the HIG skills, not the
  `apple:hig-reviewer` agent; no sketcher or reviewer agents).
- Show the task list first (small tasks with a stop point), say the state at each stop point, one
  verification pass, one review round, then docs.
- Note at the end: wall time and token use, to compare with M2.
- M2 baseline: 1 session, first agent started 28 Nov 19:06, 1.2.0 release commit 29 Nov 02:59
  (about 8 h, including a wait for the 5-hour limit that ended at 21:40 and time waiting on the
  owner). Reported subagent tokens: engine 661k (84 min), its fix pass 826k (37 min), Settings UI
  408k (33 min), HIG review 135k (3 min); the main session and the Codex / Antigravity tasks were
  not measured.

### Lyrics timed for another cut — shipped in 1.8.4 (2026-12-22; release run 50981389656, DMG on both repos, appcast has 1.8.4; GitHub issue #1 closed)

- Owner (2026-12-21): "lyrics for vorbis tracks are out of sync", on Arnob "Chaina Bhabish"
  (*Arnob & Friends 2*, Vorbis, 221.6 s) in the installed 1.8.3.
- **Not a Vorbis or clock bug.** The decoded CAF matches an ffmpeg decode of the original to 128 frames
  (2.9 ms) and has the same frame count (9,771,300); the native deck's position is player frames over the
  file's rate, the same for every codec, and the song doesn't switch decks mid-play.
- **Cause: LRCLIB's timing belongs to another cut.** LRCLIB has three records for the song (221.6 s album,
  238 s single, 245 s) with identical timestamps; the album record copies the single's. In the file, singing
  runs 9.5–75 s, 94–115, 120–160 and 198–216; the lyrics start at 25.05 s and put 10 of 28 lines inside the
  76–93 s and 160–197 s instrumentals. No constant shift fits.
- **Survey** (2026-12-22, on-device SoundAnalysis "singing" over 30 Vorbis songs + 15 FLAC/MP3 controls with
  LRCLIB synced lyrics): two songs (both Vorbis, Bangla) have lyrics for another cut (25–34 % of lines inside
  quiet stretches ≥ 6 s); every other song 8 % or fewer, controls included. It showed on Vorbis because the
  owner's Vorbis songs are mostly Bangla, where LRCLIB timings are crowd-copied more often.
- **Fix (owner chose "auto-check, show plain"):** `LyricsFit` / `VocalActivity` / `LyricsFitStore` (kit) and
  `RoomData.checkTiming` (app). Once a song's file is cached, its timed lyrics are checked against where singing
  is heard (≈1–2 s CPU, once per song and lyrics, kept in `Caches/Lyrics/Timing.json`); lyrics timed for another
  cut show plain in the room with the line "These lyrics were timed for another version of this song, so they
  don't follow along." Too little singing heard (rap, some electronic) = `unknown`: lyrics stay timed.
  Streamed songs (no file) stay as found. Verified in Debug: Chaina Bhabish → misfit 10/28 (plain + note; 26 ms
  from the stored report on a replay), "Tokhon Jonak Joley" (Vorbis) → fits, timed. Tuning check:
  `MEZZANINE_LYRICSFIT_DIR=<dir of audio + same-name .lrc> swift test --filter LyricsFitLiveCheck`.
- Not done: a manual Earlier/Later nudge (offered, not chosen). Constant offsets were rare in the survey.

### Performance: scrolling not fully smooth — logged for a detailed pass (owner, 2026-12-02)

- Owner: scrolling jitters a little across the app, also in the installed 1.7.0; much better with
  Low Power Mode off (it caps the display at 60 Hz and slows the GPU).
- Measured (installed 1.7.0, Instruments SwiftUI template, 45 s of scrolling Home / Movies / Music):
  72 hitches at 120 Hz, mostly one frame; the render server and GPU were fine (15 and 1 slow
  frames); **app updates** caused them: 109 of 1,001 commits over 8.3 ms (max 58 ms). PosterCard
  bodies ran 7,528 times: every card tracked `frame(in: .global)` in `@State` via `onGeometryChange`,
  so scrolling re-rendered every visible card each frame (plus `SessionStore.posterURL` per body).
- Fixed (in 1.8.0): `FrameBox` (LibraryView) holds a card's place outside SwiftUI state, read only when
  it plays (PosterCard, GridPoster, list rows, episode rows; `TitleMenuItems.frameSource`). Also
  Discover's derived lists are cached, and Stats cards no longer read the index while drawing.
- Not verified: the after-recording (Release build) caught no scrolling, so the gain is unmeasured.
- Next pass: re-record with real scrolling (Release build, `xcrun xctrace record --template SwiftUI
  --attach <pid> --time-limit 45s`; the Animation Hitches template wrote 24 GB and failed to save);
  then look at per-card `.shadow` cost (≈20 views shadow every card), `SessionStore.posterURL` work in
  bodies, `CardInteraction` modifiers, and the NavigationStack/sidebar observation causes
  (`AppCommandCenter` selection, `HomeModel.ShelfFocus`). Traces deleted (hundreds of MB each); a killed
  recording leaves a `instruments*.ktrace` in `$TMPDIR` (24 GB once): remove it after any aborted run.
  Read a trace with `xcrun xctrace export --input <trace> --xpath '…table[@schema="hitches"|"swiftui-updates"|"time-profile"]'`
  and stream-parse the XML (swiftui-updates is GBs).

### M8 (2026-12-01): Aurral Discover — released in 1.8.0 (2026-12-02; 1.7.1's fixes folded in, 1.7.1 never shipped)

Built solo (no agents). Mapped Aurral 3.1's routes from the installed source on CT 101 and real
answers (saved to the session scratchpad only). The owner's per-user key (user 2) was fetched
with Aurral's own `getUserApiKey` into `.mezzanine-live.env` (mode 600, never printed).
- Kit: `AurralClient` (key in `X-Api-Key`; discover, by-tag, tags, trending, made-for-you + playlist,
  preferences, feedback, blocked tags, artist, similar, album tracks, unified search, album and song
  requests, activity queue/history), lenient models, `AurralImage` (CAA 1200 px → 500 px: 20 s → 3 s;
  Aurral release-group cover paths → CAA directly), index `musicBrainzMap`, `artistNameMap`, `trackKeys`.
  `ImagePipeline.setHeaders(_:host:)`: a service's key goes only to its host (Aurral mix covers).
  Tests: `AurralTests` (9, invented data), `AurralLiveCheck` (opt-in, decodes saved real answers).
- App: `ServiceKind.aurral`, Settings ▸ Services "Discovery" section (shared `AddressKeySheet` with
  Tautulli; Check says "Signed in as …"), sidebar Discover row only when Aurral is on, Go ▸ Discover ⌃⌘D,
  `DiscoverStore` (5-minute cache, Plex matching by MusicBrainz id then name, writes guarded),
  pages: Discover, Discover artist, mix (Play/Shuffle owned songs from Plex), Taste; `PreviewPlayer`
  (Aurral's `/api/deezer/preview/…` redirects to a signed Deezer URL that plays from the Mac; no key
  needed); Controls ▸ Stop Preview ⌘.; album-arrived notification after a library sync.
- Checked live (Debug, `-MezzanineNoActivity`): 484 suggestions from 45 seed artists, 6 "Because you
  like" rows, 128 taste tags, 100 chart songs, 17 mixes; Daily Mix 1 = 48 of 50 songs in Plex; preview
  plays; every write printed `ACTION aurral …` and sent nothing. Fixed from captures: non-square photos
  spilling out of circles, blank covers (CAA size, relative paths, keyed mix covers), seeds repeated
  (no ids), request titles repeating the status.
- Not done: arrow-key focus on Discover tiles (accessibility actions exist), a real request (needs the
  owner's pick), VoiceOver pass, Spotlight/Quick Open for Aurral artists.

### 1.7.1 (2026-12-01): tagged locally, not released (owner: keep developing first)

- Hour chart labels only every sixth hour (a band axis ignored a short `values:` list and labelled all 24);
  Tautulli key in `X-Api-Key` (Tautulli accepts it; the query `apikey` is gone); Tautulli sheet explains a
  sign-in page answer. Services "gone" in the installed app: they were only ever added to the Debug build.
- Homelab: `media-stats.zserver.xyz/api/v2` now passes Authentik, GET + `get_*` only (pve docs, 2026-12-01).
- **To release:** `git push origin v1.7.1` (the Release workflow runs on the tag; `release.sh 1.7.1`
  refuses an existing tag). Set the CHANGELOG date first if it ships on another day.

### M7 (2026-12-01): Stats and Year in Review — shipped in 1.7.0 (release run 46643743997, DMG on both repos, appcast has 1.7.0)

Built (solo Opus, no agents; in-thread design: Sleeve's graphite and ink, figures in Big Shoulders,
lilac only for the peak bar and the review labels):
- Kit `ListeningStats` (pure: periods, comparison against the same elapsed span of the last
  period, tops ranked by plays then time, streaks, diary, hour/weekday, `YearInReview`; "Various
  Artists" left out of artist tops; Plex's "A;B" artists shown as "A, B"), `ListeningPlay.fromPlexHistory`
  (song length from the index, average for songs no longer there), `LibraryIndex.trackSeconds`,
  `TautulliClient` (`get_tautulli_info`, paged `get_history media_type=track user_id=`; `play_duration`,
  else duration minus pauses), `ServiceKind.tautulli` (`.apiKey`, capability `listeningStats`).
  Tests: `ListeningStatsTests` (7), `TautulliTests` (4); all 499 kit tests pass.
- App: `ListeningStatsStore` (Tautulli when on, else Plex history; owner on own server = account 1;
  10 min freshness; stale answers dropped), Music ▸ Stats slice (sidebar, Go ▸ Stats ⌃⌘S), `StatsPage`,
  `YearReviewView` (Save Image… writes a words-only 1080 × 1350 PNG), Settings ▸ Services split into
  "Listening history" and "Stats" sections with a `TautulliSheet`.
- Checked live (read-only, Debug, `-MezzanineNoActivity`): Week, Month, All Time and 2026 Year in
  Review on the owner's history; fixed from captures: "Down 99%" (now same elapsed span), blank
  song and review covers (index lookup), "951%" (now "9.5× as much"), Various Artists ranking first.
- After the owner's first look: the hour chart drew no bars (number axis with ratio widths; now a
  band axis) and Diary covers were empty (history `thumb` names missing pictures; now `parentThumb`,
  then the index). Owner checked both on the Debug build.
- Not seen on screen: the Tautulli sheet, Save Image's output. Not run: Tautulli live (no key in
  `.mezzanine-live.env`), VoiceOver/Full Keyboard Access. Stats cards open on click and have
  VoiceOver actions but aren't arrow-key focusable like the other music grids.

### 1.6.1 (2026-11-29): self-measured loudness and Boost — released (run 46242957052, DMG on both repos, appcast has 1.6.1)

- Owner heard Bad Dreams (added today) far louder than Mr. Know It All: Plex had no loudness for it
  yet (analysis runs in nightly maintenance; 5 of the 60 newest songs had none), so it got 0 dB
  against −11.5 dB. Kit `LoudnessMeter` (BS.1770 with Accelerate) + `LoudnessStore`; the session
  measures unanalyzed songs from the cached file before play (0.2–0.9 s), matching Plex within
  0.02 LU on a 44.1 kHz FLAC, an MP3 and a 96 kHz FLAC. Streamed new songs (no file) take the
  median gain of measured queue neighbours (never above 0).
- `MasterBoost` (Settings ▸ Sound ▸ Boost, 0…+12 dB, music / films / both): music adds it after
  leveling (limiter engages above 0 dB), films multiply it into the output's volume (not on
  receiver/AirPods). Owner checked both on the Debug build.

### M6 shipped in 1.6.0 (2026-11-29; release run 46239940708, DMG on both repos, appcast has 1.6.0)

Built (solo Opus, no agents; in-thread design call: Settings ▸ Services reuses the subtitle-source
sheet pattern, grouped Form, status dot plus words, per-row switch):
- Kit `Services/`: `ServiceKind`, `ServiceConfig`/`ServiceHealth`, `ServiceHTTP` (5 s, no redirects,
  401/403 → refused, HTML/redirect → "sign-in page answered", `Retry-After`, redaction),
  `Capabilities` (`ScrobbleProvider`, `LyricsProvider`; LRCLIB moved here), `ListenTracker` (real
  listened time, seeks and pauses don't count), `ScrobbleQueue` (file per service, batches, 14-day
  drop, refused listens dropped one by one), `ListenBrainzClient` (token header; custom address for
  Maloja/Koito), `LastFMClient` (own API account, signed POSTs, desktop sign-in, batches of 50).
  `ServicesTests` (16, invented data).
- App: `ServiceRegistry` (per Plex profile, Keychain `<bundleID>.services`, checks at launch, wake,
  10 min), `ScrobbleCenter` (now playing at start; listen queued before quit, sent after),
  `MusicActivityReporter` samples the 250 ms position timer; Settings ▸ Services tab.
- Checked: kit tests pass; Debug build clean; captures of the tab (empty, seeded), both sheets;
  dry run of track 10025 under `-MezzanineNoActivity`: `ACTION scrobble listenBrainz nowPlaying`,
  then `listen … listened=41` at the close (62 s song). Seed removed from the Debug container.
- Owner checked on the Debug build: ListenBrainz token (Check answered the user name) and a real
  listen reached ListenBrainz. The owner's Plex account is connected to Last.fm (Plex scrobbles
  server-side, so Mezzanine plays already reach Last.fm): the Last.fm sheet now says adding it
  here counts songs twice. Not checked: Last.fm sign-in end to end, Maloja, VoiceOver on the sheets.
- For the 1.6.0 CHANGELOG: Settings ▸ Services with ListenBrainz and Last.fm scrobbling; the New
  Smart Mix sheet fix (below). Done (CHANGELOG ▸ 1.6.0).

### Waiting on the owner after 1.5.0 (M5)

- **For the next release's CHANGELOG:** "Fixed: the New Smart Mix sheet was cut off on the left"
  (its cover row was wider than the sheet; now 8 covers, clipped; owner checked it on the Debug build).
  DEBUG `-NewSmartMix YES` opens the sheet on the Playlists page (`-SidebarSelect "slice:playlists:<section>"`).
- M6 (ROADMAP ▸ Music): services framework (Settings ▸ Services, Keychain, health checks) and
  ListenBrainz / Last.fm scrobbling. Owner starts it in a fresh session.
- Not run against the server: real playlist writes (create, add, remove, move, undo). Every test ran
  under `-MezzanineNoActivity` (prints `ACTION playlist …`). First real check: a throwaway playlist the
  owner names, then remove it from Plex by hand (Mezzanine never deletes playlists).
- To try: Space while hovering anything (pauses/resumes only); the bar's seek track by pointer; the
  Filter menu on Albums/Artists/Songs; Versions on an album with a stray copy;
  Add to Playlist; editing a playlist by keys and drag; Smart Mixes; Spotlight for an artist or album;
  Shortcuts ▸ Play Music / Start Radio / Play Whole Library Radio.
- Not driven: VoiceOver and Full Keyboard Access on the new controls; Space by a real key press
  (the logic is page handlers plus one shell fallback); Siri phrases.
- Trial result (M5 + the two fixes, solo Opus, no agents): about 45 min of building, plus about
  20 min of release CI.

### Waiting on the owner after 1.4.0 (M4 radio)

Released 2026-11-29 (release run 46231222165, DMG on both repos, appcast has 1.4.0). To try on the
installed app: radio refills by ear (gapless/crossfade into added songs), Echo on a real queue,
Bridge's song fields by keyboard, Full Keyboard Access and VoiceOver on the station tiles, the
sidebar Radio row, windows under 900 pt; the direction ("Dial") and station names were the
session's choice, open to the owner's redirect. Next milestone: M5 (organize), or the owner's pick.
Trial result (M4, solo Opus, no agents): about 50 min of building, plus about 25 min of release CI.

### Waiting on the owner after 1.3.0

Not yet looked at on screen (screen captures stopped while the owner used the Mac): the menu-bar
player's window, the Up Next and History panels (drag to reorder), Settings ▸ Music ▸ Lyrics and Menu
Bar, the sleep timer's fade by ear, windows under 1,180 pt, VoiceOver and Full Keyboard Access in the
room. Trial result so far (M3, solo Opus, no agents): about 25 min of building plus the owner's pick
and the release, against about 8 h for M2; token use to be read from the usage page.

### M3: Now Playing room (size L) — shipped in 1.3.0 (2026-11-29); next: M4

- Scope (plan): full-window Now Playing room (the bar slides it up; ⌘L), synced lyrics (LRCLIB on by
  default, Plex lyrics a first try; Settings can turn lookups off and says what is sent), Up Next
  and History in the room, spectrum (still under Reduce Motion), menu-bar mini player, music sleep
  timer; Controls ▸ AirPlay left from the M1 HIG pass.
- Already there: kit `LRC`, `PlexServerClient.lyrics` (answers empty on the owner's server, M0),
  kit `SleepTimer` (used by films only), the room-light style, `MusicQueue` up next and history,
  `MusicEngine`'s graph for a tap. Missing: LRCLIB client and cache, every screen, the menu-bar item.
- M0 facts: LRCLIB `get` returns `syncedLyrics` / `plainLyrics` / `instrumental`, matched within
  about 2 s of duration, 404 on a miss, generic User-Agent; at most 5 lookups per live test run.
  Real lyrics never in logs, fixtures or public pictures.

### M4: client-side radio and similar-music playback (size M, doesn't need M3)

- Scope: Plex's stations rebuilt locally (Library, Deep Cuts, Time Travel, Random Album), artist /
  album / track radio, Mezzanine DJs, a path between two tracks, endless "keep playing similar"; the
  sidebar Radio row, station tiles on the Music root, Start Radio (⌃⌘R in the plan) in menus and
  item menus. Names are ours, not Plexamp's.
- Rules: **no Plex play queues** (station keys answer 404 to every GET; build everything from
  read-only calls: `sort=random`, `sort=ratingCount:asc`, year spans, `/nearest`, `/similar`,
  `computePath`); no server writes; never offer delete.
- Already there: `MusicQueue.continuesWithSimilar` / `needsMoreSimilar` and
  `append(contextTracks:)` (nothing calls the refill yet), `QueueContext.Kind.radio` and `.mix`,
  `PlexServerClient+Music` (`nearest`, `similar`, `computePath`, popular leaves, batched metadata).
  New: a pure, tested `RadioPlanner` in the kit (artist separation, history window, distance
  thresholds). Crossfade and leveling already work for any queue.

## 2026-11-29 — Music M5: organize (released in 1.5.0) + owner's two UX fixes

Owner's fixes first (commit 993e18e):
- Space pauses or resumes whatever music is loaded, on every page (films' too), wherever the pointer
  is; only with nothing loaded does it start the keyboard's or a click's choice, else the page's item
  (`MusicActions.space`, `View.onSpace` in MusicKeys.swift, a fallback on the split view). Hovering
  a card previews it and lets go on exit; Return and ⌘↩ act on the keyboard's selection only.
- Now Playing bar: inset seek track, 5 pt with a knob while the pointer is on the bar, a 24 pt seek
  strip with the time under the pointer (`-MusicBarHover <fraction>`).

M5 (solo Opus, no agents, sequential; in-thread `/impeccable` decision: reuse the film library's
Filter menu and chips rather than a new facet bar):
- Filters (6d3b6b6): `LibraryQuery` country, label, quality tier, plays; `LibraryIndex.musicFacets`;
  `MusicFilters`/`MusicFilterMenu`; `FilterChipRow` shared with film libraries.
- Album versions (9034854): `AlbumVersions` (TrackIdentity titles, per artist), Group Album Versions,
  the album page's Versions menu.
- Playlist editing (7b44aee): kit create/add/remove/move by `playlistItemID`; `PlaylistEditor`,
  Add to Playlist, New Playlist prompt, ⌫ / ⌥↑⌥↓ / drag / ⌘Z on the playlist page.
- Smart Mixes (12d5e61): music `SmartCondition`s, the sheet's mix mode, `SmartMixStore` (local),
  the Smart Mixes row on Playlists.
- Spotlight and Shortcuts (01fbd2b): artists and albums in Spotlight, `resolveItem` routing, Play Music / Start Radio / Play Whole Library Radio intents.

Checked: kit tests 468 pass (new: MusicFacetTests, AlbumVersionsTests, PlaylistEditTests,
SmartMixTests); captures of the bar on hover, filtered Albums (hi-res, never played), an album's
Versions, the Smart Mixes row and sheet (live song count); `-PlaylistEdits` dry run printed the
right move and remove; Spotlight wrote films, shows, artists and albums, and `-SpotlightClear` removed them.
HIG pass in-thread: removal of a Smart Mix made undoable; everything else reuses existing patterns.
Differs from the plan: playlists aren't in Spotlight (they aren't indexed); Smart Mixes live on the
Mac, not as Plex smart playlists.

## 2026-11-29 — Music M4: client-side radio (released in 1.4.0)

Built (solo Opus session, no agents): `/impeccable` round in-thread on an Operate surface (text
and wireframe, no sketches; direction "Dial" chosen by the session, open to the owner's redirect;
brief `.impeccable/surfaces/mezzanine-music-radio-swift.md`), then:
- Kit: `Music/Radio.swift`: `RadioStation` (library, deepCuts, years, randomAlbum, artist, album,
  track, drift, echo, path, continuation; rides in `QueueContext.station`, old saved queues load),
  `RadioPlanner` (weighted pick, artist spacing 4 and album spacing 6 both soft, 150-song history
  window, sonic distance cutoff, library and distance weights; batch 12, refill below 4),
  `MusicQueue.needsRadioRefill` / `radioRecent` / `continueAs`. `LibraryIndex+Radio`: light
  `RadioRow`s, year span, a year's songs, a random album, album track order, metadata by keys.
- App: `MusicRadio` (stations from the index; artist radio = the artist plus `/similar` and
  `/nearest` artists from the index; album radio = `/nearest` albums; track, Drift and "keep
  playing similar" = track `/nearest`; Bridge = `computePath`; no sonic answer falls back to the
  library near the last artist), `MusicSession` hooks (`refillHandler` after every queue change and
  track start, `appendToContext`, `continueQueue`, `replaceUpNext`), `RadioPage` (stations, DJs,
  Bridge), the Radio shelf on the root, `MusicSlice.radio`, Go ▸ Radio ⌃⌘O, Item ▸ Start Radio
  ⌥⇧⌘R, Controls ▸ Radio (Start Radio from This Song, Drift, Echo Up Next), context menus,
  Settings ▸ Music ▸ Keep playing similar music. End of Queue sleep now stops refills.
- API facts (GET, 2026-11-29): track `/nearest` answers tracks with `distance` (0.17–0.2 for the
  closest); album and artist `/nearest` answer albums and artists; artist `/similar` works, track
  `/similar` is 404; `computePath` answers ~11 tracks starting with the start song, no distance.

Checked: `swift test` 365 kit (20 new), 85 playback, 3 live-target; the app builds. Muted Debug
runs with play reporting off (`ACTION music timeline` only, nothing sent): Whole Library queued 12,
refilled 12 at 3 left after 8 skips, artists spaced; Seldom Played, Year by Year (1975), One Album
(a single, then the next album), artist radio (own songs and similar artists mixed), track radio
(13 from `/nearest`), Bridge (10 songs ending on the target) and "keep playing similar" after one
song (switched to Similar Music, then refilled 12). Window captures of the Radio page and the Music
root at 1440 × 900 (local). Found and fixed: the disabled Play Bridge was a faded lilac with
unreadable words (now raised and quiet); disabled DJ tiles dimmed their reason (now only the covers
dim); the Drift tile never showed its spinner.

Not checked: listening by ear across refills (gapless/crossfade into refilled songs), Echo on a
real queue, the Bridge song fields by keyboard, Full Keyboard Access and VoiceOver on the tiles, the
sidebar Radio row on screen (below the fold in the capture), windows under 900 pt, a library with no
sonic analysis (the fallback path ran only in code review). Known limits: Year by Year can repeat an
artist inside a small year (spacing is soft); similar-artist answers are cached per run, not per
server; radio uses the first music library.

## 2026-11-29 — Music M3: Now Playing room, lyrics, menu-bar player, sleep timer (released in 1.3.0)

Built (solo Opus session, no agents): `/impeccable` round in-thread (three sketches, the owner picked
"Lit screen"; brief `.impeccable/surfaces/mezzanine-music-nowplayingroom-swift.md`), then:
- Kit: `LRCLIBClient` (`get`, then `search` by title and artist with the closest length within 2 s;
  synced beats plain) and `LyricsFinder` (Plex lyric stream first, then LRCLIB; answers and misses
  cached on disk under Caches/Lyrics, misses retried after 14 days, failures never cached);
  `SpectrumAnalyzer` (Hann FFT, 32 log bands 40 Hz–16 kHz) and `SpectrumSmoother`; `SleepTimer`
  gains `.endOfQueue`. `MusicEngine.setSpectrumHandler` taps the node before the main mixer (shows
  the music at any volume), only while the room is open, and re-installs after a graph rebuild.
- App: `NowPlayingRoom` / `RoomColumn` / `RoomPanels` / `RoomData`, `MusicMenuBar` (MenuBarExtra),
  `MusicSession` room state, Up Next editing (move, remove, clear, play now, play again) and the
  music sleep timer (fades the engine volume, then pauses); Controls ▸ Sleep Timer, Now Playing ⌘L
  (now a toggle for the room), Lyrics ⌥⌘Y, Up Next ⌥⌘U, History; Settings ▸ Music ▸ Lyrics and
  Menu Bar. DEBUG: `-NowPlayingRoom YES`, `-RoomPanel lyrics|upNext|history`, `-SpectrumTrace YES`
  (prints `SPECTRUM max= mean=`), `-LyricsSource plex|lrclib|none`; logs `LYRICS <source> <timed|plain> <n> lines`
  (never the words).

Checked: `swift test` 345 kit (11 new), 85 playback, 3 live-target; the app builds; muted Debug
runs with play reporting off (`ACTION music timeline` only): the room opens over the library with
the toolbar hidden, the spectrum reads 0.5–0.8 peaks while playing, LRCLIB found timed lyrics for
the test song (3 lookups in all this session), the lyric line and the Lyrics panel follow the song,
Up Next lists the queue. Found and fixed in the run: the Controls menu's Sleep Timer read the music
session from the environment (menu commands have none: crash at launch); the bars used the cover's
top-left UltraBlur corner, which can be near black (#2a0405 on the test album), so they vanished:
they now use the two brightest corners lifted to lamp brightness.

Not checked (the owner was using the Mac, so screen captures stopped): the menu-bar player's
window (the item is in the menu bar and opens by script), the Up Next and History panels on screen,
drag to reorder, the sleep timer's fade by ear, Settings ▸ Music's new sections on screen, window
narrower than 1,180 pt, VoiceOver, Full Keyboard Access. Owner's call: the room keeps the window buttons.
SwiftUI hides the whole title-bar container (`NSTitlebarContainerView`) with the toolbar, buttons
included; while the room is open `WindowChrome(keepsWindowButtons:)` shows it again with only the
`NSToolbarView` inside hidden, re-applied after SwiftUI's update and by the 1 s watch (windowed only;
films still hide everything). Checked: buttons shown in the room, toolbar back after Esc, window size
unchanged.
Controls ▸ AirPlay is still missing (no public API opens the AirPlay picker from a menu); the room
and the bar carry the AirPlay button.

Known limits: the room's bare keys (Space, arrows, Y/Q/H, N, S, R) are fixed, each with a
rebindable Controls item; the room's lyric line follows the 250 ms position timer (a line can turn up
to a quarter second late); End of Song pauses 0.3 s before the end, so Play finishes the song;
"keep playing similar" (M4) is not yet stopped by End of Queue because nothing calls it yet.

Pace (trial vs M2): M3 build from 03:55 to about 04:20, one session, no agents, including the wait
for the owner's pick. Token use isn't visible from inside the session; read it from the usage page.

## 2026-11-29 — Music M2 (shipped in 1.2.0)

Built: two-deck crossfade planning and scheduling, per-sample leveling/fade render units, equalizer
with Hold to Compare, limiter switching, per-output Match source sample rate, pre-cache planning and
Music sound settings; Settings ▸ Music. The sound settings and debug controls are described in
`DESIGN.md`.

Checked: kit tests and new offline playback tests; the 10 opt-in live tests were run muted with rate
switching off. Debug app runs against the server with play reporting off; Settings tab captures; an
HIG review and an independent code review whose findings were fixed or shown not to be real.
After the fix pass: `swift test` 334 kit, 85 playback (live ones skipped) and 3 live-target tests;
the 12 opt-in live audio tests passed; the app builds; Equalizer Settings… opens on the equalizer.

Owner's call (2026-11-29): with the equalizer or crossfade on, a song someone is waiting for
always downloads whole first (`DownloadPlan.maxStartWait`); with both off, one expected to take over
1.5 s still streams.

Owner's call (2026-11-29, after trying 1.2.0): albums played in order **stay gapless** even with
crossfade on; no setting to change that. Checked in a muted app run with 6 s crossfade: album
neighbours joined gapless, a non-neighbour crossfaded, and an uncached first song waited for the
whole file (2.8 s) and played on the native path. To hear a crossfade: shuffle, or a mixed queue.

Found in the fix pass
- On the direct connection (port 32400) the Plex server cuts a running file transfer when another
  file's starts (`URLError -1005`). `TrackCache` now runs one transfer at a time with the awaited song
  first, retries it by resuming, holds background downloads while a song is fetched or streams and
  while video plays, and the film prewarm is skipped while music uses the server. Ten uncached first
  songs: 10 of 10 on the native path (ready in 1.0–3.6 s).
- Fixed: the output left at the wrong sample rate when a newer request overtook a switch;
  CoreAudio listeners piling up on each output change.

Not checked: any real sample-rate change (device rate was only read), switching output during
playback, listening by ear, a real video with the After a video choices, VoiceOver by ear, Full
Keyboard Access. (The new tests passed on the CI runner at release.)

Known problems: joins between decks with rate conversion can be a few milliseconds off; the
streaming path cannot apply a leveling gain above full volume; a switched sample rate is not restored
after a crash; repeat all with shuffle has no gapless or crossfade join at the wrap; on a slow
connection, with the equalizer or crossfade on, a song can load for a long time before it starts (the
wait has no limit); seeking while a song is still being fetched is ignored; the same one-transfer rule probably affects the film Up Next
prewarm and offline film downloads (not tested); not checked with a real video: the download cancel
and prewarm hold during film use.

Open, waiting on the owner:
- Music M2 on real hardware: Match source sample rate on the DAC and the receiver, listening to
  crossfades and the equalizer, changing output mid-song, After a video with a real film.
- API work, deferred by the owner: OpenSubtitles and Subdl keys (Find Subtitles skips those two
  sources until keys are entered in Settings); M10 Trakt (needs the owner's Trakt API app).
- First live run of Translate (on-device language download).
- Audio profiles on each output (2.1 speakers, AirPods, MacBook, HDMI receiver), as the owner
  watches.
- Cast's Connecting/Cancel and failure panels haven't been seen on the TV (only on the Mac).
- Whether the logo still goes missing in full screen (see the grey-band entry).

After Music (owner, 2026-11-16): the phone-as-remote spike (ROADMAP 3.7), then the roadmap order. The GitHub Pages website is up (2026-11-24);
donations wait for the Patreon page.

## 2026-11-28 — 1.1.0: Music (M1) released

Shipped: everything in the M1 entries below (commits 132b933 → 67763da, release 6ccd68f, tag
v1.1.0; CI published the DMG and the appcast). Also in: `docs/ROADMAP.md` gained the Music phase
(M0–M9 table, service kinds, safety rows, Not planned) and `PRODUCT.md` the Music section;
kit `CrossfadePlanner` (for M2: gapless inside an in-order album, ramp-aware fades otherwise) and
`TrackIdentity` (for M5: port of Crossfade's matcher) with tests. 270 kit tests.

Handoff for the next session
- Next: **M2 engine depth**: `CrossfadePlanner` into `MusicEngine`'s deck scheduling, auto
  leveling polish, EQ (+ Hold to Compare), Match source sample rate per output device, pre-cache
  tuning, EngineDeck fallback polish. `/impeccable` round first for the Settings ▸ Music surface.
- Left from the M1 HIG pass: Full Keyboard Access Tab walk; the compact bar below 900 pt wide;
  Controls ▸ AirPlay (M3, with the room); an app-level test for music key defaults (no app test
  target; DEBUG asserts in `MusicShortcuts.init` for now).
- Waiting on the owner: an Aurral per-user API key (the admin key can't call user routes) and the
  Tautulli key, both for later milestones (M7, M8); the sample-rate test on the owner's DAC and
  receiver (M2); owner testing of 1.1.0.
- Plex rules for Music stay: never create play queues; radio client-side; never offer delete;
  Debug runs with `-MezzanineNoActivity YES` (a real play counts once timelines run from the start
  past half).

## 2026-11-28 — Music M1 screens, built to Sleeve (shipped in 1.1.0)

Built
- Shell: music sections reach the sidebar (`commands.allSections` / `musicSections`; `commands.sections` stays video-only, so Surprise Me, Home, library pages, smart shelves, Spotlight and the Go digits are unchanged). A Music row opens the root; Artists, Albums, Songs and Playlists are `SidebarItem.musicSlice` (storage key `slice:albums:<key>`), clicked through `Sidebar.deferredSelection`. The library syncs music (counts in the sidebar). Radio has no row until M4.
- Screens in `Mezzanine/Music/`: root (cover wall + Plex's music rows), Albums and Artists grids (one page, sort in the toolbar and View ▸ Sort Music By), Songs table, Playlists grid (read-only), album, artist and playlist pages on a shared `SleevePage`, `NowPlayingBar`, `MusicActions` (play, shuffle, Play Next/Later, Go to Artist/Album, Shuffle All). Surprise Me on a Music page opens a random album.
- Kit: `PlexMetadata` decodes `composite`, `playlistType`, `smart`; `SessionStore.squareURL`; `RoomLight.Style.sleeve`.
- Search panel and Quick Open: Artists, Albums, Songs groups, Return opens, ⌘Return plays; Go To rows for Music and its pages.
- Keys and menus: see DESIGN.md ▸ Music. Contract: `.impeccable/surfaces/mezzanine-music-sleeve-swift.md`.

Differs from the sketch
- The bar is not a `.safeAreaInset` outside the NavigationStack: a stack draws a pushed page above anything outside it (verified on a pushed album and a title page), so each page carries the bar and only the top one shows it.
- No Lyrics button (M3) and no station tiles or Library Radio (M4). Clicking the bar opens the playing album (the room is M3).
- Appears On (albums by other artists) is not on the artist page; Formed is not in Plex data.
- Shuffle All plays 500 random songs (the queue is saved whole).

Checked
- `swift test` (163 tests) passes; the Debug build has no new warnings. Window captures of every screen at 1440 × 900 and 900 × 600 (local, gitignored `.impeccable/review/music-m1/captures/`); the bar on Home, a title page and a pushed album; real sidebar clicks on the Music rows survive (`sidebar-clicks.sh` with `-WindowSize`).

Not checked
- Keyboard-only run of every page, VoiceOver, Increase Contrast, the scrub gesture, AirPlay picking, a play of every codec from the new pages, Plex apps' Item-menu keys against the rebinding UI (none yet).
- HIG review (`apple:hig-reviewer`) of the milestone.

## 2026-11-28 — Music M1 review fixes (shipped in 1.1.0)

- Bar: the scrub layer no longer covers the bar (a 20 pt strip behind the controls; a real Next click lands), Reduce Transparency and Increase Contrast honoured, Previous/Next kept to 600 pt, restored queues show their length at once.
- Keys: Settings ▸ Shortcuts ▸ Music and the ⌘/ sheet list every `MusicKey` (a Form drops sections and rows whose ids repeat the player's, so ids are the titles); Skip Back/Forward 10 Seconds; Space pauses or resumes what plays; double-click plays a row; ← goes to the sidebar; Prev/Next ⌘←/⌘→ yield to text fields; Play Now / Play Shuffled; sort Ascending/Descending and clickable Songs headings; biography Show More/Less (button and View menu).
- Bugs: stale plays drop (generation token; Play Next/Later run in order and drop if a new play started); Surprise Me says "Nothing here" on Music; blank titles are "Untitled Song".
- Words and access: spoken durations, "Added to Play Next / Up Next", "Couldn't play this song" announced, no `isSelected` for hover focus, facts lines wrap between facts, `inkTertiary` 0.46 to 0.62 (see DESIGN.md).
- Not done: Controls ▸ AirPlay (M3); an app-level unit test for the key defaults (the app has no test target on disk; DEBUG asserts in `MusicShortcuts.init` check them against the fixed menu keys instead); Full Keyboard Access Tab walk not driven.

## 2026-11-28 — Music M1 design: the owner picked "Sleeve"

- Design round (three directions as HTML sketches, kept local and gitignored): A Lit Room (full room light,
  floating bar pill), B Ledger (thin wash, 32 pt ruled rows, docked strip), C Sleeve. **Owner's pick: C, as drawn.**
- Sleeve: album and artist pages keep a sticky 340 pt art column beside a scrolling track list; medium room light;
  the Music root leads with a 4 × 2 cover wall; the Now Playing bar is a docked panel (16 pt radius) that slides the
  Now Playing room up. Known cost: lists get half the width and squeeze in narrow windows (check at 900 × 600).
- Next: the surface contract and the M1 screens built to it (Sonnet), then the HIG review.

## 2026-11-28 — Music: plays count (timelines work without a play queue)

Found
- The earlier probe was misleading: the server does count music from `/:/timeline`, with no play queue, but it
  reports `playbackState: ignore` for a session that jumps (first report near the end, or only reports under 60 s).
  A session whose reports run up from the start (heartbeat ticks past 60 s) answers `progress`, and the first report
  past half the track answers `complete`: viewCount +1, lastViewedAt set, one history row, the session shows in
  `/status/sessions` (so Tautulli sees it) and leaves it on `stopped`. Further ticks and the stop add nothing
  (one row per session). `type=track|music`, `identifier`, `containerKey`, `playbackTime` make no difference;
  Plex Web sends `ratingKey, key, state, time, duration, playbackTime, playQueueItemID, hasMDE=1` and the
  `X-Plex-Session-Identifier` header. Seeking past half counts too (the server only looks at the position).
  "Store track progress" off only means no resume offset. No play queue was created, and none is needed.
- Bug fixed: `MusicSession.startTrack` reset `position` before capturing it, so the previous track was always stopped
  at 0 s. Debug run (`-MezzanineNoActivity YES`, two tracks, seek, next): `stopped time=100/172`.

Changed
- `PlexServerClient.timelineRequest` (testable seam; video shape unchanged and tested), music also sends `playbackTime`.
- DEBUG hooks `-MusicAutoplay <key[,key]>` (muted) `-MusicAutoSeek 70,100` `-MusicAutoNext YES` `-MusicAutoClose <s>`.
- End to end, real reports, muted, one short track: viewCount none to 1, one new history row, session visible while
  playing and gone after the stop. The probe track was unscrobbled and its probe history rows deleted afterwards.

## 2026-11-28 — Music M1 (parts 1–2): foundations and app integration (shipped in 1.1.0)

Built
- Kit: music model fields (moods, styles, formats, parent year/studio, counts, similar, popular tracks; stream
  samplingRate, gains, peaks, loudness, ramps, lyric `timed`/`provider`), `PlexServerClient+Music` (batched detail,
  audio playlists, `nearest`, `similar`, `computePath`, lyrics, history, `rate`; `reportTimeline` takes a `type`), index v4 with
  `external_id`, detail table and sorts, sync of artists/albums/tracks plus the detail pass, and `Music/` (queue,
  loudness plan and ramps, album type, quality captions, LRC, scrobble rules, route choice, `TrackCache`).
- Playback: `MusicEngine`, `EngineDeck`, `NowPlayingPublisher`. App: `MusicSession`, queue store, activity reporter,
  `MediaFocus`, a music `KeepAwake` mode, Controls menu and music keys, Lab rows. Details: ARCHITECTURE section 11.

Differs from the plan
- The first track is played from a complete cached file; there is no ranged early start yet (`TrackCache.head` and
  throughput estimates exist for the session to pick the engine deck). Cross-format joins are aligned to the engine
  clock, not sample-exact by construction. `MusicActivityReporter` sends `type=track`; the probe below says the server
  ignores timelines of both types. Part 2 reviewer fixes: a stale load no longer overwrites a newer one, and a
  track's reporter is no longer created twice (its heartbeat leaked).

Checked
- `swift test`: 159 tests in 39 suites (111 in 32 before); v4 migration on fixtures and on a copy of the Debug index
  (4,714 items, 0.29 s, integrity ok, FTS rebuilt, 14,020 external ids); `xcodebuild` succeeds, no new warnings.
- Lab, muted (engine volume 0, joins rendered offline with no device), Debug build with `-MezzanineNoActivity YES`:

  | row | route | play to first audio | seek error | join gap |
  | --- | --- | --- | --- | --- |
  | FLAC 16/44.1 | native | 34 ms | 0 | 0 frames (same deck) and 0 (cross deck, -3 dB follower) |
  | FLAC 24/96 | native | 7 ms | 0 | 0 frames |
  | MP3 | native | 20 ms | 0 | 0 frames |
  | AAC | native | 8–12 ms | 0 | 0 frames |
  | Vorbis | engine deck | 86–111 ms load | 0 | not gapless by design |
  | E-AC-3 5.1 | engine deck | 81–97 ms load | 0 | not gapless by design |
  | WMA | engine deck | 50–78 ms load | 0 | not gapless by design |

  Files came from the local cache (download time excluded). Native seek error is 0 by construction (positions are
  frames); bit-exact seek content was shown in M0, not re-run. Gap = offset of the next file's opening samples against
  where they belong in the rendered output.
- Write probes on one rarely played track (no name recorded): rating 6 set, read back 6, cleared (-1), read back none.
  Timelines (`playing`, `playing` at 95 %, `stopped`) with `type=music`, then `type=track`: the server answers
  `playbackState: ignore`, viewCount and lastViewedAt unchanged, no history row, so timelines from this client do not
  count a music play. `/:/scrobble` raised viewCount 0 to 1 and set lastViewedAt; `/:/unscrobble` restored both; the
  section's history gained no row.
- Reviewed: Now Playing claim/release, `-MezzanineNoActivity` coverage (timelines, stop, rating print `ACTION`), music
  KeepAwake (system sleep only), stale-answer guards.

Not checked
- No music UI yet. Not done: real audible playback, media keys after a film, `pmset` assertions,
  device or sample-rate changes, cold first-track download over a slow link, VBR MP3 seeks, Vorbis/engine-deck seek
  accuracy, play counts through a path the server accepts (probably needs `playQueueItemID`/`containerKey` as Plexamp
  sends; scrobble works), Tautulli and Aurral.

## 2026-11-28 — Music M0: spikes (no feature code; nothing shipped)

- Engine: option B (AVAudioEngine, two decks, whole files from a local cache) passes. `AVAudioFile` reads raw
  FLAC bit-identical to ffmpeg and seeks bit-exact (16/44, 24/48, 24/96, 24/192); the AetherEngine refusal is
  an AVPlayer limit. Back-to-back `scheduleFile` joins have zero gap for FLAC, MP3 and AAC (offline render, the
  decoder trims encoder delay/padding itself). `play(at:)` with a sample time starts the second deck exactly.
  Vorbis opens but seeks 896 frames off, WMA does not open, E-AC-3 5.1 opens: those stay on AetherEngine.
- A 31 MB FLAC is ready in 0.75 to 0.86 s on the LAN (p90 about 0.86 s); 33 to 49 MB takes 1.2 to 1.3 s, a 192 kHz
  file 2 s: the first track of a session needs a ranged start or the AetherEngine deck. Plex's `Part.size` for MP3
  is larger than the bytes served (about 0.6 MB): never use it as an integrity check.
- Lyrics: `GET /library/streams/<id>.lrc|.txt` is the call (JSON `Lyrics.Line[]`), but on the owner's server every
  lyric stream (19 % of tracks have one, 14 % timed) answers an empty `Lyrics`: Plex's lyrics service serves
  nothing right now (forum reports say the same). LRCLIB is therefore the main synced source, Plex lyrics a
  cheap first attempt. LRCLIB `get` returns `syncedLyrics` (`[mm:ss.xx]`), `plainLyrics`, `instrumental`,
  `duration`, `lyricsfile` (YAML with line end times); a record is matched within about 2 s of the asked
  duration; a miss is 404 `{message, name:"TrackNotFound", statusCode}`; no rate-limit headers.
- Stations (Library, Deep Cuts, Time Travel, Random Album, artist radio) are smart playlists that can only be
  played through `POST /playQueues`; every GET on a station key is 404. Radio can run client-side with no server
  write: `sort=random`, `sort=ratingCount:asc`, year spans, `/nearest`, `/similar`, `computePath` (all GET).
- Library facts for the plan (the owner's Music section): 819 albums / 507 artists / 3,341 tracks, one pass of
  batched detail (34 calls) takes 12 s. FLAC 16-bit 44.1 kHz 1,462; FLAC 24-bit 1,372 (826 tracks hi-res, up to
  192 kHz); MP3 867; Vorbis 95; AAC 56; E-AC-3 24; WMA 11; no ALAC. Loudness ramps on 99 %; MusicBrainz ids on
  92 % of tracks, 85 % of albums, 96 % of artists. Album type = Format (Album 587, Single 127, EP 26) plus
  Subformat on 96 (Soundtrack, Compilation, Remix, Live). Mood on 67 % of albums, Style 61 %, Genre has 369
  distinct values (needs folding). Mood/Style/Format only arrive with detail, never in listings.
- History (`/status/sessions/history/all?librarySectionID=…`) lists all accounts in one answer (1,959 music rows,
  10 accounts); Tautulli holds more (2,406 music rows). Audio playlists: 12 (7 regular, 5 smart), nothing marks
  Aurral-synced ones. Plex's own Last.fm scrobbling: no sign of it (account and server); the owner checks the
  Plexamp toggle once. Plex Web uses `/library/streams/<id>/levels` for waveforms (not probed).
- Aurral: owner's install is 3.0.0 (API contract 2); the repo is at 3.1.0, whose notes say 3.0.x loses its
  metadata server on 2026-11-30 (search and uncached pages break): update first. Map: open health/bootstrap,
  `X-Api-Key` (admin key = user id -1, fails user-scoped routes; use a per-user key) or session Bearer, discovery
  `/api/discover`, search `/api/search` + `/search/unified`, MBID artist/release-group detail, 30 s Deezer
  previews, album request `POST /api/library/albums/request` (not called), status `/library/downloads/status`,
  `/requests/page`, Subsonic `/rest` with `apiKey`. Errors are `{error, message?, code?}`.
- Tautulli: `get_history(media_type=track)`, `get_home_stats(stat_id=top_music|popular_music)`,
  `get_plays_by_date|dayofweek|hourofday` (series "Music"), `get_library_watch_time_stats`,
  `get_library_user_stats`, `get_user_watch_time_stats`; `X-Api-Key` header.
- Checked: all Plex reads above (GET only), offline AVFoundation spikes (no audio output, no device or rate
  changes), the Aurral repo read without running it, one unauthenticated health GET, Tautulli and LRCLIB docs,
  5 LRCLIB lookups of public songs. Test files and lyric text were deleted.
- Not checked: sample-rate switching on real outputs, mixed-rate joins, MP3 without a seek table, writes (play
  counts via timeline/scrobble, ratings, play queues: probes written for the owner to approve with a named
  test item), a live call to Aurral or Tautulli (keys needed: `AURRAL_URL`, `AURRAL_API_KEY` (per-user),
  `TAUTULLI_URL`, `TAUTULLI_API_KEY` in `.mezzanine-live.env`).
- Owner's decisions after M0: LRCLIB lyrics on by default (Settings can turn it off; it sends title, artist,
  album and length to lrclib.net); radio runs client-side with no server writes, so Mezzanine never creates
  Plex play queues (the station probe is dropped). Development runs on Sonnet agents.

## 2026-11-27 — 1.0.3: sidebar clicks crashed on macOS 27.2

- After macOS 27.2.1 every click on a sidebar row quit the app (NSToolbarItemViewer threw during
  toolbar layout: a nil positioning constraint, or a NaN min/max size). The click changed the page,
  and with it every toolbar item, inside the outline view's mouse handling. The sidebar's selection
  now reaches the page on the next main-queue turn (`Sidebar.deferredSelection`).
- Only a real click in the key window reproduced it: selection set from code, the Go menu, keys, and
  every click in a shell-launched (never key) Debug window survived. `Scripts/sidebar-clicks.sh` is the
  regression check (crashes without the fix, survives with it).

## 2026-11-24 — 1.0.2: new app icon, The balcony

- The old icon (lavender ground, glass stack, play sign) didn't belong to the graphite room the app and
  the website share. Four directions drawn and rendered with `ictool`; the owner picked The balcony.
- Drawn by `Scripts/make-icon.py`, reviewed in Affinity (fixed there: the screen's lower corners showed
  above the rail), glass tuned in Icon Composer (rail: blur, refraction, translucency 45 %). Checked in
  all six styles, both design generations, 16 to 512 px, and as macOS 26 draws the built app.

## 2026-11-24 — Website and demo library

- `site/` at ahamedzoha.github.io/mezzanine ("One evening", Persuade, Bias Light): one page told by the
  clock, a changelog and a 404; no JavaScript needed, no cookies, nothing from third parties.
- The owner's user Pages repo had an expired custom domain, which every project page redirected to;
  removed.
- `Scripts/demo`: a stand-in server for pictures (Blender's open films). Wikimedia Commons refused
  automated downloads (429), so files come from download.blender.org and studio.blender.org.
- All public pictures were replaced: no studio artwork, no real server behind them.
- App: Up Next shows a film's backdrop instead of cropping its poster (1.0.2).
- Donations: GitHub Sponsors can't pay out to the owner's country; Patreon instead. Parked by
  the owner (2026-11-24) until the page is published; then `sponsors: true` and `.github/FUNDING.yml`.

## 2026-11-24 — 1.0.1: no get-task-allow in Release

- Published builds carried `com.apple.security.get-task-allow`: Xcode adds it for Apple Development
  signing, so any process of the same user could attach and read memory, the Plex token included.
  Release now sets `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO`; Debug keeps it for the debugger.
- `Scripts/sign-sparkle.sh` (local installs, `--local` releases and CI) fails if the app or a Sparkle
  helper carries it; it refuses 1.0.0.
- Checked: the entitlements differ by that key only, the designated requirement is the same (Keychain
  access and updates are unaffected), a copy under a test bundle id launches, and lldb can't attach.

## 2026-11-24 — 1.0.0: queue, watchlist, Spotlight, Shortcuts (built as 0.6)

- Spike (GET only): `discover.provider.plex.tv/library/sections/watchlist/all` pages and answers
  `plex://` guids that match the server's. The index keeps guids (migration v3, filled from the JSON
  already stored: 150 ms on a copy of the owner's index; every film and show matched).
- Built: `PlayQueue`, `PlexDiscover` (kit, tested); `QueueStore`, `WatchlistStore`, `SpotlightIndex`,
  `AppShortcuts` (app). The queue is local, per server and profile. Spotlight holds one profile's
  345 titles, rewritten only when something changed; Debug builds leave it alone.
- Differs from the plan: the Watchlist shelf holds only titles on this server (the page has them
  all); Spotlight has no posters.
- HIG review applied: Spotlight drops the other profile's titles first and writes one at a time; the
  queue plays at a title's end even while its head is being looked up, with Up Next autoplay off, and
  offline from downloads; watchlist changes are laid over Plex's list until it answers; Shuffle keeps
  the old queue until it plays; Shortcuts ids carry the server and profile.
- Not changed: casting doesn't ask Still Watching before the next title (it never did).
- Checked on screen (Debug, muted, owner's OK): watchlist page and row, the bookmark button, the
  activity popover on a title page, the queue page, and a film's end autoplaying the queue's head.
  Spotlight: 345 titles written once, nothing on the second run, then cleared. Fixed from it: pushed
  pages had no Surprise Me or Activity (since 0.4), a short queue left empty space, `-spotlight NO`.
- A film played to its end in a test marks itself watched in the Debug index only; the server wasn't
  touched (checked: Cars unwatched, 190 unwatched films, no play history).
- Fixed: every film shrank the window to its minimum height. The toolbar hid inside the player's
  opening animation, and SwiftUI animated the window's size with it, 20 pt lost per frame. The
  toolbar now changes in a transaction without animation (`filmOwnsToolbar` in `AppShell`).
- README rewritten with the full feature list; new screenshots from `Scripts/screenshots/all.sh`.
- Not yet: opening a Spotlight result, Siri and Shortcuts, menus by pointer, offline, VoiceOver.
- Watchlist add and remove: sent once each through `PlexDiscover` on a title the owner named. Plex took
  both, the list showed it first in between and was identical after.

## 2026-11-24 — 0.5.0: player comforts and diagnostics

- Spike: choosing a subtitle track, seeking and turning it off never rebuilds the session (native
  and software routes, silent test files). The software route reads a track's lines from where it
  was chosen, so `MezzaninePlayer.goBack(_:withSubtitle:)` chooses it again half a second after the
  seek. First line on screen: 0.54 s native, 0.64 s software.
- Built: `SleepTimer`, `TimeEntry`, `CatchUp`, `Redactor` (kit, tested); `SleepControl`, `GoToTimeField`,
  `Diagnostics`, `AppLog` (app). The fade is the player's own volume (no shaping change).
- HIG review applied: casting turns the timer off, Keep Watching on the mini player, no film
  suggestions at a timed end, the fade holds through seeks and comes back over a second, the time
  field gives the keys back, the save panel isn't modal.
- Checked on screen (Debug, muted): the sleep page and card, fade to pause (the screen is let go and
  the level returns), Return keeps watching, Go to Time (typed, past the end, Return, Esc, then
  Space), Ends at, What did they say (on and off again), a real report (nothing identifying in it).
- Not checked: the fade by ear, the mini player's card, end of episode, casting, the save panel,
  VoiceOver; a MetricKit payload has never arrived.
- Seen: first frames took 4 to 7 s in these runs (0.5 s the same morning). The Mac's route to the
  server's LAN address went through a VPN interface (utun5); not looked into.
- Bitmap subtitles (PGS here) were scaled to a fifth of the picture's height, wherever the disc put
  them. `BitmapSubtitle.rect` (kit, tested) places them as the disc drew them: canvas across the coded
  frame, centred, onto the picture as shown; kept whole on screen. Checked offscreen with the owner's
  film and the real player (window, full screen, mini); not yet in the app's window.

## 2026-11-24 — 0.4.0: sidebar, top bar, card actions

Plan for 0.4 to 0.6: `~/.claude/plans/immutable-crunching-aho-of-578ae7c0-c3a6-4148-b2ee-a5d1cf805ade.md`
(owner-approved: "Watching + map" sidebar, "useful controls" top bar, three releases).

- Built: `Sidebar`, `PinnedStore`, `ShellToolbar`, `TitlesPage` (collections, pinned pages),
  `TitleActions` (card menus, Item menu, W), recent searches, Home's kind switch and facts.
  `LibraryIndex.count(_:)` shares its WHERE with `items`; `LibrarySync.refresh` re-reads a title
  after a mark (the incremental sync misses unwatched marks).
- Differs from the plan: the sidebar asks `/hubs/continueWatching/items` itself rather than sharing
  Home's hub; both lay the same stops and removals over Plex's answer.
- Found on the way: In Progress never matched shows; ⌘Return on a title page played the page under it.
- Checked on screen (Debug, owner's OK): Home, slices, collections, the activity popover, the
  sidebar's arrow keys (a printed selection after each key), 900 × 600, full screen in and out
  (muted). Fixed from it: rows showed through the server line, a slice whose library was closed
  had no row, a Play disc on collections, a doubled Unwatched chip, clipped popover text. The Debug
  index dropped Courses on connect (0.3.4); no duplicate-geometry faults logged.
- Not checked: the pointer (Continue's Play disc, pin drag), VoiceOver, larger text, Increase
  Contrast, offline, volume above 100 % by ear, the version in Plex's dashboard.
- Remove from Continue Watching: sent once through `PlexServerClient` on a title the owner named.
  Plex accepted it, the row and Home's hub lost only that title, and its resume point, watch count
  and history didn't change.

## 2026-11-24 — Fixes from field diagnostics (shipped in 0.4.0)

Found by reading the Mac's reports and the unified log (AetherEngine logs there in Release, subsystem
`de.superuser404.AetherEngine`) after a few days' use. No crash report since 0.3.3.

- Volume above 100 %: the boost sits in the engine's shaping, and each change rebuilds the session.
  The owner's 110, 120, 130 % and back rebuilt it six times; the film advanced 2 s in 8.5 s. Boost is
  now built in steps of √2 in gain (`VolumeLevel.builtInBoostDB`), the player's own volume takes
  back the rest, and shaping changes settle for 0.4 s first (the dialogue slider too). The cost: the
  limiter can work up to 3 dB harder than the level needs until the next load. Same key presses on a
  silent test file, real `MezzaninePlayer`, no window: six rebuilds before, one after; loudness exact.
- Disk writes: macOS reported 2.1 GB written in 10.6 h. Every sync loaded and sorted all episodes
  to count them (14.8 MB spilled to disk each time on the owner's index); `LibraryIndex.count(section:kinds:)`
  writes nothing.
- A library removed from Plex stayed in the index (924 Courses titles in search and smart shelves).
  Connecting now drops sections missing from a successful, non-empty list.
- Plex was told version 0.1.0; `PlexIdentity` now reads the app's own.
- Checked later in the Debug app, except the volume by ear and the version at the server. The duplicate
  `matchedGeometryEffect` source in Continue Watching is fixed in 0.4.

## 2026-11-16 — Screen dimmed during playback (0.3.2)

- Owner: the display dimmed and slept mid-film without a key press. AetherEngine sets
  `preventsDisplaySleepDuringVideoPlayback` only on its software renderer; on the native AVPlayer
  route (most files) nothing asked macOS to stay awake, and Mezzanine didn't either. `KeepAwake`
  now holds a `ProcessInfo` activity (`.idleDisplaySleepDisabled`, `.userInitiated`) while a video
  plays in the player or the mini player, loading and seeking included (letting go during a
  rebuffer after a long idle stretch would blank the screen at once); released on pause, close and
  casting. Verified with `pmset -g assertions`: PreventUserIdleDisplaySleep and
  PreventUserIdleSystemSleep while playing, none paused or closed.

## 2026-11-16 — Phone remote parked

- After 0.3.1's plex.tv registration (verified: plex.tv lists Mezzanine as a player with its LAN
  address, like the iPhone's own entry), the iPhone's cast sheet still showed only the Google TV.
  Checks: a logger on the Companion port saw no request from the Plex app (Safari on the phone did
  reach it, so the network is fine); the Debug build logged no GDM search from the phone (only the
  server's); no Plex Bonjour services exist on the LAN. The 2025 Plex mobile apps dropped casting
  to Plex players (Plex forum reports). Owner: skip the remote for now (ROADMAP 3.7). Remote control
  is now off by default (next release); the plex.tv device "Mezzanine" stays in the owner's
  Authorized Devices until removed there.

## 2026-11-16 — Phone as a remote: Plex Companion (0.3.0)

- Owner asked for the remote spike first (ROADMAP 3.7). Research (plex-mpv-shim, Music Assistant's
  Plex Connect, the Plex wiki): players advertise over GDM (UDP 32412, 239.0.0.250; HELLO/BYE to
  32413) and serve `/resources`, `/player/playback/*` and `/player/timeline/*` over HTTP; controllers
  send commands directly to the player and get timelines POSTed to their `/:/timeline`.
- Built `MezzanineKit/Companion/` (GDM over BSD sockets: NWConnectionGroup would need the multicast
  entitlement; a minimal HTTP/1.1 server on NWListener; the protocol actor with subscribers and
  timelines; 7 unit tests) and `RemoteControl` in the app (commands to the player and coordinator,
  which gained a start time for "play from"). Settings ▸ Playback switch, on by default.
- Verified: GDM replies; the PMS searches every few seconds and lists "<the Mac's name> (Debug)"
  at `/clients` (port 32500); `Scripts/companion-check.py` (a scripted controller) played The Wild
  Robot from 10:00, paused, seeked to 20:00, resumed, polled and stopped, with 26 timelines in the
  right states and command ids.
- From the iPhone (on the 2.4 GHz network): "No devices found" was Pi-hole blocking
  `config.claspws.tv` (allowlisted with the owner's OK); then the cast sheet listed only the Google
  TV: the Plex mobile apps list players from plex.tv's device list (the iPhone's own entry has
  `provides=…player,pubsub-player` and its LAN address), never from GDM. Silently linking a player
  with the account token was refused by the safety check (it would authorize a device without the
  owner), so 0.3.1 asks: Settings ▸ Playback ▸ Show in Plex Apps… opens Plex's approval page; once
  approved, every launch publishes the LAN address (`CompanionRegistration`).

## 2026-11-16 — Public repository

- Owner asked to make the repo public with screenshots (profile name blurred) and releases.
- Audit of all 66 commits: no secrets (the one access token in a fixture was always redacted).
  Personal details were there: design-review captures showing real profiles and the server, and
  the home public IP, LAN IP, plex.direct id, machine id, server name and domain in fixtures and
  docs. Owner chose to keep the history but scrub it: `git filter-repo` dropped
  `.impeccable/review/` from every commit and replaced those strings with neutral values
  (TEST-NET IP, `plex.example.com`, "Example Plex Server"), commit messages included; tags
  re-pointed; force-pushed. A bundle of the old history is kept privately on the owner's Mac.
- Owner-specific notes (server, homelab, casting TV) live in the gitignored `CLAUDE.local.md`;
  review captures stay local (gitignored); `Scripts/plex.sh` reads `PLEX_SERVER` from the env file.
- Added: README with framed screenshots (`Scripts/screenshots/`: capture, then frame with the
  profile row blurred), MIT LICENSE (owner's pick, as Playbill), THIRD-PARTY-NOTICES, CONTRIBUTING,
  SECURITY, issue templates, CI on push/PR (free once public), GitHub Releases on this repo for
  every version (`Scripts/github-release.sh`; backfilled 0.2.0–0.2.3). The Sparkle feed stays in
  `mezzanine-releases`.

## 2026-11-16 — Continue Watching kept the finished episode (0.2.3)

- Owner: after True Detective E1 ended and E2 autoplayed, closing the player left E1 in Continue
  Watching until a restart. The server was right (Plex DB: E1 scrobbled 12:18:32, E2 stopped at
  7:06 at 12:21:12) and Home did reload after the close (logged), but every poster row used
  `.id(column)` for ScrollViewReader, which overrode the item key: when a reload reordered the
  row, the old cards stayed on screen (the hero, read straight from the model, was already right).
  Rows now keep the item key and scroll by it (Home shelves, the three library layouts, Courses).
- Hardening: Home lays the last two minutes of local stops over Plex's continue rows
  (`ContinueWatching`, unit-tested) and reads Plex again six seconds after a stop, in case Plex
  answers before it has processed the last report; the episode that ends before Up Next is now
  recorded in the index when the next one starts (it was only recorded on close), with an ended
  item counted at its full length.
- Verified in a Debug run (no activity sent): Rick and Morty S1E2 ended, S1E3 autoplayed, close:
  the row leads with S1E3 and S1E2 is gone; keyboard focus still scrolls the row.

## 2026-11-15 (night, late) — auto-updates, installer, release CI

- Sparkle 2.10.1 (Release builds only): feed and DMGs in the public `ahamedzoha/mezzanine-releases`
  repo (owner's pick; the source stays private), EdDSA key in the login Keychain (account
  `mezzanine`, separate from another project's key found there). Sandbox set-up: installer
  launcher service, mach-lookup exceptions, Sparkle's helpers re-signed with our identity.
  Downloads in the background and installs on quit by default; an update alert never shows over a
  film (gentle reminders defer it until the film closes, mini player included). Mezzanine ▸ Check
  for Updates…, Settings ▸ Updates. HIG review: fixes applied (switches follow Sparkle's state,
  wording, Check Now with progress, icon).
- DMG: dmgbuild (pinned with hashes), light wall with the lilac lamp glow and arrow; Finder draws
  labels dark over a background picture, so a graphite wall was unreadable (tried).
- CI (owner's pick: tags and manual only, Mac minutes bill 10×): `Release` workflow on GitHub's
  `xcode-27` image with Xcode 27.2: kit tests, build (build number = commit count), sign, DMG,
  Sparkle signature, staged to the public repo through a write deploy key scoped to it; the public
  repo's Publish workflow makes the Release and appcast and resets its history. Secrets: the Apple
  Development identity as .p12 (expires 2027-08-27), the Sparkle key, the deploy key.
- No Developer ID certificate, so no notarization: first install needs Open Anyway once (README in
  the releases repo); updates install without it.
- Verified end to end: 0.2.0 shipped with `--local` (26 MB DMG; CI on its tag saw it published
  and stopped), installed from the DMG; 0.2.1 shipped through CI (green in ~6 min: kit tests,
  build, signing, DMG, publish; the first try failed only at publish because the runner's
  unauthenticated GitHub meta call was rate-limited, now the host key is pinned). The installed
  0.2.0 found 0.2.1 (release notes rendered in dark mode), installed it and relaunched: 0.2.1
  (59), signature valid, no quarantine, still signed in, no Keychain prompt.

## 2026-11-15 (last) — full-screen grey band, icon cache

- Owner's report: in full screen a grey bar sometimes stayed at the top after the menu bar slid
  in and out, and the title logo went missing after a few full-screen/window switches; switching
  Spaces fixed both. The bar in the screenshot is exactly 52 pt of #1C1C1C: the toolbar's strip,
  shown again and pinned, over the top of the film where the logo sits. Traces showed SwiftUI
  re-showing the toolbar on its own while the film owns the window, and AppKit silently dropping
  the auto-hide-toolbar option. The chrome was re-applied only on a few notifications (a Space
  switch is one). Now, in full screen, `WindowChrome` re-applies whenever the toolbar's visibility
  changes (KVO), the strip window moves, resizes or is replaced, the title bar loses its
  transparency, and on a 1 s check. Not in a window: hiding the toolbar there resizes the window
  by 20 pt (tried, reverted). The exact trigger didn't reproduce in scripted runs (real
  pointer reveals, toggles, page switches behind the player); forced drift recovers within a
  check, with no re-apply loops. Owner to confirm the logo stays.
- Icon cache: three stale build copies were registered with Launch Services; unregistered,
  re-registered the installed app, cleared the user and system icon caches.

## 2026-11-15 (late) — HIG review fixes: Google Cast, mini player, notifications

- Cast: the button's menu is now a "Play On" picker (This Mac + each TV, current one checked;
  "Looking for TVs…" names the Local Network permission), mirrored in Playback ▸ Play On.
  Connecting shows Cancel; a failure offers Resume on This Mac and Try Again (Try Again reuses
  the remembered stream choice). The position line seeks on click and is adjustable for
  VoiceOver; state changes are announced; the key hint follows rebinding; keys the TV can't
  take say so. Seek and volume are clamped; a load replaced by another is cancelled.
- Mini player: VoiceOver sees one button with the title, state and time, plus Expand/Play/Close
  actions; buttons stay reachable while hidden; ↑/↓ volume works on the tile; the end of a film
  is announced. (The tile's body was split: the long chain timed out the type checker.)
- Notifications: alerts only (no sound); the delegate is set at launch so a click that launched
  the app opens the show; a click while a film owns the window waits until it closes; while
  watching they go to Notification Centre without a banner; more than six shows → five and a
  summary; the checked mark waits while the prompt is unanswered; Settings re-reads the status
  when the app comes forward and offers Allow Notifications… before the first answer.
- Checked: build, kit tests (64), mini tile capture, test banner (Archer S14 E9 with poster).
  No TV cast in this round.

## 2026-11-15 (night) — search panel, owner's bug reports

- Search: results for an earlier keystroke could land last and replace the newer ones ("south"
  showed "so" matches: course "solutions"). Every search now drops its answer when a newer one
  started. Live: "south" → South Park first.
- Search panel (owner asked for Trove's): typing opens a panel under the toolbar field over the
  page (titles, people chips, episodes, See all), ↑↓ ↩ ⌘↩ esc; See all opens the old grid.
- Season chips: picking a season while another loaded could show the other's episodes under the
  wrong chip (Archer: Season 4 highlighted over Season 5's list). Fixed the same way; watched
  episodes now wear the ✓ badge and "Watched".
- Courses: clicking rows while a folder loaded stacked siblings into the path and mixed lists.
  A click now opens from the list on screen; stale loads are dropped; each folder is its own list.
- Search panel didn't show on title pages (a NavigationStack draws pushed pages over overlays on
  the stack; Quick Open had the same bug). Both now hang on the top page; verified with captures
  on a title page, a library page and Home. Ranking: titles starting with the text, then a word
  of the title, then the rest; lessons (personal-media libraries) after films and shows.
- Google Cast (no SDK on macOS: Bonjour discovery, Cast v2 over TLS with a hand-written protobuf
  codec, Default Media Receiver, Plex HLS with a transient token). Live on the owner's
  "Family room TV" (SmartTV 4K): H.264 stereo film played from 10:01 and came back to the Mac;
  Severance (HEVC Main 10, AAC 5.1) failed as copied, so a TV that refuses the file's own
  streams gets H.264 + stereo AAC (remembered per TV), which played. Bugs found and fixed in
  testing: browser parameters, a transcode stop cancelled with its task, resume point after a
  failed cast, position between the TV's reports, stale media statuses, quitting while casting.
- New-episode notifications (owner OK'd the prompt): after each library sync, shows being
  watched (an episode seen in the past year) that gained unwatched episodes get one notification
  with the poster; click opens the show. Settings ▸ Playback ▸ New episodes. Debug test posted
  (Archer S14 E9) after the prompt was allowed.
- Mini player (owner's pick: corner of the window): ⌥M shrinks the film into a 340 pt tile while
  browsing; click or ⌥M grows it back. Verified with captures (shrink, browse, expand).
- Picture size: Fit / Fill / Zoom (Z, ⋯ ▸ Picture, Playback ▸ Picture Size), kept per film or show.
- Faster starts: a title page warms its Play target's file half a second after opening (Home
  warms a poster that keeps focus 0.7 s); home network only, 8 MB each, never for downloads.
  First frame after load: cold 0.8–1.4 s, warmed 0.20–0.22 s (Nobody, Parasite).
- Stability sweep: scripted walkthrough of 13 pages with captures (Home, each library layout,
  Courses folders, title pages and seasons, search and ⌘K on title pages, Downloads, Settings,
  the player panel): all render right. A read-only audit found 24 more places where an older,
  slower answer could land last; all fixed: play requests (a request counter), profile and
  server switches (a connect counter; the account changes with its client), library grids,
  library sync (one pass at a time), Home shelves, episode refreshes, Up Next, suggestions,
  scrub previews per title, Find Subtitles after a title change, artwork kind, downloads
  (ordered manifest writes, profile captured, no orphaned extras, pause vs resume), generated
  subtitles' save timer and listener handle, translations per language pair, the key check,
  folder errors, the onboarding wall, shared image fetches.
- Mark as Watched on a title page waited for a full library re-read before the screen changed
  (the mark reached Plex at once; the owner clicked twice, so one episode shows 2 views). The
  row, its ✓ and the season ticks now change instantly; the library catches up in the background.
- Profiles: avatars never loaded (the image session refused plex.tv's redirect to gravatar).
  Token-free image requests may now follow https redirects; the token still never leaves the
  server's host. Avatars show in the sidebar and beside every profile in the menus.

## 2026-11-15 (evening) — M13 finish: performance pass, full HIG sweep, architecture doc

- Performance (optimized build, LAN, `-MezzanineNoActivity`):
  - Launch: app ready at 0.4 s; Home shelves loaded at 2.5 s (network hubs). Home loaded three
    times at launch (server, index, sync each changed its task id): now debounced into one reload.
  - Idle Home: 0.3 % CPU, energy impact 0.4.
  - Playback, 1080p HEVC with AAC 5.1 (bridged, shaped): 6.5 % of one core, energy impact ~8.
    With Generate from Speech on: 7.5 %, ~9.4.
  - Up Next into the next episode: 33 ms to load, first frame 471 ms later (prewarm works; S6 met).
  - Cold first frame of a new title varies 2.3–4.7 s after load (worth a look at the engine's
    probe/bridge start; open).
  - Bug found: ⌥G pressed while a title loads was dropped. Now it starts when the title is on screen.
- Full HIG sweep (Needs Work) applied:
  - Player menu keys (bare letters) only live while a film plays in the key window: typing in
    Settings or a sheet never pauses or mutes. Closing the window stops the film.
  - Playback menu always visible (dimmed without a film), grouped: Audio and Subtitles ▸, Sound ▸.
  - The section open at quit comes back at launch (not title pages or the player).
  - OpenSubtitles/Subdl sheets: keys trimmed, half an account can't be saved, Remove Key, the key
    field focused.
  - Shortcuts: Restore Defaults asks first; window resizable and not reopened at launch; the
    reference lists Downloads, Play and window keys and the Full Keyboard Access note.
  - Find Subtitles: clicks right after a re-sort are ignored, two-line release names, other rows
    locked while one loads, "every source is turned off" message.
  - Increase Contrast: the focused card gains a 2 pt ink outline.
  - Settings: why Sound adjustments are off for receivers and AirPods, Night mode two-line label,
    the skip key named from its binding, friendly connection names, "None" not "—", a progress
    spinner for Read Library Again, taller minimum window; menu titles without key hints;
    View ▸ Show/Hide Details tracks its state.
- `docs/ARCHITECTURE.md` written (module map, data flow, playback, persistence, gotchas, and
  where the code differs from the plan).
- Still open: S3 audio on each output (needs the owner at each device); Translate's first live
  run; OpenSubtitles/Subdl keys; new-episode notifications (needs the owner's OK); not built:
  mini player / pop-out, aspect and zoom, Google Cast, Trakt (needs the owner's API app).

## 2026-11-15 (afternoon) — M12 on-device subtitles, new app icon

- App icon replaced by the owner's pick: stacked glass slabs with a standing play triangle
  (hand-built from a Gemini reference; `Scripts/make-icon.py` writes the Icon Composer document).
- M12, owner's choices: translation replaces the line; generating starts only when asked; Match
  Timing is a row under Timing. All in ⋯ ▸ Subtitles, Playback menu toggles, ⌥G / ⌥T / ⌥H.
- Generate from Speech: AetherEngine's audio tap (centre channel, ~10 s ahead) into
  SpeechAnalyzer; lines built like a subtitler's (two rows, ~6 s, sentence and pause breaks) and
  kept per title (`generated.srt`), back on screen next time; carries to the next episode.
- Live on Severance S1E2 (no play history): continuous for 90 s, 27 lines, starts within ~0.3 s
  of the official SRT once word starts were tightened (raw recognizer starts absorb the pause
  before a word: up to 1 s early).
- Match Timing to Speech: words matched against the subtitle (any language falls back to speech
  spans). Live: Timing +3.0 s → −0.1 s after 6 lines (~23 s of dialogue). Bug found and fixed in
  testing: a seek now restarts the listening window.
- Translate: `.translationTask` on the stage, lines translated 90 s ahead, swapped in when ready.
  Not live-tested: no language pair is installed on this Mac yet, and the first use shows the
  system's download prompt.
- Kit: `OnDevice/` (SpeechListener, CueBuilder, SRT, TimingMatcher, TranslationPieces) with 13
  tests, plus an opt-in real-recognizer test (`MEZZANINE_SPEECH`).
- Design finish review (fix) and HIG review (Needs Work) applied in one batch: running tasks hold
  the readout (model %, lines matched), problems stay 5 s and live on in the panel, Match says why
  it's disabled (row and menu), menu Generate/Match swap to Stop…, Translate names its language,
  Stop Generating and failed starts put back the previous subtitle, a refused translation pair
  retries on track change, switch rows are whole-row and hueless (One Lilac Rule; also Background
  box and Night mode), readout copy in the house style, privacy wording made exact.

## 2026-11-15 (overnight) — Find Subtitles from every free source

- Owner asked for subtitles searchable from OpenSubtitles and other free popular sources
  (M12 AI subtitles paused for it; no M12 code yet).
- Find Subtitles (⋯ ▸ Subtitles ▸ Find Subtitles…, ⌥F, Playback ▸ Find Subtitles…) asks every
  source at once and fills as each answers: Plex (the server's own OpenSubtitles search),
  OpenSubtitles.com (owner's free API key, optional sign-in, file-hash match from two 64 KiB
  range reads), Subdl (free key; ZIP archives, season packs matched to the episode) and
  Addic7ed through Gestdown (keyless, TV only). Ranked: made for this file, then language
  order, then downloads. Podnapisi left out (unreachable from here).
- Plex results are saved on the server as before; the others are kept on this Mac
  (Application Support ▸ Mezzanine ▸ Subtitles ▸ server ▸ title), load every time the title
  plays (streamed, downloaded or offline) and come back on screen if they were last chosen.
- Settings ▸ Subtitles: one or two search languages, Plex/Addic7ed toggles, Set Up… sheets for
  the OpenSubtitles and Subdl keys (Keychain), Check shows downloads left today.
- Verified live (read-only, no play history): Severance S02E09 found on Plex and Addic7ed, an
  Addic7ed file chosen, shown, kept, and re-selected on the next play. OpenSubtitles and Subdl
  wait for the owner's keys.
- Kit: `Subtitles/` (SubtitleSearch, sources, OpenSubtitles hash, minimal ZIP reader, UTF-8
  conversion), 7 new tests + a live Gestdown test.

## 2026-11-15 (late) — M7 Home shelves, smart shelves, Quick Open

- Owner picked **Edit in Place** on the decision page (over typed rules in ⌘K and a separate
  composer window). Contract: `.impeccable/surfaces/mezzanine-home-shelfeditor-swift.md`.
- Edit Shelves (⌘E): shelves fold into strips (matched geometry), drag or ⌥↑/⌥↓, Space hides,
  Return renames or edits rules, ⌫ removes, everything undoable (⌘Z), Restore Defaults asks
  first; changes save as they happen per server + Plex Home profile. Add Shelf: Plex rows (per
  library), a collection (searchable picker), a playlist, a smart shelf.
- Smart shelves answered by the local index (11 fields, sort, size) with a live preview.
- Libraries gain a Shelves layout (⌃⌘5) with Plex's own rows by default and the same editor.
- Quick Open (⌘K): titles, Play Next Episode of a show, Resume, Go To, shelf actions.
- Design finish review (fix) and HIG review (Needs Work) applied in one batch: undo/confirm,
  focus rings under Full Keyboard Access, selection follows focus, VoiceOver actions and
  announcements, modal/Quick Open guards on menu shortcuts, drag that can't stick, Reduce
  Motion crossfade, unfold in the new order without a reload, picker keyboard and errors.
- Bug found in testing: two mutations of a `@Binding` array in one transaction duplicated a
  moved shelf (now one assignment; layouts de-duplicated on load).
- M8 artwork picker: every poster and background Plex offers, used in Mezzanine only (default)
  or on the Plex server (named button, stays open with what it replaced). HIG review applied.
- M9 profiles: sidebar footer and Mezzanine ▸ Switch Profile, PIN sheet. Fixed: plex.tv's
  `{"users": [...]}` reply never decoded, so profiles (and onboarding's profile step) were empty.
- Fixed before shipping: menu-bar commands have no environment objects (the profile menu
  crashed at launch in Debug); stores are passed in.
- M6 leftover: post-play for films (suggestions at the credits, no autoplay); setting in Playback.
- M11 offline downloads (owner picked By Title): original-quality downloads, resumable, keep
  rules, local playback, offline mode, offline progress sent on reconnect. Design review (fix)
  and HIG review (Needs Work) applied: removals ask and go to the Trash, VoiceOver progress and
  actions, ⇧⌘D / ⌘⌫ / ⌥⌘L, one vocabulary, dissolve and arrival line fixed.
- M10 Trakt skipped for now (owner). Next: M12 AI subtitles; new-episode notifications need the
  owner's OK for the macOS permission prompt.

## 2026-11-15 (night) — player keys, previews, fallback

- Rebindable player keys (28) with Playback menu items, Settings ▸ Shortcuts, Help ▸ Keyboard
  Shortcuts (⌘/); router ahead of the menus (typing in fields is safe). New: 1-min jumps,
  chapters, frame step, speed keys, previous episode, mute, A/C track cycling, G/H subtitle
  timing, 0–9 jumps, playback info (I), ⌘⇧S snapshot to Pictures ▸ Mezzanine.
- Scrub hover previews anywhere in the film (second reader), chapter names and ticks.
- Full screen: no title-bar band over the picture.
- Delivery: direct play → Plex remux → Plex convert, automatically; ⋯ ▸ Quality caps for slow
  links; Convert on the Server in the failure panel; version picker for multi-file titles.
  Live-verified: remux copy/copy, 8 Mbps hardware convert, sessions stop on close.
- Next: HIG leftovers (⌘] forward, semantic fonts), then M7 (Home shelves, ⌘K).

## 2026-11-15 (later) — M2 detail + M3/M6 player reviewed and fixed

- Design finish review (**fix**) and HIG review (**Needs Work**) of the detail page and the Bare
  Picture player; every material item applied:
  - Up Next: picture sized to the video's aspect on the 48 pt gutter, rounded, never overlapping
    the card; card shares its top edge; other chrome hidden except close; Reduce Motion handled.
  - ⋯ panel: solid graphite body over the glass rim, hairline border, scrolling track lists, clear
    of the Skip button. Skip no longer covers the AirPlay / PiP buttons.
  - Paused label in the time row; tighter time stack.
  - Detail: one-click episode play; ↑/↓ section scrolling (movies too); W on a show targets the
    episode in hand, never the series; "Mark Show Watched" + confirmation; captioned progress;
    episode progress no longer under the play disc.
  - HIG: Now Playing, PiP, AirPlay, retry on failure, Esc leaves full screen first, Playback menu
    (Next Episode, PiP, Speed), Settings accessibility, Sign Out confirmation.
- Fixed a crash on every play: the Now Playing artwork handler was main-actor isolated but
  MediaPlayer calls it on its own queue (built in a `nonisolated` helper now).
- Still owed from HIG: ⌘] forward navigation, semantic (Dynamic Type style) fonts.

## 2026-11-15 — M1 done, M2/M3 underway

- **M1 index:** GRDB mirror + FTS5 of every library (Movies 275, TV 65 shows / 4,352 episodes,
  Courses 924). Full sync 3.2 s, incremental 0.17 s, search 1 ms. Libraries read only the index:
  Posters / Wide / List / Folders, filter menu + chips, 7 sorts, per-library memory, watched marks.
  Settings ▸ Library: show original (pre-Kometa) posters, resolved once per title and cached.
- **M1 onboarding:** Poster Wall (owner's pick): sign in → server → Plex Home profile (PIN) →
  library warm-up. Design review **fix** + HIG **Needs Work** → all material items fixed
  (see commit f41daf6). Onboarding shows once (bug that reset it each launch fixed).
- **M3 core:** play-history reporting (timeline heartbeat, stop on close/quit, watched past 90 %),
  live-verified on a throwaway lesson and reverted; `-MezzanineNoActivity` disables it.
- **M2 detail pages:** hero, facts, seasons/episodes, cast, extras, related; Return/double-click
  open, Space plays, ⌘[ / Esc back. Still owed: M2 finish review + HIG pass.
- Player: owns the whole window (no toolbar band), no 30 s resync flicker, snappier motion.

Plan: `~/.claude/plans/eventual-plotting-storm.md` (M0 spikes → D design → M1–M13).

## 2026-11-14 — Design direction chosen

Impeccable direction round (Opus): the owner picked **Bias Light** — each film lights the
room (UltraBlur four-corner wash over graphite, clearLogo titles, one lilac accent). Contract
in `.impeccable/surfaces/mezzanine-home-homeview-swift.md`; PRODUCT.md written. DESIGN.md is
written by the documenter after the Home surface is built and reviewed.
Owner added: AirPlay is a must, Google Cast wanted (Miracast has no macOS support).
Owner runs Kometa for covers (baked-in overlays) → M8 artwork: offer "clean posters"
(the agent original from `/library/metadata/{id}/posters`) as a local display option.

Home build (code-led) → finish review: **fix**. Applied in one batch: toolbar search (⌘F),
Recently Added under Continue Watching, stronger room light, hover never scrolls, Reduce
Motion honoured, top dissolve under the toolbar, left-aligned room messages, no focus ring
(lift + lilac + play disc), toolbar controls no longer lilac, Go menu ⌘1…⌘9, poster size in
View menu (⌘= / ⌘−), focus returns after the player, play grows from the played poster,
hero grows for details. Verdict pass skipped per the cost budget.

DESIGN.md + `.impeccable/design.json` written from the built world; impeccable reverted to
Sonnet. **HIG review: Needs Work → fixed** (highs 1–6 and most mediums/lows): focus outlines on
capsule buttons and re-enabled focus effects on real buttons; Playback menu (plain-key items
exist only while the player is open, so they never eat typing), View ▸ Show Details ⌘I,
Playback ▸ Play ⌘↩; shell disabled + VoiceOver-hidden while the player is open, stage is modal,
Return swallowed in the player; search keyboard navigation and honest states (too short,
failed + retry), query cleared by sidebar/Go; VO default action + progress value on cards;
close button label; HUD stays for VoiceOver and reappears on keys; adjustable scrub bar;
Settings scene (Account tab) and a 900×600 minimum window; Try Again on Home/Library/sections
errors; Increase Contrast (full-ink secondary text, stronger rules, outlined secondary
buttons); density items enabled only on libraries; plural fix; sign-in default/cancel keys;
cursor hides with the HUD. Deferred: GlassEffectContainer for the HUD (rebuilt in M3),
richer card context menus (M2), cards reachable by Tab under Full Keyboard Access (arrow keys
are the route; document in the M13 shortcuts sheet).

## 2026-11-14 — M0 started

Done:
- Repo scaffold (Trove-style raw xcodeproj with synchronized folders, local `MezzanineKit`
  package with `MezzanineKit` + `MezzaninePlayback` products; AetherEngine 7.67.0 exact,
  GRDB 7.12).
- Dev token via plex.tv/link PIN → `.mezzanine-live.env`; `Scripts/plex.sh` read-only helper.
- Real response fixtures (sections, movie/show pages, season, episode + markers + streams,
  movie detail + images, hubs, subtitle search, resources with tokens scrubbed).
- Plex client: identity headers, PIN sign-in, resources, Home users + switch, connection
  racer (LAN wins, remote waits a grace period, relay last, plain-http LAN fallback), server
  client (sections, paged items, incremental `updatedAt>`, detail with markers/chapters,
  children, all leaves, collections, playlists, hubs, search, Plex subtitle search), URL
  builder (part, photo transcode, BIF, redaction).
- `AudioProfile` per output kind + `VolumeLevel` (0–400 %, boost dB above 100 %).
- `MezzaninePlayer` adapter over AetherEngine; Lab window harness with the codec matrix.

Findings:
- **S1:** plex.direct resolves through Pi-hole (no rebind block). LAN identity 44 ms;
  `plex.example.com` also 44 ms over HTTP/2 (split DNS). No relay listed.
- Plex's own subtitle search works without an OpenSubtitles key (results scored, SDH flagged).
- Items carry `UltraBlurColors` (four corner colours) and `clearLogo` images: design material.
- Account sees two servers (owned + a friend's shared one) → keep multi-server.

- **Build:** GitHub git clones crawl at ~90 KB/s here (FFmpegBuild 380 MB), so
  `Scripts/spm-mirrors.sh` builds local tagged mirrors from codeload tarballs (seconds) and
  points SwiftPM and Xcode at them. Package.resolved still records the GitHub URLs.
- **S2 engine matrix (scripted, `Scripts/dev-run.sh -LabAutoMatrix YES`, muted, LAN):** all
  12 rows play. HW decode for H.264, HEVC (incl. 10-bit HDR10) and AV1 (M5); MPEG-4 ASP in AVI
  on the software path. Audio: AAC/AC-3/E-AC-3 (incl. JOC Atmos) stream-copied; DTS, TrueHD,
  Opus bridged to E-AC-3. Subtitles listed: dvdsub, pgssub, ass, srt. First frame 259–1949 ms
  (first load includes warm-up), seeks 63–664 ms. App CPU avg 25 % / peak 54 % of one core
  across constant loads and seeks, RSS ~320 MB. **Server transcode sessions: 0.**
  DV P10 AV1 presented as SDR on the SDR monitor (expected tone-map); HDR10 reported hdr10.

Open (M0):
- [ ] S2 follow-up: steady-state energy on a 2-hour film vs Infuse (Activity Monitor).
- [ ] S3 audio on each output.
- [ ] S4 endpoint captures (subtitle download/upload, poster select, timeline on a test item).
- [ ] S5 grid perf, S6 seamless next episode.
