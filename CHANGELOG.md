# Changelog

What's new in each version of Mezzanine. `Scripts/release.sh <version>` needs a section here;
the update window shows it.

## 1.8.4 — 2026-12-22

- Fixed: lyrics that scrolled out of step with the song. Online lyrics are sometimes timed for another
  version of a song (a single with a longer intro, say), so the lines ran through the instrumental parts.
  Mezzanine now listens for where the singing is in the song's file, on your Mac, once per song; lyrics
  that don't match show without timing, with a note saying why.

## 1.8.3 — 2026-12-20

- Ogg Vorbis songs now play like the rest of your music: the visualizer in Now Playing, the
  equalizer, your volume boost, crossfades and gapless joins all reach them, and the seek bar lands
  exactly. Before, they played on a separate decoder that none of that reached. The first play of
  each Vorbis song takes about a second longer while Mezzanine decodes it, and its decoded copy
  takes more room in the music cache.

## 1.8.2 — 2026-12-20

- Fixed: songs whose cover was added on the server after Mezzanine first saw them played with a
  blank cover in the bar and Now Playing, though lists showed it.
- Listens sent to ListenBrainz and Last.fm now carry the song's MusicBrainz recording when Plex
  matched it, so they link to the right recording instead of a guess by name.
- Quitting right after a song sends its listen first (up to 3 seconds) instead of holding it
  until the next launch.
- Discover explains when Aurral was added with its admin key (which has no taste of its own) and
  how to use your own key, instead of showing empty rows.

## 1.8.1 — 2026-12-10

- Fixed: in a playlist of songs at different sample rates, the next song could sit silent at 0:00
  until you moved the seek bar, or come in too early.

## 1.8.0 — 2026-12-02

- **Discover** (Music ▸ Discover, ⌃⌘D), with Aurral added in Settings ▸ Services:
  - Top Picks and "Because You Like …" rows built from your taste, each with its match and why.
  - Explore by Sound: the sounds your suggestions share; pick one to wander.
  - Search Aurral for any artist, album or song, including what isn't in your library.
  - Top Songs Now, chart artists and albums, with 30-second previews.
  - Made for You: Aurral's mixes. Play and Shuffle the songs you have, right in Mezzanine.
  - Rediscover: suggestions already in your library, marked and a click away.
- **Artist pages for anyone:** bio, tags, top songs with previews, the whole discography with
  Request on every album, and similar artists to keep walking. Open in Library and Start Radio
  when you have them.
- **Requests:** what's on its way and what arrived, and a notification when a requested album
  reaches your library.
- **Your Taste:** the sounds and artists your suggestions grow from, how far they reach
  (Familiar, Balanced, Adventurous), what you've asked for more or less of (each undoable), and
  tags never to suggest. More / Less / Never on every suggestion.
- Previews pause your music and give it back when they end; ⌘. or Esc stops one.
- Smoother scrolling: posters no longer redraw on every frame while a page scrolls.
- Fixed: the "When You Listen" chart labelled every hour, so the labels ran together. It now
  marks 12 AM, 6 AM, 12 PM and 6 PM.
- Tautulli's API key now travels in a request header instead of the web address.
- When a sign-in page (such as Authentik) answers instead of Tautulli, the Tautulli sheet says to
  use Tautulli's address on your network.

## 1.7.0 — 2026-12-01

- **Stats.** A new Stats page under Music (Go ▸ Stats, ⌃⌘S): your listening time, plays,
  artists and days in a row for this week, month, year or all time, compared with the same point
  last time. Below that: your top artists, albums and songs, when in the day and week you listen,
  and a diary of each day's albums.
- **Year in Review.** Your year in music as cards (top artist, album and song, biggest day,
  longest run, busiest month, artists new to you, first song of the year), and Save Image… for
  a picture to share.
- Stats count your Plex server's history, with each play counting the song's length. Add
  **Tautulli** in Settings ▸ Services (its address and API key) for the time you really listened.
  Only your own profile's history is read.

## 1.6.1 — 2026-11-29

- **New songs are leveled right away.** Plex measures a song's loudness only in its nightly
  maintenance, so a just-added song played much louder than the rest. Mezzanine now measures
  such songs itself (the same way Plex does) before they play.
- **Boost** in Settings ▸ Sound: up to +12 dB more for music, films or both. Songs still match
  each other, and a limiter keeps peaks from clipping.

## 1.6.0 — 2026-11-29

- **Scrobbling.** New Settings ▸ Services: add ListenBrainz (your user token, or the address of
  a self-hosted server that speaks its API, such as Maloja) or Last.fm (your own free API account,
  then sign in through the browser). Songs you hear for half their length, or four minutes, are
  sent; skipping ahead doesn't count. Listens wait while you're offline and go out later.
  Services belong to the Plex profile in use, and their keys stay in your Keychain.
- If your Plex account is already connected to Last.fm, Plex scrobbles for you: add only
  ListenBrainz here, or each song counts twice on Last.fm.
- Fixed: the New Smart Mix sheet was cut off on the left.

## 1.5.0 — 2026-11-29

- **Space plays and pauses.** On any page, Space now pauses or resumes the music, wherever the
  pointer is. It only starts something when no music is loaded. Resting the pointer on a cover
  no longer leaves it chosen; Return acts on what you picked with the keys.
- **Easier seeking.** Point at the Now Playing bar and its progress line grows a handle; click
  or drag along the bottom of the bar to seek, with the time shown under the pointer.
- **Filters** on Albums, Artists and Songs: genre, style, mood, decade, type, label, country,
  quality (lossy, lossless, hi-res) and plays, from the Filter button.
- Several editions of one album (Deluxe, Remastered…) show as one; the album page lists them all.
- **Edit your playlists.** Add to Playlist from any song, album or artist, or start a new one.
  On a playlist you made, ⌫ removes a song, ⌥↑/⌥↓ or a drag moves it, and ⌘Z undoes.
- **Smart Mixes:** song lists from rules (mood, artist, quality, your rating, not played in a
  while…), at the top of Playlists. They're kept on this Mac.
- Spotlight finds your artists and albums. Shortcuts and Siri can play an album or artist, start
  radio from one, or play Whole Library radio.

## 1.4.0 — 2026-11-29

- **Radio.** Music ▸ Radio has stations built from your own library: Whole Library, Seldom
  Played, Year by Year and One Album, also on the Music page. Start Radio on any artist, album or
  song (⌥⇧⌘R). Two DJs work from what is playing: Drift wanders from song to nearest song, Echo
  puts a sound-alike after each song in Up Next. Bridge plays a path from one song's sound to
  another's.
- When a queue ends, similar music keeps playing (Settings ▸ Music ▸ Keep playing similar
  music). The End of Queue sleep timer stops it.

## 1.3.0 — 2026-11-29

- **Now Playing.** Click the bar, or press ⌘L, and the song fills the window: the cover lit by
  its own music, the current lyric under it, and the transport beside it. Lyrics, Up Next and
  History open beside the cover (⌥⌘Y, ⌥⌘U, or Y, Q and H in the room). Click a lyric to go to it;
  drag Up Next to reorder, ⌫ removes.
- Synced lyrics from the server, or from LRCLIB when it has none. Turning off Settings ▸ Music ▸
  Lyrics stops the online lookups, which send the song's title, artist, album and length.
- A small player in the menu bar while music is queued (Settings ▸ Music can hide it).
- Sleep timer for music: End of Song, End of Queue, or 15 to 90 minutes, with a fade (Controls ▸
  Sleep Timer, the room, the menu bar).

## 1.2.0 — 2026-11-29

- Crossfade between songs, an equalizer with Hold to Compare, and better automatic volume leveling.
- Match the source sample rate, with steadier gapless playback.
- Fixed: song downloads dropping partway when several ran at once.
- With the equalizer or crossfade on, a song you pick downloads in full before it plays, so both
  always apply. A big file can take a few seconds to start.
- Settings ▸ Music: choose crossfade, leveling, what happens after a video, and sound settings for
  each output. Your choices are kept on this Mac.
- New keys: ⇧⌘E equalizer on or off, ⌥⇧⌘E compare without it, ⌥⌘E equalizer settings,
  ⌥⌘X crossfade on or off. All can be changed in Settings ▸ Shortcuts ▸ Music.

## 1.1.0 — 2026-11-28

- **Music.** Your Plex music library is in the sidebar, with Artists, Albums, Songs and
  Playlists. Music opens on a wall of your newest albums and Plex's music rows; albums, artists and
  playlists have their own pages, and Songs is a sortable table. Search and Quick Open find
  artists, albums and songs (Return opens, ⌘Return plays).
- Gapless playback, with loudness leveling that keeps an album's own dynamics when it plays in
  order. Plays count on your server like any other Plex player.
- The Now Playing bar stays at the bottom of the window while you browse. The Controls menu and
  the media keys play and pause (⌥Space), skip songs (⌘← ⌘→), jump 10 seconds (⌥⌘← ⌥⌘→) and
  set the volume; every Music key can be changed in Settings ▸ Shortcuts.
- Starting a film or episode pauses the music. While music plays the Mac stays awake, but the
  display can still sleep.
- Small grey text (row numbers, column headings) is a little brighter, easier to read.

## 1.0.3 — 2026-11-27

- Clicking a page in the sidebar (Home, a library, a title) no longer quits Mezzanine on
  macOS 27.2.

## 1.0.2 — 2026-11-24

- A new icon: the lit screen, seen from the mezzanine.
- Up Next shows a film's backdrop instead of its poster cut through the title.

## 1.0.1 — 2026-11-24

- Other programs on your Mac can no longer attach to Mezzanine and read its memory.

## 1.0.0 — 2026-11-24

- Play Next and Add to Queue on any film, episode or show; the queue plays before the next episode.
  Q shows it in the player.
- Shuffle and Shuffle Unwatched for shows, seasons, collections and playlists.
- Your Plex watchlist: in the sidebar, as a Home shelf, and on title pages (⇧W). Titles that aren't
  on your server say so.
- Films and shows in Spotlight (Settings ▸ Library turns it off).
- Shortcuts and Siri: Resume Watching, Play Next Episode, Open Title, Surprise Me.
- Surprise Me and Activity are in the toolbar on title and collection pages too.
- The window no longer shrinks to its smallest size when a film opens.

## 0.5.0 — 2026-11-24

- Sleep timer (⌥S, or Playback ▸ Sleep Timer): stop after 15 to 90 minutes, or at the end of the
  episode or film. The sound fades out first; Return keeps watching.
- What did they say? (W): back ten seconds with subtitles, which go off again by themselves.
- The player shows when the film ends by the clock. T goes to a time you type.
- Picture subtitles (Blu-ray and DVD) are drawn at the size and place the disc gave them. Before, a
  short line could fill the window's width. The Size setting still applies.
- Help ▸ Save Diagnostics Report… writes crashes, hangs and the playback log to a file, without
  names, titles, addresses or tokens. Nothing is sent.

## 0.4.0 — 2026-11-24

- A fuller sidebar: what you're watching with posters and progress, libraries that open into
  Unwatched, In Progress, Recently Added and Collections with counts, collections and smart shelves
  you pin, download progress, and how the server is reached.
- The top bar shows facts under each page's title, All / Films / Shows on Home, Surprise Me (⇧⌘R)
  and an activity button (⌥⌘A). Search lists your recent searches.
- Collections have their own pages. Pin one to the sidebar from its page or its menu.
- Right-click any title, or use the new Item menu, to mark it watched or unwatched, take it out of
  Continue Watching, play it from the start or go to its show. W marks the title in focus.
- A title marked unwatched shows as unwatched everywhere at once.
- The In Progress filter now works in TV libraries.
- Turning the volume above 100 % no longer stops the film at every step. A run of volume keys or a
  drag on a sound slider is applied once, and most steps up or down now change the loudness at once
  with no pause.
- Titles of a library you removed from Plex no longer show up in search and smart shelves.
- Checking the library in the background writes far less to disk.
- Plex's dashboard shows Mezzanine's real version.

## 0.3.3 — 2026-11-23

- Mezzanine no longer quits when the Mac's sound output changes, such as connecting AirPods or
  plugging in headphones while the app is in the background.

## 0.3.2 — 2026-11-16

- The screen no longer dims or goes to sleep in the middle of a film. While a video plays (in the
  player or the mini player) Mezzanine keeps the Mac awake; paused, closed or casting to a TV, the
  Mac sleeps as usual.
- Remote control from Plex apps is now off by default (Settings ▸ Playback): Plex's current
  iPhone and Android apps only cast to Google Cast devices, not to Plex players like Mezzanine.

## 0.3.1 — 2026-11-16

- The Plex iPhone and Android apps only list players on your Plex account. Settings ▸ Playback ▸
  Plex mobile apps ▸ Show in Plex Apps… opens Plex's page in your browser; approve Mezzanine
  once and it appears in the apps' cast list from then on.

## 0.3.0 — 2026-11-16

- Control Mezzanine from the Plex app on your phone or from Plex Web: Mezzanine shows up as a
  player on your network. Pick it to play a title on the Mac, then pause, seek, skip and change
  audio or subtitles from the phone. Settings ▸ Playback has the switch. The phone and the Mac
  need to reach each other on the network (some routers keep Wi-Fi devices apart).

## 0.2.3 — 2026-11-16

- Continue Watching shows the episode you stopped on as soon as you close the player. After an
  episode ended and the next one played, the row could keep the earlier episode until a restart.
- Rows on Home and in libraries always redraw in the right order after they refresh.
- The episode that just ended is marked watched in the library right away when the next one
  starts, not only when the player closes.

## 0.2.2 — 2026-11-15

- Fixed: switching seasons on a show's page now shows that season's episodes. Before, some rows
  kept the previous season's titles, details and thumbnails.

## 0.2.1 — 2026-11-15

- The first update delivered by Mezzanine's own updater. Nothing else changes.

## 0.2.0 — 2026-11-15

- Mezzanine now updates itself: new versions download in the background and install when you
  quit. Settings ▸ Updates has the switches; Mezzanine ▸ Check for Updates… looks right away.
  An update never interrupts a film: it waits until the player closes.
- Installs from a disk image (drag Mezzanine into Applications).
- Google Cast: Play On picks This Mac or a TV; Cancel while connecting; Resume on This Mac or
  Try Again if the TV can't play it.
- Mini player, new-episode notifications, picture size (Fit, Fill, Zoom) and faster starts.
- Full screen: the empty grey bar that sometimes stayed at the top after the menu bar slid in
  is gone.
