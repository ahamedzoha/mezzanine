# Mezzanine — notes for agents

Private native macOS 26 client for the owner's Plex Media Server (replaces Infuse). Read
`docs/PROGRESS.md` first (status and open items), `docs/ROADMAP.md` for what's next (optional
service integrations; Plex alone must stay a complete app), then the approved plan
`~/.claude/plans/eventual-plotting-storm.md`, `docs/ARCHITECTURE.md`,
`PRODUCT.md`, `DESIGN.md`.

**UI/UX is the top priority.** Every UI surface gets an `/impeccable` round before it's built
and an `apple:hig-reviewer` pass before its milestone closes. Every player action gets a
rebindable key and a menu item. Binge flow (skip intro/credits, Up Next autoplay) is a
first-class feature.

## How to work (owner, 2026-11-29, trial)

No subagents and no other agents: the main session does all the work itself, sequentially, on
Opus 5. This replaces the agent steps below (`/impeccable` and the HIG review run in-thread). Show
the task list before building and say the state at each stop point. Details and the M2 baseline to
compare against: `docs/PROGRESS.md` ▸ "Handoff: next session".

## Commands

```bash
cd MezzanineKit && swift test             # core unit tests
Scripts/live-test.sh                      # read-only checks vs the real server (.mezzanine-live.env)
Scripts/plex.sh pms /library/sections     # read-only Plex API helper (GET only, token never printed)
xcodebuild -project Mezzanine.xcodeproj -scheme Mezzanine -destination 'platform=macOS' \
  -derivedDataPath build.noindex/DerivedData build
Scripts/install.sh                        # Release build → /Applications/Mezzanine.app (local only)
Scripts/release.sh 0.3.0                  # ship: bump, tag, push → CI publishes, installs update
Scripts/release.sh 0.3.0 --local          # same, built and published from this Mac (no CI minutes)
```

## Releases and updates

- Ship a version with `Scripts/release.sh <x.y.z>` after adding a `## <x.y.z>` section to
  `CHANGELOG.md` (owner-facing notes; Sparkle's update window shows them). The script bumps
  `MARKETING_VERSION`, commits "Release x.y.z", tags `vx.y.z` and pushes; the `Release` workflow
  (`.github/workflows/release.yml`, runner `xcode-27`, Xcode 27.2) tests, builds, re-signs
  Sparkle's helpers (`Scripts/sign-sparkle.sh`, which also refuses `get-task-allow`), makes the DMG (`Scripts/build-release.sh`,
  dmgbuild + `Scripts/dmg/`) and stages it in the public `ahamedzoha/mezzanine-releases` repo
  through a deploy key; that repo's Publish workflow creates its Release and the appcast entry and
  resets its history. The same DMG becomes a GitHub Release on this repo (`Scripts/github-release.sh`),
  the page people download from. Installed copies download it and install on quit.
- `CI` (`.github/workflows/ci.yml`) builds unsigned and runs the kit tests on every push and PR
  (free on a public repo). Pictures for the README and the website come from the
  demo library (`Scripts/demo`: Blender's open films on 127.0.0.1, `-DemoServer http://127.0.0.1:32499`,
  no Plex server, plex.tv or Keychain; a Music library of four of the films' scores, keys from 400): once
  `Scripts/demo/fetch.py` (asks nothing; ~1.2 GB from Blender, ask the owner first; `--no-films` fetches only
  pictures and music, ~240 MB) and `swift Scripts/demo/art.swift`, then `Scripts/screenshots/all.sh` and
  `Scripts/screenshots/site.sh`. No studio artwork in public pictures; look at every one; keep
  `docs/screenshots/CREDITS.md` and `Scripts/demo/library.json` (the site's credits) in step.
- Website: `site/`, built by `Scripts/site.py` (`--offline` for previews) into `build.noindex/site`,
  published by `.github/workflows/pages.yml` on `site/**` pushes and after each Release. Donations:
  `site/config.json` `sponsors` stays false until the owner's Patreon page
  is published (GitHub Sponsors doesn't pay out to the owner's country); then also `.github/FUNDING.yml`.
- The Release workflow runs on tags and "Run workflow"; `--local` builds on the Mac instead.
- Build number = `git rev-list --count HEAD` (local installs too), so releases always compare newer.
- Secrets (private repo): `MAC_CERT_P12`/`MAC_CERT_PASSWORD` (the Apple Development identity,
  expires 2027-08-27: renew, re-export, reset both), `SPARKLE_ED_KEY` (EdDSA private key; the
  original is in the login Keychain, account `mezzanine`; `SUPublicEDKey` in `Info.plist` must
  match), `RELEASES_DEPLOY_KEY` (write access to mezzanine-releases only). Never print them.
- Debug builds never run the updater (`AppUpdater.isAvailable` is false); test updates with real
  releases. Commits in the public repo use the owner's GitHub no-reply address.

Build output goes to `build.noindex/` (Spotlight skips it).

A new git worktree can't build until `Scripts/worktree-setup.sh <path>` has run on it from the main
checkout: it writes the gitignored SwiftPM mirror configuration (`Scripts/spm-mirrors.sh`; mirrors in
`~/.mezzanine/spm-mirrors`) and clones the package caches.

## Layout

- `MezzanineKit/` local SPM package, non-isolated code:
  - `MezzanineKit` — Plex client (plex.tv auth/resources, `ConnectionRacer`, `PlexServerClient`,
    models with lenient decoding), `AudioProfile`/`VolumeLevel`, the GRDB index, subtitle sources,
    on-device speech (`OnDevice/`). Architecture map: `docs/ARCHITECTURE.md`.
  - `MezzaninePlayback` — `MezzaninePlayer`, the **only** code that imports AetherEngine.
    The app uses Mezzanine's own types (`PlayerStatus`, `PlayerTrack`, `PlayerCue`).
- `Mezzanine/` app target, MainActor by default. `Lab/` is DEBUG-only (the M0 spike harness).

## Rules

- **Never write play history while testing.** Timeline/scrobble/rating calls reach Plex,
  Tautulli, Trakt and the owner's Playbill newsletters. Launch Debug builds with
  `-MezzanineNoActivity YES`; the Lab window never reports activity. Live tests are read-only.
- The dev token lives in `.mezzanine-live.env` (mode 600, gitignored); the app's token lives in
  the Keychain. Never print, log or commit either. Tokens travel as the `X-Plex-Token` header,
  not in URLs; `PlexURLs.redacted` strips them from anything logged.
- AetherEngine is pinned to an exact version (it releases almost daily). Bump it deliberately,
  then re-run the Lab matrix (`Lab ▸` every row) before committing.
- Plex JSON is loose about types: decode through the `lenient*` helpers in `Lenient.swift`.
- Commit as the owner, with no Claude attribution (no `Co-Authored-By` trailer); push to the
  private `origin` (github.com/ahamedzoha/mezzanine).

## Manual testing aids (DEBUG)

`-MezzanineNoActivity YES` · `-ApplePersistenceIgnoreState YES` · Lab window: Window ▸ Lab
(or the Open Lab button on the placeholder root). Player: `-MezzanineAutoplay <ratingKey>`
`-MezzanineAutoSeek <s>` `-MezzanineAutoClose <s>` `-MezzanineAutoplayDelay <s>` `-MiniExpandAfter <s>` `-NotifyTest YES` (posts one new-episode notification) `-PlayerChromePinned YES`
`-PlayerOptionsOpen YES` `-PlayerOptionsPage search|subtitles|audio|picture|sleep|queue` `-SleepTimerSeconds 30` (a timed choice ends that soon) `-DiagnosticsReport YES` (writes the report into the container after 15 s) `-FindSubtitlesChoose YES` (picks the first non-Plex result; local only) `-PlayerFullScreen YES` `-PlayerKeyScript "i,c,shift+right,!snapshot"`
(`~3` waits 3 s, `!fs` toggles full screen directly) `-SelectBehindAfter 14` (switches the page under the player)
(real key events through the router; menus ignore keys while the app is in the background, so
⌘ items use `!action`) `-ScrubHoverAt 0.6` `-SnapshotNoClipboard YES` `-ClockAt 21:08` (what "Ends" counts from); detail:
`-MezzanineOpen <ratingKey>` `-DetailSection cast`; windows: `-MezzanineOpenWindow shortcuts|settings`
with `-settingsTab shortcuts`. Debug builds are `com.mezzanine.mac.debug`, bundle `Mezzanine Debug.app` (so privacy lists like Local Network tell it from the installed app; executable and module stay `Mezzanine`) (own container,
defaults and Keychain item), so test runs never change the installed app's settings or sign-in; delivery: `-PlayerQuality remux|convert|8000` `-ForceDirectFail YES`
(each starts a real transcode on the server: keep runs short, let the player close itself
(`-MezzanineAutoClose`) so the session stops, and check `Scripts/plex.sh pms /transcode/sessions`).

Music: `-MusicBarHover 0.6` (the bar drawn as if the pointer rested on its seek strip) `-MusicFilter "quality=hiRes,plays=never,genre=Rock"`
(Albums/Artists/Songs open filtered) `-MusicOpen album:<k>|artist:<k>|playlist:<k>` `-PlaylistEdits "move:0:2,remove:1"` (edits on the open
playlist; under `-MezzanineNoActivity` they print `ACTION playlist …` and send nothing; never run without it on a playlist the owner didn't pick)
`-MixSeed <section>` (one Smart Mix, Debug container only) `-SheetPreviewKind mix` `-NewSmartMix YES` (the real sheet on Playlists;
check sheets this way too: the preview window is wider than a sheet and hides clipping).
`-MusicAutoplay <trackKey[,trackKey]>` (engine volume 0; `-MusicAutoplayFrom <title>` names the queue as a playlist) `-MusicAutoSeek 70,100` (seeks 11 s apart; the
10 s heartbeat reports them) `-MusicAutoNext YES` `-MusicAutoClose <s>` (stops that long after the last seek). Under
`-MezzanineNoActivity YES` it prints `ACTION music timeline …`; without it, it counts a play on Plex (a track counts
once its timelines run up from the start and pass half; undo with `/:/unscrobble` and delete the history row), so
only on a track the owner picked. `-MusicCrossfade <s>` and `-MusicEQ <preset>` set run-only sound choices;
`MEZZANINE_LIVE_AUDIO=1` opts into the live device tests (muted). Engine logs use the `MUSIC`, `GAP`,
`XFADE` and `RATE` tags. Never switch on Match source sample rate in a test run: it changes the Mac's real output.

Services (M6): kit `MezzanineKit/Services/` (`ServiceHTTP`, `ListenBrainzClient`, `LastFMClient`, `ScrobbleQueue`, `MusicBrainzLookup` (a listen's recording id from Plex's release-track guid; `-ScrobbleTrace YES` prints `SCROBBLE lookup …`),
`ListenTracker`, LRCLIB), app `Mezzanine/Services/` (`ServiceRegistry`, `ScrobbleCenter`), Settings ▸ Services. Configs per
Plex profile in defaults (`services.v1`), secrets in the Keychain (`<bundleID>.services`). Under `-MezzanineNoActivity YES`
scrobblers print `ACTION scrobble <kind> nowPlaying|listen <ratingKey>` and send and queue nothing; `-ServicesDryRun YES`
logs instead of sending; `-ScrobbleTrace YES` prints `SCROBBLE` decisions. Captures: `-ServicesSeed YES` (a ListenBrainz on
`listens.invalid` and an unsigned Last.fm, Debug container only; remove `services.v1` and the Keychain items afterwards),
`-ServicesSheet listenBrainz|lastFM`. Submissions are public history: never send a real listen without a throwaway account
or the owner's go-ahead.

Vorbis: the track cache keeps a float CAF decoded in order (`DecodedCopy`; `AVAudioFile` seeks in Vorbis land up to 1024 frames late), so it plays on the native deck.

Lyrics timing: timed lyrics are checked against where singing is heard in the cached file (`LyricsFit`, `VocalActivity` over
SoundAnalysis, on-device); lyrics timed for another cut of the song (LRCLIB often copies a single's timing onto the album
version) show plain with a note. Debug prints `LYRICS FIT <ratingKey> fits|misfit|unknown misplaced=n/m`; `-LyricsFit off`
skips the check; reports live in `Caches/Lyrics/Timing.json` (delete it to check again). Tune with
`MEZZANINE_LYRICSFIT_DIR=<dir of audio + same-name .lrc> swift test --filter LyricsFitLiveCheck` (keep files out of the repo).

Loudness: songs Plex hasn't analyzed are measured from the cached file (`LoudnessMeter`, BS.1770; kept in
`Loudness-<server>.json` next to the track cache; Debug prints `MUSIC LEVEL …` and the start gain). Compare with Plex:
`MEZZANINE_LOUDNESS_DIR=<dir of files> swift test -c release --filter LoudnessLiveCheck`. Boost (Settings ▸ Sound):
`-MasterBoost <dB>` for one run.

Stats (M7): `-SidebarSelect "slice:stats:<section>"`, `-StatsPeriod week|month|year|allTime`, `-StatsReview <year>`
(opens Year in Review), `-StatsScrollBottom YES` (charts and diary). Read-only: Plex history or Tautulli
`get_history` for the active profile only (Tautulli user id = plex.tv account id; Plex history account 1 = the
server owner). Live Tautulli needs `TAUTULLI_URL`/`TAUTULLI_API_KEY` in `.mezzanine-live.env`.

Discover (M8, Aurral): kit `Services/AurralClient.swift` + `AurralModels.swift`; app `Music/DiscoverStore.swift`,
`DiscoverPage`, `DiscoverArtistPage` (+ mix page), `TastePage`, `PreviewPlayer` (pauses music, resumes after; ⌘. / Esc stop).
Per-user Aurral key only (the admin key is user −1). Debug: `-AurralFromEnv YES` adds Aurral from `AURRAL_URL`/`AURRAL_API_KEY` in
`.mezzanine-live.env` (dev-run passes them), `-SidebarSelect "slice:discover:<section>"`, `-MusicOpen discoverArtist:<mbid>|discoverTaste:taste`,
`-DiscoverTag <tag>`, `-DiscoverSearch <text>`, `-DiscoverScrollBottom YES`, `-PreviewMuted YES`, `-DiscoverActions YES` (every write once;
runs only with `-MezzanineNoActivity`, which makes writes print `ACTION aurral …`). Requests download real albums: never send one in a test.
Saved real answers decode with `MEZZANINE_AURRAL_SAMPLES=<dir> swift test --filter AurralLiveCheck` (keep samples out of the repo).

Radio (M4): `-RadioStart library|deepCuts|years:1990|randomAlbum|artist:<k>|album:<k>|track:<k>|drift:<k>|path:<a>-<b>|echo`
starts a station muted, `-RadioSkips <n>` presses Next every 2 s, with `-MusicAutoClose`; prints `RADIO start|refill|echo`
and `RADIOAUTO <step> now= next= artists=`. Radio page: `-SidebarSelect "slice:radio:6"`.

Sidebar and top bar: `-SidebarSelect "slice:unwatched:1"` (a `SidebarItem` storage key), `-ActivityOpen YES`, `-WindowSize 900x600`,
`-QueueSeed "58528,57206"` (queues titles), `-SpotlightClear YES` (with `-SpotlightIndex YES`: takes a test's titles out),
`-SidebarKeyScript "down,right,down"` (prints `SIDEBAR` with the selection after each key),
`-PageCycle "activate,row:7,row:0"` (real mouse clicks on sidebar rows; prints `PAGE`). Clicks only
land in a key window and a shell-launched Debug build isn't activated on its own, so run them through
`Scripts/sidebar-clicks.sh` (re-activates it with `osascript`): the regression check for the macOS 27.2
crash where a sidebar click swapped the toolbar mid-click (`Sidebar.deferredSelection`).
`TitleActions` writes (watched marks, Continue Watching removal) print `ACTION …` and send nothing under `-MezzanineNoActivity YES`; so do watchlist changes. Spotlight is only written by
Debug builds with `-SpotlightIndex YES`. `Scripts/plex.sh discover …` reads plex.tv's watchlist service.

Shelves: `-HomeSeedShelves YES` (smart shelf, collection, hidden row), `-HomeEditing YES`,
`-HomeKeyScript "down,opt+down,space"`, `-SmartShelfSheet YES`, `-CollectionPicker YES`,
`-QuickOpenQuery "after"` (`_` for empty), `-SearchQuery "south"` (types into the toolbar search; logs `SEARCHPANEL`). Window snapshots of an attached sheet fail: capture
`-MezzanineOpenWindow sheetPreview -SheetPreviewKind rules|picker|artwork|opensubtitles` instead.

Subtitles: Find Subtitles' sources live in `MezzanineKit/Subtitles/`; the keys in the Keychain
(`<bundleID>.subtitles`). Never choose a Plex result while testing (it writes a sidecar on the
server); internet results only write under the Debug container's Application Support.
Debug builds open onboarding unless launched with `-onboardingComplete YES`.

On-device subtitles (M12): `MezzanineKit/OnDevice/` (SpeechListener over SpeechAnalyzer, CueBuilder,
TimingMatcher, SRT, TranslationPieces); the app side is `Mezzanine/Subtitles/OnDeviceSubtitles.swift`,
fed by `MezzaninePlayer.speechAudio()` (AetherEngine's audio tap, centre channel, ~10 s ahead on the
native route; it ends on every reload and is re-installed). Real recognizer test, opt-in:
`MEZZANINE_SPEECH=/path/speech.aiff swift test --filter SpeechListenerLiveTests` (`say -o speech.aiff "…"`).
Word ranges run edge to edge, so starts are capped by `SpokenWord.tightened` (else lines land up to 1 s
early). Debug builds print `HEARD`, `MATCHING`, `MATCH`, `TAP ENDED`; run
`script -q /dev/null Scripts/dev-run.sh … < /dev/null` so prints reach a log line by line. A title's generated
subtitles (`generated.srt` + `.json` in its Subtitles folder) come back on screen if they were on, and
then Match Timing is refused: delete them between tests. Set the Debug Timing with
`defaults write ~/Library/Containers/com.mezzanine.mac.debug/Data/Library/Preferences/com.mezzanine.mac.debug.plist subtitleOffset -float 3`
(an `-subtitleOffset` launch argument would shadow what the app writes).

Google Cast: `MezzanineKit/Cast/` (discovery, `CastMessage` codec, `CastSession`), app side
`Mezzanine/Player/CastController.swift`. Casting tests play on the owner's living-room TV
("Family room TV"): say so before running them, keep them short (`-CastTo Family -CastStopAfter 25`
with `-MezzanineAutoplay`), and never quit the app mid-cast in a script without stopping it.
Leftover player on the TV: `MEZZANINE_CAST=stop swift test --filter CastLiveTests/stopsRunningReceiver`.
Discovery check: `MEZZANINE_CAST=1 swift test --filter CastLiveTests/findsDevices`.

SwiftUI gotcha: a NavigationStack draws a pushed page above anything overlaid on the stack, so
panels that must float over every page (Quick Open, the search panel) hang on the page itself
(`PagePanels` in AppShell, top page only). Check new overlays on a title page too:
`Scripts/ui-case.sh detail-search 13 -MezzanineOpen 11998 -SearchQuery alien` (captures every display).
Async loads that fill a list (search, season episodes, folders) must drop their answer when a
newer request started (`Task.isCancelled` or compare the request after the await): three bugs came
from a slower, older answer landing last.

Remote control (Plex Companion): `MezzanineKit/Companion/`, app side `Mezzanine/Remote/RemoteControl.swift`.
Debug builds print `REMOTE …` (searches, commands). Check it without a phone: run the Debug build
(`-MezzanineNoActivity YES`), then `Scripts/companion-check.py $(Scripts/plex.sh pms /identity | jq -r .MediaContainer.machineIdentifier)`
(GDM search, resources, subscribe, play/pause/seek/stop); the server lists the player at
`Scripts/plex.sh pms /clients`. A phone can only control it when the two can reach each other
(the owner's 5 GHz Wi-Fi isolates wireless clients: `CLAUDE.local.md`).

SwiftUI gotcha: never give ForEach rows a position as identity (`.id(column)` for ScrollViewReader):
it overrides the item key, and after a reload reorders the list the old cards stay on screen (Continue
Watching kept the finished episode until a restart). Scroll with the item key (`proxy.scrollTo(item.ratingKey)`).

SwiftUI gotcha: never change toolbar visibility inside an animated transaction: SwiftUI animates the
window's size with it and loses height every frame (films shrank the window to its minimum).
`AppShell.filmOwnsToolbar` changes with animations disabled.

SwiftUI gotcha: never mutate a `@Binding` array twice in one transaction (remove, then insert):
the second read sees the stale array and duplicates the element. Build the new array, assign once.

Full screen: AppKit moves the title bar into a separate window and keeps it as an opaque band over
the content even with the toolbar hidden (pinned, or revealed with the menu bar). While the player
owns the window, `WindowChrome` sets `.autoHideToolbar` and also hides that strip window outright,
re-applying on full-screen, key, screen and app-activation changes. SwiftUI and AppKit re-show the
toolbar on their own (a 52 pt opaque band pinned over the film and its logo until something
re-applied), so in full screen `WindowChrome` also watches the toolbar (KVO), the strip window and a
1 s check, re-applying on drift (full screen only: hiding the toolbar in a window resizes it by 20 pt).
DEBUG: `-ChromeTrace YES` logs the strip state, `-ToolbarDriftAfter 14` forces the drift,
`-ChromeWatchOff YES` disables the watch for comparison. Verify with full-display
captures (`screencapture -D 1`): window captures (`-l`) never include the strip.

## Server

The owner's server details (addresses, homelab notes, the casting TV) are in `CLAUDE.local.md`
(gitignored; read it if it exists). The account sees more than one server (the owner's and a
friend's shared one), so multi-server must keep working. `Scripts/plex.sh` needs `PLEX_SERVER`
in `.mezzanine-live.env`.
