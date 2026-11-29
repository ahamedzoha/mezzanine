---
name: Mezzanine
description: A native macOS 26 Plex client. A near-black graphite room lit by the film on screen.
colors:
  graphite: "#0E0F11"
  raised: "#1A1C20"
  raised-hover: "#24272C"
  ink: "#F2F2F0"
  ink-secondary: "rgba(242, 242, 240, 0.66)"
  ink-tertiary: "rgba(242, 242, 240, 0.62)"
  rule: "rgba(242, 242, 240, 0.14)"
  lilac: "#A08CFF"
  on-lilac: "#0E0F11"
typography:
  title-card:
    fontFamily: "Big Shoulders Display, SF Pro Display"
    fontSize: "92px"
    fontWeight: 800
    lineHeight: 1
    letterSpacing: "-1px"
  room-message:
    fontFamily: "SF Pro"
    fontSize: "22px"
    fontWeight: 600
  shelf-title:
    fontFamily: "SF Pro"
    fontSize: "17px"
    fontWeight: 600
  card-headline:
    fontFamily: "SF Pro"
    fontSize: "17px"
    fontWeight: 600
  reading:
    fontFamily: "SF Pro"
    fontSize: "15px"
    fontWeight: 400
  body:
    fontFamily: "SF Pro"
    fontSize: "13px"
    fontWeight: 400
  button:
    fontFamily: "SF Pro"
    fontSize: "13px"
    fontWeight: 600
  caption:
    fontFamily: "SF Pro"
    fontSize: "13px"
    fontWeight: 500
    fontFeature: "tnum"
  card-title:
    fontFamily: "SF Pro"
    fontSize: "13px"
    fontWeight: 600
  card-meta:
    fontFamily: "SF Pro"
    fontSize: "12px"
    fontWeight: 400
    fontFeature: "tnum"
rounded:
  badge: "4px"
  control: "8px"
  poster: "12px"
  panel: "16px"
  still: "12px"
  capsule: "999px"
spacing:
  xs: "4px"
  s: "8px"
  m: "14px"
  l: "20px"
  xl: "32px"
  xxl: "48px"
  gutter: "40px"
components:
  button-primary:
    backgroundColor: "{colors.lilac}"
    textColor: "{colors.on-lilac}"
    typography: "{typography.button}"
    rounded: "{rounded.capsule}"
    height: "34px"
    padding: "0 18px"
  button-secondary:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.ink}"
    typography: "{typography.button}"
    rounded: "{rounded.capsule}"
    height: "34px"
    padding: "0 16px"
  button-secondary-hover:
    backgroundColor: "{colors.raised-hover}"
  poster-card:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.ink}"
    typography: "{typography.card-title}"
    rounded: "{rounded.poster}"
    width: "150px"
  poster-card-focused:
    textColor: "{colors.lilac}"
  play-disc:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.graphite}"
    rounded: "{rounded.capsule}"
    size: "34px"
  shelf-strip:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.ink}"
    typography: "{typography.card-title}"
    rounded: "{rounded.poster}"
    height: "72px"
  shelf-strip-hover:
    backgroundColor: "#1F2226"
  shelf-strip-selected:
    backgroundColor: "{colors.raised-hover}"
    textColor: "{colors.lilac}"
  quick-open-panel:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.ink}"
    rounded: "{rounded.panel}"
    width: "620px"
  quick-open-row-selected:
    backgroundColor: "{colors.raised-hover}"
    textColor: "{colors.lilac}"
    rounded: "{rounded.control}"
    height: "48px"
  smart-shelf-sheet:
    width: "680px"
  collection-picker:
    width: "520px"
---

# Design System: Mezzanine

## Overview

**Creative North Star: "Bias Light"**

Mezzanine is a dark room with one light source: the film you are looking at. A near-black graphite ground carries the interface; the focused title throws its own colour across it, the way a bias light washes a wall behind a television. Chrome has no hue of its own. Every colour on screen belongs to a film, its artwork or the room light derived from it. The single exception is one lilac, spent on the primary action and the current selection.

The system is quiet and precise. Type is SF Pro at small, exact sizes, mapped to macOS text styles so it follows the system Text Size setting; titles without a logo are set once, large and heavy, like a title card. Facts are numbers rather than adjectives, joined by " · ". Nothing floats in the middle of the window: text and messages sit on a 40 pt gutter, left-aligned, below the toolbar.

Native macOS 26 is the material. Liquid Glass belongs to the system chrome and to player controls; content is solid.

**Key Characteristics:**
- Graphite room, never pure black; the room light follows focus.
- One accent (lilac), two jobs: primary action, current selection.
- Focus is lift, shadow, lilac caption, room light and a play disc. No rings.
- Left-aligned on a 40 pt gutter; one ruled caption of facts under each title.
- Solid surfaces over art; glass only on toolbar, sidebar and player controls.
- Every key has a menu item; every hit target is the whole control.

## Colors

A matte graphite room, warm-white ink, one lilac. All other hue is borrowed from the films.

### Primary
- **Lilac** (`colors.lilac`): the primary capsule button (Play, Resume, Skip Intro, Sign In), and the title of the focused poster, which marks the current selection. Nothing else is lilac. On a screen it appears on the primary button and at most one caption.

### Neutral
- **Graphite** (`colors.graphite`): the room, the window background, the floor of the room light, and type set on lilac or on the play disc.
- **Raised** (`colors.raised`) and **Raised Hover** (`colors.raised-hover`): poster placeholders, the poster well, solid secondary buttons and their hover.
- **Ink** (`colors.ink`): primary type, icons, the progress fill, the play disc.
- **Ink Secondary** (`colors.ink-secondary`): captions, card meta, messages. About 7:1 on graphite and still AA over the room light.
- **Ink Tertiary** (`colors.ink-tertiary`): quiet supporting marks only. 0.62 alpha (it was 0.46, 4.3:1): 6.9:1 on graphite, 6.1:1 on Raised Hover, AA over room light up to about #434343; the strictest rooms need 0.66, which is Secondary.
- **Rule** (`colors.rule`): the 48 pt by 1 pt hairline above the hero caption, separators.

### Room light (derived, not tokenised)
The focused title's four UltraBlur corner colours, each mixed 25% back toward graphite, are laid on a 2 by 2 mesh gradient at 0.74 opacity (0.36 under Reduce Transparency). A graphite ramp (0, 0.12, 0.62 opacity, top to bottom) pulls the lower room back to a steady ground so shelves always read on dark. With nothing focused the room is plain graphite.

### Named Rules
**The Borrowed Colour Rule.** Chrome carries no hue. Colour comes from artwork and the room light; the only exception is lilac.
**The One Lilac Rule.** Lilac is for the primary action and the current selection. Not for links, badges, toggles or decoration.
**The Steady Floor Rule.** The room light fades to graphite toward the bottom; text and posters never sit on saturated colour.

## Typography

**Title Face:** Big Shoulders Display (OFL, variable weight, bundled), fallback SF Pro compressed heavy
**UI Face:** SF Pro (system)

**Character:** SF Pro stays out of the way; the title card face is tall, narrow and loud, and appears only where a film has no logo of its own.

### Hierarchy
- **Title card** (800, 92 pt, tracking -1, capitals, up to two lines, scales to 50%): the hero title, only when a title has no clearLogo. Also the sign-in wordmark at 72 pt.
Sizes are the defaults of the macOS text styles they map to (`Theme.Typeface`); they grow and shrink with Accessibility ▸ Display ▸ Text Size. Glyphs inside fixed-size discs keep point sizes.
- **Room message** (`.title`, 600, 22 pt): loading, empty and error headings.
- **Shelf title** (`.title2`, 600, 17 pt): the row heading on the gutter.
- **Card headline** (`.title2`, 600, 17 pt): Up Next, failure panels and picker headings.
- **Reading** (`.title3`, 400, 15 pt): a title's summary and tagline on the detail page.
- **Body** (`.body`, 400, 13 pt): hero summary (ink at 86%, four lines, 560 pt measure), message detail (480 pt measure), the editor's quiet note.
- **Button** (`.body`, 600, 13 pt): capsule labels.
- **Caption** (`.body`, 500, 13 pt, tabular figures): the hero's ruled caption and fact lines.
- **Card title** (`.body`, 600, 13 pt): under posters and on shelf strips, one line.
- **Card meta** (`.callout`, 400, 12 pt, tabular figures): "26 min left", "S2 E3", year, season count, a strip's source line, a Quick Open row's caption and key hint.

### Named Rules
**The Title Card Rule.** Big Shoulders is used at weight 800, in capitals, for a title with no logo, and nowhere else in the UI.
**The Numbers Rule.** Captions state facts in tabular figures, separated by " · ". Examples: "2019 · 1 h 38 min · 4K · HEVC · E-AC-3 5.1 · 26 min left". Codecs read H.264, HEVC, AV1, E-AC-3, TrueHD, DTS; channels 2.0, 5.1, 7.1. No adjectives.

## Layout

A single content column starts on a 40 pt gutter (`spacing.gutter`); hero text, shelf titles, shelf posters, grids and room messages all align on it. The hero sits at the bottom of a block 360 to 560 pt tall (48% of window height), its text column at most 62% of window width, its backdrop filling the right 74% and dissolving left into the room and down into the shelves. Details expand downward and push the shelves; they never grow up under the toolbar.

Shelves are horizontal rows of 150 pt posters (2:3) at 20 pt spacing, 14 pt below the shelf title; vertical rhythm between hero and shelves is 32 pt. Library and search are adaptive grids: 110 to 260 pt columns (per-library, remembered), 20 pt column gap, 32 pt row gap, 40 pt side padding. Room messages are left-aligned on the gutter, 48 pt below the top, never centred.

Space scale: 4, 8, 14, 20, 32, 48.

While editing, the hero is gone and shelves are strips stacked at 8 pt on the same gutter, at most 980 pt wide (see Edit Shelves). A library's Shelves layout uses Home's column unchanged.

## Elevation & Depth

Depth is tonal plus the room light: graphite ground, raised surfaces one step lighter, posters standing on soft black shadows. Shadows respond to focus; they are not decoration at rest. Liquid Glass is reserved for system chrome (toolbar, sidebar) and the player's controls, tinted black over media. Content never gets glass.

### Shadow Vocabulary
- **Poster at rest** (`black 30%, blur 8, y 4`).
- **Poster focused** (`black 60%, blur 22, y 14`): with a 1.045 scale from the bottom edge (cards, 1.04 in grids) and a 4 pt lift.
- **Play disc** (`black 35%, blur 6, y 2`).
- **Player glass** (`glassEffect regular, tint black 55%`): controls over the picture only.
- **Strip selected** (`black 35%, blur 10, y 4`): the soft lift under the selected shelf strip.
- **Strip dragged** (`black 60%, blur 22, y 14`, 1.02 scale): the poster-focused shadow at a strip's size.
- **Quick Open panel** (`black 50%, blur 30, y 16`) over a black 35% scrim.

### Named Rules
**The Glass Is Chrome Rule.** Liquid Glass appears only on toolbar, sidebar and player controls. Never on posters, captions, panels or messages.
**The No Bleed Rule.** No translucent panels that let content show through behind text.

## Shapes

Continuous (squircle) corners. Posters and stills 12 pt, controls 8 pt, badges 4 pt; buttons and the play disc are full capsules and circles. Posters are clipped to their corner; the progress bar is a 3 pt capsule inset 10 pt, riding up to 54 pt when the play disc is shown. The only line is the 1 pt hairline over the hero caption.

## Components

### Buttons
- **Primary:** lilac capsule, graphite label, 34 pt high, 18 pt side padding. Pressed: 82% lilac, 0.97 scale in 0.16 s. One per screen. Whole capsule is the target.
- **Secondary:** solid raised capsule (`raised`, `raised-hover` on hover or press), ink label, 34 pt high. Never translucent over art.
- **Play disc:** 34 pt solid ink circle, graphite play glyph, bottom-right of a focused poster, inset 10 pt. The pointer's route to play; fully clickable.

### Poster card (shelf and grid)
Poster, then title (card title) and one line of facts (card meta). The pointer lifts the poster at once (spring 0.18); focus, by arrow keys or by the pointer resting 120 ms: the poster lifts, shadow deepens, title turns lilac, the play disc fades in, and the room light follows. No ring. Single click focuses; double click or Return opens the title's page; Space or the play disc plays. Watched titles carry a quiet hueless check in the top-right corner (graphite disc, ink check), never a colour. Hovering never scrolls; only keyboard moves scroll to the focused card. Pointer cursor stays the arrow, not the pointing hand.

### Hero
Backdrop right, logo or title card left at the bottom of the block, one 48 pt hairline, one caption line, then Play (primary) and Details (secondary). Title change crossfades in 0.32 s; Home prefetches every shelf title's backdrop and logo so the swap never waits on the server. Details toggle with I.

### Navigation
Native sidebar (system glass): Home, Continue (up to three 28 × 42 posters with progress hairlines), Libraries (disclosures with counts), Pinned, On This Mac, then the server line and profile. Artwork is its only colour; counts are quiet badges; empty sections and zero counts don't show. Native toolbar with search (prompt "Titles, people, collections"), Surprise Me and Activity on every page (Activity is still when idle), All / Films / Shows on Home, Sort menu and a poster-size slider in libraries. Selection uses the system selection tinted ink. Dark scheme forced.

### Room message
Heading, detail, optional small spinner; left-aligned on the gutter below the toolbar.

### Player stage
Opens from the hero or poster frame, then fills the window; the room light drops to 0 over 0.6 s. Controls (close, title and transport panel) are Liquid Glass tinted black; scrub bar is ink capsules. Skip Intro and Skip Credits are primary buttons sliding in from the trailing edge. Subtitles are 26 pt semibold white with a black shadow.

### Edit Shelves
Home edits in place: the owner's shelves fold into strips he can grab, and fold back into posters when he is done. Same world, no new colour; strips are solid.

- **Strip anatomy:** 72 pt tall, 12 pt continuous corners, 14 pt side padding, on the gutter, 8 pt between strips. Left to right: grip (three lines, tertiary, secondary on hover; open-hand cursor), title (card title) over a source line (card meta: "Plex · Continue Watching", "Collection · IMDb Top 250 · 44", "Smart · Unwatched · Comedy · 1990s"), a peek of the shelf's first five posters (32 × 48, 4 pt corners, 4 pt apart), a small show-on-Home switch, a ⋯ menu (rename, move, edit rules, remove). The whole strip is the target; no focus ring.
- **States:** solid raised at rest; hovering lightens it halfway to raised-hover, so hover is always lighter than rest and darker than selected; selected = raised-hover fill, lilac title, soft lift (`Strip selected`). Hidden = title at 60%, source line ink-tertiary, peek desaturated at 45%. Dragged = raised-hover, 1.02 scale, the poster shadow (`Strip dragged`), spring 0.18.
- **The fold:** each strip's five peek posters are the shelf's first five posters, matched in geometry between the poster row and the strip (spring 0.26, no bounce). Reduce Motion: a 0.2 s crossfade.
- **Chrome:** a quiet one-line note on the gutter ("Drag to reorder. Hidden shelves stay here, dimmed."); Restore Default Shelves… beside it, which asks first ("Restore the default shelves?") and says Undo brings the rows back. The last strip is Add Shelf: a dashed 1 pt rule outline, a + and a menu (a Plex row not yet on Home, Collection…, Playlist, Smart Shelf…). Plex rows missing on the current server stay as a strip "Not on this server".
- **From a library's other layouts:** Edit Shelves (and ⌘E) is always live in a library's toolbar; in Posters, Wide or List it switches the library to Shelves and opens the editor there, never a dead greyed button.
- **Toolbar:** "Edit Shelves" becomes a prominent lilac "Done" while editing (Home and each library's Shelves layout); the window subtitle reads "Editing shelves". Done is the screen's primary action.
- **Undo:** every change (move, hide, rename, remove, add, rule edit, restore) is one ⌘Z step with a named Undo item, and is announced to VoiceOver.
- **Keys:** ↑/↓ select; ⌥↑/⌥↓ move the shelf; Space shows or hides; Return renames or edits the rules; ⌫ removes; Esc or ⌘E finishes. They are View-menu items: Edit Shelves / Done Editing Shelves (⌘E), Move Shelf Up, Move Shelf Down, Show or Hide Shelf (Space), Rename Shelf… (Return), Remove Shelf (Delete); File has New Smart Shelf… (⌘N) and Add Collection…. Every key has a pointer path: drag, switch, ⋯ menu, Add Shelf.

**The Fold Rule.** Editing changes the same objects in place: shelf rows fold into strips by matched geometry and back, with a crossfade under Reduce Motion.

### Smart shelves
A native sheet, 680 pt wide, opened from Add Shelf, ⌘N or a strip's Edit Rules.

- **Form:** Name (placeholder is the automatic name), From (libraries pop-up) and Show (kind), then "Titles that match all of these": rule rows ANDed, each a field pop-up, its value control and −/+; Sort by and Show up to pop-ups; a 1 pt rule; the live preview. Cancel and a lilac Add Shelf (Save when editing).
- **Fields:** Genre (is or is not), Decade, Years (between), Watch state, Added within, Minimum rating, Resolution, HDR or Dolby Vision, Channels (5.1 or more, 7.1), Collection, Person.
- **Preview:** up to ten 52 × 78 pt posters and a count in card meta: "38 titles", or "24 of 1,145 titles" when the size limit cuts it short. It refreshes as rules change (the local index answers in milliseconds). Empty: "Nothing in your library matches yet."
- **Scroll:** rules scroll inside the sheet past 280 pt.
- **Collection picker:** "Add a Collection", a 520 × 560 pt sheet of collections with a 24 × 36 thumbnail each, chosen by pointer or keys.

### Search panel
Typing in the toolbar field opens a solid raised panel (560 pt, panel radius, rule border, deep shadow) hanging under the field at the trailing edge, over a light scrim (black 28 %); the page stays put. Groups: Titles (28 × 42 poster, title with the typed words set bold, "Show · 2009 · TV Shows"), People (chips with a round photo; choosing one narrows the search to their titles), Episodes (64 × 36 still, "South Park · S3 E5"). Footer: "See all N results for “…”", which opens the full results grid, and the key hints. Selection is the raised-hover fill and a lilac title. Keys while the field has focus: ↓/↑ move, Return opens, ⌘Return plays, Esc closes the panel (a second Esc clears the field); a click outside closes it.

### Quick Open
⌘K opens a command panel over the content; Esc, a click on the scrim, or ⌘K again closes it.

- **Shape:** solid raised panel, 620 pt wide, 16 pt corners, 1 pt rule border, left-aligned on the gutter 14 pt under the toolbar, never centred. A black 35% scrim covers the window; the panel has no glass and nothing shows through it.
- **Anatomy:** a 52 pt search field, a 1 pt rule, then a list up to 420 pt tall in sections: Continue (Resume <title>), Titles (28 × 42 thumbnail, title, ruled caption), Actions (Edit Shelves, New Smart Shelf…, Play Next Episode of <show>), Go To (Home, each library, Settings, with their ⌘ keys as captions). An empty query shows Continue and Go To.
- **Rows:** 48 pt minimum, 8 pt corners. Selected = raised-hover fill, lilac title, and a key hint at the trailing edge in ink-tertiary ("↩ Open · ⌘↩ Play" on a title, "↩ Play", "↩").
- **Keys:** ↑/↓ select, Return runs, ⌘Return plays a title, Esc closes. The selected row is announced to VoiceOver.

### Motion
- **Light** crossfades: ease-out 0.32 s.
- **Objects** (scroll, details, stage): spring, response 0.26, no bounce. **Pointer lift:** spring 0.18, immediate on hover. **Stage:** opens 0.34, closes 0.3.
- **Quick** state changes: ease-out 0.16 s.
- **Hover dwell** before the room and hero follow: 120 ms (the card itself lifts immediately).
- **Reduce Motion:** objects become a 0.2 s crossfade, no lift or scale; light keeps crossfading. **Reduce Transparency:** room light drops to 0.36.

### Keyboard
Arrows move focus and scroll (← at the first column returns to the sidebar; Home/End jump); Return opens, Space plays; I toggles the summary on Home; ⌘[ or Esc goes back; ⌘↑ goes to the enclosing folder; ⌃⌘1–⌃⌘5 switch layout; ⌘F searches; ⌘K opens Quick Open; ⌘E edits shelves (⌘N adds a smart shelf while editing); ⌘[ and ⌘] go back and forward; ⌘1 Home, ⌘2 to ⌘9 libraries (Go menu); ⌘= and ⌘− resize posters. In the player: Esc closes, Space or K pauses, J and L seek 10 s, arrows seek 10 s, S or Return skips, F toggles full screen. Every key is also a menu item.

## Do's and Don'ts

### Do:
- **Do** keep chrome hueless; let artwork and the room light supply colour.
- **Do** use lilac (`#A08CFF`) only for the primary action and the current selection.
- **Do** show focus as lift, shadow, lilac caption, room light and play disc.
- **Do** make the whole button the hit target (capsule, disc, card).
- **Do** use solid raised surfaces for secondary controls and anything over art.
- **Do** left-align messages and text on the 40 pt gutter, clear of the toolbar.
- **Do** write captions as facts in tabular figures joined by " · ", with a hairline above.
- **Do** crossfade light at 0.32 s, move objects with spring 0.26 and no bounce, and fall back to crossfade under Reduce Motion.
- **Do** give every shortcut a menu item.
- **Do** show selection on a strip or a Quick Open row as raised-hover fill and a lilac title, with lift only on strips.
- **Do** ask before Restore Default Shelves, and make every shelf change one ⌘Z step.
- **Do** add a 2 pt ink outline to the focused card under Increase Contrast, and only then (`contrastFocusOutline`).

### Don't:
- **Don't** put Liquid Glass on content; toolbar, sidebar and player controls only.
- **Don't** draw focus rings or use system focus effects on content.
- **Don't** use translucent panels with content bleeding through behind text.
- **Don't** centre or float content in the window; no centred empty or loading states.
- **Don't** use the pointing-hand cursor on cards.
- **Don't** scroll on hover; only keyboard moves scroll.
- **Don't** add a second accent, a coloured badge, or tint chrome with a film's colour.
- **Don't** use Big Shoulders for anything but a logo-less title card.
- **Don't** centre Quick Open or let the scrim-covered content show through the panel.
- **Don't** hide a shelf by deleting it; hidden strips stay, dimmed, so they can come back.

## Library layouts

- **Posters** (2:3, density 110–260 pt), **Wide** (16:9 backdrop with the clear logo at bottom-left), **Shelves** (⌃⌘5; the library's own Home: Plex's hubs for that library by default, shelves of 150 pt posters, edited with the same Edit Shelves and ⌘E, layout kept per server and profile; Filter, Sort and Poster size are disabled here, not removed; an Edit Shelves item joins the toolbar), **List** (56 pt rows: 32×48 poster, title, then right-aligned tabular columns Year · Length · Rating · Quality), **Folders** (personal-media libraries: one click opens a folder; rows carry "N sections · M videos").
- The toolbar item set is constant across layouts (Layout · Filter · Sort · Poster size); items that don't apply are disabled, never removed, so nothing shifts.
- Filters live in one menu (Watch State, Genre, Decade, Resolution as single-choice submenus showing their value; HDR and 5.1 or More as toggles). Active filters show as removable chips under the toolbar with Clear All pinned at the end.

## Onboarding

A solid graphite column (40 %) beside a wall of the library's own posters (edge to edge, under the title bar). The MEZZANINE wordmark sits at a fixed 38 % height; each step's content grows below it. Cells resolve blur-to-sharp in a diagonal sweep as the index reads; the room light takes a new poster's colours every 4 s (held still under Reduce Motion). The window hides its title (buttons stay) during onboarding and hides all chrome while a film plays.

## Player (Bare Picture)

- The film fills the window; chrome shows on pointer movement or any key and hides after 2.5 s (never while paused, a panel is open, or VoiceOver runs). The cursor hides with it.
- Top-left: the title's clear logo (≤ 300 × 84 pt, soft shadow) with the episode line (S3 E10 · Title) under it; text title when there is no logo. Top-right: round dark-glass close (40 pt).
- Bottom: elapsed and remaining times (card meta, tabular) sitting just above a 2 pt edge scrub (ink 30 %, played ink, intro/credits ink 50 %); it thickens to 6 pt under the pointer with a glass time tooltip. While paused, a small "Paused" label leads the time row (bottom-left, never centred).
- Bottom-right icon row (40 pt dark-glass circles): AirPlay (native path), Picture in Picture, ⋯. Skip sits to the left of the row, never on it.
- ⋯ opens a 360 pt panel: a solid graphite body (95 %) over a glass rim with a 1 pt rule border, so a bright frame never shows through the rows. Audio, Subtitles, Sound, Speed rows with current values; each opens in place with a back header (Esc steps back). Long track lists scroll inside the panel (≤ 260 pt). Subtitles include Find Subtitles… (Plex's OpenSubtitles search, saved to the server), size 60–200 %, background box, timing ±0.1 s.
- Skip Intro / Next Episode / Skip Credits: the only full button, lilac, with a fill that drains as the marker plays. Auto-skip rules can skip silently (a "Skipped intro" readout confirms).
- Up Next: at the final credits marker (else 30 s before the end) the picture shrinks to its own aspect ratio (Plex width × height) on the 48 pt gutter, rounded 16 pt, width capped so it never meets the card (window − 380 − 3 × 48). The card (380 pt: still 380 × 214, title, three lines of synopsis, Play Now with countdown ring, Hide, "Starts in N s") shares the picture's top edge on the same 48 pt inset; the pair is centred vertically. All other chrome hides while it shows, except close. Reduce Motion: the same layout, reached by a 0.25 s ease instead of the spring. Still Watching? replaces it after N episodes or H hours.
- The video is an AppKit layer: rounding is painted over it in the stage black (`PictureCorners`), not clipped. Files with letterboxing baked into a 16:9 frame show their bars inside the rounded picture.
- Transient glyphs (play, pause, ±10) flash centred in a 70 pt glass circle for 0.65 s; sound changes show a corner readout with a volume bar to 400 % and a tick at 100 %.
- Click toggles play; double click toggles full screen.

## New-episode notifications

- One notification per show: "New episode of Severance" / "3 new episodes of Severance", body "S2 E10 · Cold Harbor" or "S2 E8–E10", the show's poster attached, grouped by show. More than six shows at once: five, then "New episodes of 4 more shows" naming them. Only shows being watched (an episode seen in the past year); the first check per profile only sets the mark, and the mark waits while the permission prompt is unanswered.
- Banners only, no sound (the app asks for alerts alone). While a film owns the window they go straight to Notification Centre. Clicking one brings Mezzanine forward and opens the show's page; if a film is playing, the page opens when it closes (and after a cold launch, once the library is open).
- Settings ▸ Playback ▸ New episodes. Unanswered prompt: "Mezzanine hasn't been allowed to post notifications yet." with Allow Notifications…; turned off in macOS: says so with Open Notification Settings…. The status re-reads whenever Mezzanine comes forward.

## Google Cast

- The player's bottom-right row has a Cast button (a TV with waves; filled while casting) beside AirPlay. Its menu works like AirPlay's picker: a "Play On" section with This Mac and every TV on the network, the current one checked; picking a TV moves the film there, picking This Mac brings it back. With no TV found yet it says "Looking for TVs…" and names the Local Network permission. Help and VoiceOver value: "Play on a TV", "Connecting to …", "Playing on …". Playback ▸ Play On mirrors it (with "No TVs found").
- Casting: the Mac pauses and the picture steps back under a graphite veil; on the gutter, left and low (never centred): "Playing on Family room TV" (caption), the title (28 pt bold), the episode line, a 3 pt ink position line with "10:20 of 2:59:53", then Pause/Play (lilac primary), Stop Casting (bordered) and the key hint. The player's own controls (close, Cast, AirPlay, ⋯) stay above it; the Mac's paused time, scrub and subtitles hide. Space, ←/→ (and ⇧ for a minute) and ↑/↓ (TV volume) drive the TV.
- Connecting: a small spinner, "Connecting to Family room TV…" and Cancel (back to the Mac). Connection, failure and the start of playback are announced to VoiceOver.
- Stop Casting returns the film to the Mac at the TV's position; closing the player or quitting stops the TV. A failure says why on the same panel with Resume on This Mac (lilac; also Space) and Try Again.
- The position line is a control: click to seek the TV; VoiceOver adjusts it 10 s at a time. The key hint names the keys as currently bound. Keys the TV can't take (tracks, picture, frames) show "Not while casting · Stop Casting first"; ↑/↓ show "TV volume 40 %".
- The TV fetches Plex's HLS of the title with a short-lived token (never the account token). It first gets the file's own video and sound re-packaged; a TV that refuses them gets H.264 with stereo AAC from Plex instead, and keeps getting it (remembered per TV). An episode that ends on the TV hands over to the next one there when Up Next autoplay is on.

## Staying awake

- While a video plays (full player or the corner tile, loading and seeking included) the display and the Mac stay awake; paused, closed or casting, they dim and sleep as usual. Nothing to set.

## Mini player

- The owner's pick: the film shrinks into the corner of the window (not a separate window; Picture in Picture already floats over other apps). ⌥M, the player's bottom-right row (next to PiP) or Playback ▸ Mini Player.
- A 340 pt tile at the film's shape, bottom-right on the 24 pt inset: square corners with a 1 pt rule (the video is an AppKit layer; rounding can't be painted over browsing content), a deep shadow, a 2 pt ink progress line along the bottom. Hover (or pause) shows the title line and dark-glass play/pause, expand and close; a click grows it back into the player from where it sits.
- The window is the library again around it: toolbar, sidebar, search, Quick Open. Bare player keys stay off; ⌥M expands; the Playback menu's play, skip, volume and next-episode items act on the tile (the rest expand first). The tile's buttons stay in the accessibility tree while hidden (Full Keyboard Access reaches them); VoiceOver meets one button, "Mini player: <title>", valued "Playing, 10:20 of 52:00", with Expand Player, Play/Pause and Close Player actions. The end of a film in the tile is announced. Casting can't shrink to the tile (the button hides while casting). Choosing another title to play opens the full player; the next episode autoplays in the tile when Up Next autoplay is on, otherwise the tile closes at the end. Profiles can't be switched while it plays.

## Detail page

- Hero: full-width backdrop dissolving into the room, clear logo (≤ 620 × 170 pt), ruled caption, tagline, then Play/Resume (lilac; on shows "Resume S2 E4"), Trailer, and Mark Watched. On shows and seasons the button names its scope ("Mark Show Watched") and confirms first, because it changes every episode.
- Progress under the hero buttons always carries its caption: "S2 E4 · 26 min left" (shows) or "26 min left" (films).
- Episode rows: one click plays (pointer-first), focus follows the click; the still's progress runs flush along its bottom edge (3 pt on a dark track) so the hover play disc never sits on it. Watched episodes wear the posters' ✓ badge on the still (dimmed a little) and lead their caption with "Watched".
- Keys: ↑/↓ walk the page section by section (hero, about, episodes, cast, extras, related) and episode by episode inside the list; ↑ from the first episode returns to the hero. ⌥←/⌥→ change season. Return plays the focused episode, Space plays the primary title. W toggles the focused episode, else the episode Play would start; never the whole series from a key.
- Scrolled-to sections land with a 24 pt lead under the toolbar.

## Player keys

- Every player key is rebindable (Settings ▸ Shortcuts: click a key, press the new one; ⌫ removes, Esc cancels) and is a Playback menu item showing its current key. Defaults: Space/K play-pause · ←/J, →/L 10 s · ⇧←/⇧→ 1 min · ⌥←/⌥→ or Page Up/Down chapters · , . frames · [ ] speed · S skip · N / ⇧N next / previous episode · ↑ ↓ volume · M mute · D dialogue · ⌥N night · A audio track · C subtitle track · ⇧C subtitle options · G / H subtitles ∓0.1 s · F full screen · ⌥P PiP · O options panel · I playback info.
- Fixed: Return skips (or plays Up Next now), Esc backs out one layer, 0–9 jump to 0–90 %, ⌘⇧S snapshot (Pictures ▸ Mezzanine, and the clipboard).
- Keys reach the player through `PlayerKeyRouter` before the menus, so a letter typed into a field (Find Subtitles) always types. With Full Keyboard Access, Space/Return/arrows drive a focused control first.
- Feedback: a top-right readout names what changed ("Subtitles: English (SDH)", "Chapter 3 · Title", "1.25× speed"), announced to VoiceOver.
- Playback info (I): a solid graphite card top-left under the title mark — route, video, decoder, audio path, output device and profile, volume, start and seek times.
- Scrub hover: a 200 pt frame preview above the bar (the engine's cached segments near the playhead, a second reader's nearest keyframe elsewhere), with the chapter name and time; chapter starts are small gaps in the bar.
- Help ▸ Keyboard Shortcuts (⌘/) lists every key, read-only, with Change Keys… into Settings.
- Picture size (Z cycles; ⋯ ▸ Picture; Playback ▸ Picture Size): Fit (the whole picture), Fill (fills the window, edges cropped), Zoom (133 %, for black bars that are part of the picture). Subtitles stay inside the window. Kept per film, and per show for its episodes. Up Next always shows the whole picture.
- The Playback menu is always there, dimmed with no film open: transport, Jump To ▸, Speed ▸, episodes, Audio and Subtitles ▸, Sound ▸, view items, Close Player, and the output's Sound Profile ▸. Bare-letter keys exist only while a film plays in the key window, so typing in Settings or a sheet never reaches the player. Closing the window stops the film.

## Delivery (direct play first)

- Mezzanine always plays the original file. If it won't open, it asks Plex to remux it (streams copied into HLS), then to convert it, and says so once ("Direct play failed · remuxed by the server").
- ⋯ ▸ Quality: Original (the server does no work), Original converted, and caps for slow links (20 / 12 / 8 Mbps 1080p, 4 / 2 Mbps 720p). Switching keeps the position. Playback info names the delivery.
- The failure panel offers Convert on the Server while the original was playing.
- Multi-version titles (rare here): Version menu beside Play on movie pages; Play Version in an episode's context menu.
- Plex has no transcode profile for platform "macOS": transcode URLs carry `X-Plex-Client-Profile-Name=Generic` plus Mezzanine's target (HLS/MPEG-TS, H.264/HEVC, AAC/AC-3/E-AC-3), and a decision request precedes `start.m3u8`. Closing (or quitting) stops the session.

## Artwork picker (M8)

- Choose Poster… / Choose Background… from a poster's context menu (films, shows, seasons) and the ⋯ button beside the detail hero's actions. One sheet, 860 × 640, solid graphite; Poster | Background segmented control top-right.
- A grid of every picture Plex offers (agents such as TMDB and Fanart.tv, uploads such as Kometa's, the title's own folder): 132 pt posters or 236 pt backgrounds, each with its source as card meta. The picture in use carries the hueless check; the selection lifts (1.04, poster-focus shadow) and its caption turns lilac. Arrows move, Return or a double-click uses it, Esc cancels.
- Apply to: **Mezzanine only** (default; a local choice per server and profile, nothing on the server changes) or **The Plex server** (every app; tools like Kometa may replace it on their next run). The default button names the destination ("Use Poster on Plex Server"); a double-click applies only for Mezzanine; after a server write the sheet stays open and says what it replaced ("Before: Uploaded."). "Remove Mezzanine’s Choice" shows the server's picture again.
- The grid is one keyboard stop (arrows, Home/End); cells read "Fanart.tv poster, 3 of 109" with a Use action for VoiceOver. View ▸ Choose Poster… ⌥⌘P and Choose Background… ⌥⌘B act on the open title page.
- Provider pictures load from Plex's own small renditions; server files go through the server's photo transcoder. The token never leaves the server's host.

## Profiles (M9)

- Every profile shows its plex.tv avatar: round in the sidebar footer and beside each name in the profile menus (pre-rendered round images, since menus can't clip).

- Plex Home profiles each keep their own index, Continue Watching, watched marks and shelves.
- Sidebar footer: the current profile's avatar and name with a ⌃⌄ chevron; a click opens the profile menu (current one checked, "(PIN)" on protected ones). Mezzanine ▸ Switch Profile holds the same menu. Disabled while a film plays.
- A protected profile asks for its PIN in a 400 pt sheet (avatar, "Switch to Name", secure field, Cancel / Switch); a wrong PIN says "That PIN didn’t match." and clears the field. Switching returns to Home.

## Post-play (films)

- At a film's credits (the final credits marker, else 30 s before the end) the picture shrinks exactly as for Up Next and a 380 pt card offers what to watch next: Plex's first related row's name as the heading (card meta), six films on a 3 × 2 grid of 116 pt posters (unwatched first), then Watch Again and Keep Watching Credits (secondary). No countdown: films never autoplay.
- Arrows choose (3 per row), Return or a click plays, Esc keeps the credits; the selection lifts with a lilac title. Only a moving pointer selects. At the end of the film the card stays until you choose or close.
- Settings ▸ Playback ▸ Films: "Suggest what to watch next at the credits" (on by default).

## Downloads (M11)

- Sidebar ▸ On This Mac ▸ Downloads (Go ▸ Downloads ⌥⌘L). By Title (owner's pick): a 320 pt column of downloaded titles (32 × 48 poster, name, one meta line: "6 episodes · 4.2 GB", "Downloading · 2 files · 1.1 of 2.3 GB · 3 min left", "Paused · 42 %") and the selected title on the right.
- The arrival line: while anything downloads, a 2 pt ink line runs the row's width at its progress; when everything is here it shrinks into the app's 48 pt hairline. No colour, no checkmark. File rows use the same ink line.
- Selected title: a 200 pt backdrop dissolving down and left into the room with the clear logo (or the title), the ruled caption ("1 episode · 62.3 MB · Original quality"), Keep Downloaded (Off, Next Unwatched Episode, Next 3/5/10 Unwatched Episodes) for shows, file rows (one click plays a finished file; Play / Pause / Resume / Retry and Remove as 34 pt raised circles), and Remove Downloaded Episodes… / Remove Download….
- Title pages: Download (films and episodes) becomes "Downloading 42 %" then "Downloaded", each a menu (pause, resume, retry, cancel, Remove Download…); shows offer Next Unwatched Episode / Next 3 / Next 5, All of the season on screen, and Keep Downloaded. Episode rows carry a hueless download mark. File ▸ Download ⇧⌘D, File ▸ Remove Download… ⌘⌫.
- Removing a finished download always asks, once, app-wide; the files go to the Trash. Cancelling an unfinished one is immediate.
- Files: Movies ▸ Mezzanine ▸ "Show/Show S05E03 Title.mkv" or "Title (Year).mkv", with poster, backdrop, clear logo and sidecar subtitles beside each. A downloaded copy always plays instead of the server's ("Downloaded copy" in Playback info).
- Offline (Plex unreachable, something downloaded): the sidebar shows only Downloads with a quiet Offline note and Try Again; search goes away; downloads play from their saved details. Positions watched offline are sent to Plex when it's back.

## Find Subtitles

- The ⋯ panel's Find Subtitles page (⌥F) lists what every source finds as it answers: a caption line "Searching Plex, OpenSubtitles and Addic7ed…" with a small spinner while any are out, then rows of release name and one detail line ("Matches this file · English · Addic7ed · SDH · 214 downloads"). The language appears only when two are searched. No colour, no badges: "Matches this file" leads the line and those rows sort first.
- Choosing a row loads it, selects it and returns to the Subtitles list, which opens scrolled to the track in use. A source that fails says why in one caption line ("Subdl: the API key was refused."); nothing blocks the rest.
- The page ends with Subtitle Sources… (the searched languages as its value), opening Settings ▸ Subtitles. Without the free keys, a caption says what they add.
- Settings ▸ Subtitles: Find Subtitles (language, also search in), Sources (Plex and Addic7ed toggles with one-line explanations; OpenSubtitles.com and Subdl rows with Set Up… / Edit…). Keys are typed in a small sheet (SecureField, Check, Done), never on the main form.

## On-device subtitles (M12)

All three run on this Mac (SpeechAnalyzer, Translation): the audio and the text are processed here and never sent anywhere. They live in the ⋯ panel's Subtitles page, each with a key and a Playback menu item, and report through the top-right readout ("Subtitles · …", "Timing · …", "Speech model · …").

- **Generate from Speech** (⌥G; value "English speech"): writes subtitles from the dialogue (the centre channel of a 5.1 mix, else the downmix), read about 10 s ahead of the picture from audio the engine already holds, so lines are ready before they're spoken. They appear as a track, "English · Generated", whose detail line says where they stand: "Downloading the speech model · 40 %", "From the dialogue · written to 42:10 · writing ahead". The row turns into Stop Generating, which puts back the subtitle shown before and keeps what was written; a failed start does the same. Kept per title (Application Support ▸ Mezzanine ▸ Subtitles ▸ server ▸ title ▸ generated.srt) and back on screen next time if it was on; the next episode of the same show keeps generating. Lines follow subtitling practice: at most two rows of about 42 characters and about 6 s, broken at sentence ends and pauses, never leaving a phrase's last word alone; word starts are tightened so lines land on the voice.
- **Translate to <language>** (⌥T): a switch row (the whole row flips it; the switch is hueless). Any text subtitle in another language (generated ones included) shows in the first Find Subtitles language, translated a minute and a half ahead and swapped in line by line; speaker-dash lines keep their dashes. Kept across titles. The caption under it is the state: "Preparing translation…", "Translated on this Mac · a minute ahead", "Already in English.", "Picture subtitles can't be translated.", or a problem note with Translation Languages… (System Settings ▸ Language & Region). A refused pair is retried when the subtitle or its language changes. The system asks to download a language pair the first time.
- **Match Timing to Speech** (⌥H): under the Timing stepper. While the film plays it listens (value "Listening…", "6 lines matched", "Paused · play to match") and sets Timing so the lines land on the words: by the words when the subtitle and the speech share a language, else by sliding the lines along the spans where someone is talking. A seek starts the listening over. Stops after a good fit or about 2.5 minutes of dialogue ("Not enough dialogue to match."). When it can't run, the row is disabled and its value says why ("Already in time", "Needs a subtitle", "Picture subtitles"); the menu item is disabled the same way.
- Readouts: a running model download or match holds the readout until it ends; problems stay 5 s and their detail stays in the panel as a problem note (symbol, not colour). Menu: Generate and Match are actions whose titles swap to Stop…; Translate is a checkmark naming its language.

## App icon

- "The balcony": a lit screen seen over the mezzanine's rails, the sun going down behind the first one. Graphite ground, film light from violet to amber (the room light of this system), light caught along both edges, thick in the middle and gone at the sides. The rail is frosted glass that bends the screen's light. No play sign, no letter. The owner's pick (2026-11-24) over an M, a bias-lit screen and the previous glass stack, so that the icon and the website are the same room.
- `Scripts/make-icon.py` draws it: `Mezzanine/AppIcon.icon` (Icon Composer document, filled SVG paths only) and `design/icon/mezzanine-icon.svg` (the same drawing with named layers; open it in Affinity). Four groups, the Icon Composer maximum, front to back: ledge, rail, screen, light. Light layers aren't glass. The glass settings were tuned in Icon Composer 27.2 and copied into the script; tune there, then copy back.
- Tinted and Clear styles replace the screen's colours with a plain light ramp.
- Check with `ictool Mezzanine/AppIcon.icon --export-image --output-file out.png --platform macOS --rendition Default|Dark|TintedLight|TintedDark|ClearLight|ClearDark --width 512 --height 512 --scale 1` (inside Icon Composer.app ▸ Contents ▸ Executables), with `--design-generation 26` and `27`. At 16 px it reads as a glowing screen over two dark bands.

## Updates (Sparkle)

- Mezzanine ▸ Check for Updates… sits under About (app menu convention); disabled while a check runs. Release builds only.
- Settings ▸ Updates (`app.badge`): Version "0.2.0 (57)", Check for updates automatically, Download and install updates automatically (subtitle: installs the next time you quit; off when checking is off), a Ready row when an update is waiting for the film to close, Last checked (relative), Check Now. Footer: where updates come from and that they're signed. Debug builds show the version and "This is a development build. It doesn't update itself."
- Never over a film: a scheduled update alert waits while the player owns the window and comes forward when it closes. By default updates download silently and install on quit, so there is usually no alert at all.
- Sparkle's own windows (update found, progress, release notes) are the standard ones; the release notes carry a small stylesheet (system font, `color-scheme: light dark`).

## Installer window (DMG)

- 640 × 440 pt Finder window, icon view, no toolbar or sidebar: the app at (170, 220), Applications at (470, 220), 128 pt icons, a lilac arrow (#7C68E8) between them, a soft lilac glow behind the app (the bias light). "Drag Mezzanine into Applications" (15 pt semibold) and "Updates arrive by themselves after that." (12 pt, 60 %) top-left on the 40 pt gutter.
- The wall is light (#F5F4F7 → #E4E3E9), not graphite: Finder draws icon labels dark over a background picture in either appearance, and Finder's own tab and path bars can cover the bottom of the window, so the words sit at the top. Generated by `Scripts/dmg/make-background.swift` (1x + 2x, joined with `tiffutil -cathidpicheck`).

## Remote control (Plex Companion)

- Mezzanine appears in the Plex apps' player list (iPhone, Android, Plex Web) under the Mac's name (System Settings ▸ General ▸ Sharing; Debug builds add "(Debug)"). Picking it there and playing a title opens the player here, in front, at the time the phone asked for (or the resume point).
- The phone's controls act on the player: play, pause, seek, ±30/15 s steps, next and previous episode, volume (0–100 % of Mezzanine's volume), audio and subtitle tracks, stop (closes the player). The phone's timeline follows every second while playing.
- Settings ▸ Playback ▸ "Plex apps can control Mezzanine" (off by default since the Plex mobile apps stopped casting to Plex players), with "Last controlled by <app>" and any problem (a title from another server, or the port couldn't open).
- Only titles from the signed-in server play; another server's titles are refused with a note in Settings.
- The Plex mobile apps list only players on the account's plex.tv device list, so Settings has a "Plex mobile apps" row: **Show in Plex Apps…** opens Plex's approval page in the browser (the sign-in page, for Mezzanine's player identity); while waiting, a small spinner and Cancel; then "Listed" with a check. Never linked without the owner's approval. Each launch republishes the Mac's LAN addresses.

## Music

Direction "Sleeve" (owner's pick, 2026-11-28; contract in `.impeccable/surfaces/mezzanine-music-sleeve-swift.md`). Music is a library in the sidebar with Artists, Albums, Songs and Playlists inside it; the Bias Light rules hold unchanged.

- **Root:** a 4 × 2 wall of the eight most recent albums (200 pt tiles, 8 pt gaps) leads; the page name, a facts line and a lilac Shuffle All sit beside it (above it in narrow windows). Under the wall, a ruled caption names the focused cover (title lilac). Plex's music rows follow as 150 pt shelves; cards are square, artists round.
- **Cards:** square art (round for artists), title always, facts only while lifted, play disc on lift. A click opens (music has no focus-then-open step). The pointer resting 120 ms previews a card (lilac title, room light) and lets go when it leaves; only the keyboard's selection answers Return. Space never plays what the pointer is on (owner, 2026-11-29).
- **Sleeve pages (album, artist, playlist):** the art, name, ruled caption and Play / Shuffle / ⋯ stay in a left column (art 340 pt, squeezing to 190 pt); the list scrolls beside it. The room light is the medium kind: the cover's colours across the left 760 pt only. The playing song's title is lilac and its number is the ink level glyph. Album captions: "1997 · 12 songs · 53 min" and "FLAC · 24-bit · 96 kHz · Label". Songs group by disc. Artist pages: Popular, one shelf per release kind, Similar Artists.
- **Songs and playlists:** a plain table (28 pt thumbnail, 36 pt rows) whose columns drop as the window narrows (Quality, then Plays, then Album).
- **Now Playing bar:** the one Liquid Glass panel that is not toolbar or sidebar (it counts as player controls): 64 pt, 16 pt radius, docked on whichever page is on top, hidden while a video is shown. Three width classes (full, no volume, art-name-play). The art and name open the Now Playing room.
- **Now Playing room ("Lit screen", owner's pick 2026-11-29; contract in `.impeccable/surfaces/mezzanine-music-nowplayingroom-swift.md`):** covers the window (slides up from the bar, 0.35 s; a crossfade under Reduce Motion; the toolbar hides with animations off). The cover (up to 600 pt) and a 400 pt column sit as one centred group. The room is graphite with a bloom from the cover's centre; 20 spectrum bars rise off the cover's top edge and 20 hang from its bottom, in the cover's two brightest UltraBlur corners lifted to lamp brightness (UltraBlur corners can be near black), fading to clear at their tips; still under Reduce Motion, hidden from VoiceOver. The current lyric (22 pt) and the next (15 pt, secondary) run under the cover like subtitles. The column: "Playing from …", the title (34 pt bold), Artist · Album as links, a ruled caption ("1 of 12 · FLAC · 24-bit · 96 kHz"), scrub and times, shuffle / previous / 52 pt ink play disc / next / repeat (on = ink with a dot, never lilac), volume, the next two songs. Panels (Lyrics, Up Next, History) replace the song block under a compact header; the floor row (Lyrics, Up Next, History, Sleep, AirPlay) switches them. Lyrics: the current line ink, a click seeks, credited ("Lyrics from LRCLIB"). Up Next: Playing Next, then From <context>; drag, ⌫, double-click plays. Close: the ⌄ button, Esc (a panel first), ⌘L. Bare keys in the room: Space, ←/→ (⇧ a minute), ↑/↓, N/⇧N, S, R, Y, Q, H.
- **Menu-bar player:** a window-style menu-bar extra while music is queued (Settings ▸ Music ▸ Show in menu bar, on by default); `music.note`, `waveform` while playing. 300 pt: art, title, artist, progress, previous / play / next, the sleep timer, Open Now Playing. System colours, no lilac.
- **Sleep timer (music):** Off, End of Song, End of Queue, 15–90 Minutes; the last 20 s fade the volume, then playback pauses. In Controls, the room's floor row and ⋯, and the menu-bar player.
- **Radio (direction "Dial", M4; contract in `.impeccable/surfaces/mezzanine-music-radio-swift.md`):** built on this Mac from the index and GET-only sonic calls, never Plex play queues. Music ▸ Radio (sidebar, Go ▸ Radio ⌃⌘O): "Radio" and "Built on this Mac from N songs", then Stations (Whole Library, Seldom Played, Year by Year, One Album), DJs (Drift, Echo; disabled with the reason when nothing plays or nothing is queued) and Bridge (From and To song fields answered by the index, a lilac Play Bridge, raised and quiet until two different songs are chosen). A station tile is a 150 pt 2 × 2 of covers it would play (1 pt graphite seams, 12 pt radius), its name (lilac when lifted) and one tertiary line; one click, Return or Space plays (no page to open); a spinner replaces the disc while it starts; no hue of its own. The Music root carries the four station tiles as a "Radio" shelf under the wall. Year by Year's context menu starts in any decade. Start Radio on an artist, album or song (Item menu and context menus, ⌥⇧⌘R; with nothing in hand Controls ▸ Radio ▸ Start Radio from This Song), Drift and Echo Up Next in Controls ▸ Radio (no default keys, rebindable). Stations add 12 songs when fewer than 4 are left; the same artist is spaced 4 songs, an album 6, and nothing from the last 150 songs comes back. When any queue ends, "Similar Music" carries on (Settings ▸ Music ▸ Keep playing similar music, on by default); End of Queue sleep stops all refills.
- **Search and Quick Open:** Artists, Albums and Songs groups with 36 pt art (round for artists); Return opens, ⌘Return plays.
- **Now Playing bar seek:** the progress is a track inset 16 pt from the panel's corners, 7 pt above its bottom edge: 2 pt at rest; with the pointer anywhere on the bar it grows to 5 pt with a 12 pt ink knob (14 pt while dragging). The bottom 24 pt (behind the controls) seeks with a click or drag; resting there shades the track up to the pointer and shows the time above it in a small raised capsule. 0.16 s ease, none under Reduce Motion.
- **Filters (M5):** Albums, Artists and Songs have a toolbar Filter menu like a film library's (one picker per facet with each value's count, most common first, 40 at most): Genre, Style, Mood, Decade, Type, Label, Country, Quality (Lossy / Lossless / Hi-Res Lossless; an album or artist by any of its songs), Plays, as fits the kind; chosen ones become removable chips under the toolbar with Clear All. Albums also offer Group Album Versions (on by default): editions of one album (same artist and title once Deluxe, Remastered… are set aside) show as one card, the one with most songs, then most lossless songs, then first added; the album page lists all in an "N Versions" menu under the buttons.
- **Playlist editing (M5):** Add to Playlist (the owner's playlists, New Playlist… with a name prompt) in context menus and the Item menu. On a playlist the owner made: ⌫ removes the song in hand, ⌥↑/⌥↓ or a drag (a 2 pt lilac line marks the drop) moves it, ⌘Z undoes both; the row menu has Move Up, Move Down, Remove from Playlist. Smart playlists stay read-only; a playlist is never deleted.
- **Smart Mixes (M5):** rule-made song lists kept on this Mac, made in the smart-shelf sheet (songs only; Genre, Mood, Style, Artist, Album type, Label, Decade, Released, Added, Quality, Plays, Your rating, Played, Not played; sorted and capped at 25–250 songs). A "Smart Mixes" row tops Playlists: 200 × 96 raised tiles (wand in lilac, name, rules), one click plays, the menu plays shuffled, edits or removes (⌘Z undoes), and a dashed New Smart Mix tile.
- **Built into macOS (M5):** Spotlight lists artists and albums beside films and shows and opens their Music page; Shortcuts and Siri get Play Music (album or artist, optionally shuffled), Start Radio (artist or album) and Play Whole Library Radio.
- **Keys:** Go ▸ Artists ⌃⌘A, Albums ⌃⌘B, Songs ⌃⌘T, Playlists ⌃⌘P; Item menu (Music items) Play Now, Play Shuffled ⌥⇧⌘S, Play Next ⇧⌘N, Play Later ⇧⌘L, Go to Artist ⇧⌘A, Go to Album ⇧⌘B; Controls ▸ Play/Pause ⌥Space, Next ⌘→, Previous ⌘←, Skip Back / Forward 10 Seconds ⌥⌘← ⌥⌘→, volume, Shuffle, Repeat, ratings, Equalizer ▸ (Equalizer ⇧⌘E, the presets, Compare Without Equalizer ⌥⇧⌘E, Equalizer Settings… ⌥⌘E), Crossfade ▸ (Crossfade ⌥⌘X, Off and the lengths), Sleep Timer ▸, Now Playing ⌘L, Lyrics ⌥⌘Y, Up Next ⌥⌘U, History; View ▸ Sort Music By (a sort, then Ascending or Descending) and Show More / Less of Biography. All are `MusicKey`s, rebindable in Settings ▸ Shortcuts ▸ Music (menu keys: they need ⌘ or ⌥, and may not take a fixed menu key; the ⌘/ sheet lists them). ⌘←/⌘→ stay with a text field while one is being edited.
- **Space is Play/Pause (owner, 2026-11-29):** on any page of the window (films' pages too), Space pauses or resumes whatever music is loaded, wherever the pointer is. Only with no music loaded does it start something: the song in hand, else the page's album, artist or playlist (film pages keep their own Space then). A focused control (Full Keyboard Access, a field) gets the key first.
- **Pointer and keys on lists:** a song row's single click puts it in hand, a double-click plays it, Return plays the one in hand; cards open on one click. ← on any Music page goes to the sidebar; Back is ⌘[ and Esc. ↑ in a grid's first row does nothing; grid focus is kept by item, not place. Songs headings click to sort.
- **Words:** a song with no title is "Untitled Song". Empty libraries say "No Music Yet". Toolbar search reads "Artists, albums, songs". Facts lines wrap only between facts (no "·" left at a line end). Cards show the artist at rest and every fact when lifted. VoiceOver reads lengths spoken ("3 minutes, 48 seconds") and joins facts with commas.
- **Bar details:** only a 20 pt strip along the bottom edge scrubs (behind the controls, so nothing in the bar is covered). Width classes: full 1,000 pt; no volume under 1,000; no AirPlay or count under 800; no times under 700; no Previous/Next under 600. Reduce Transparency gives a solid Raised fill; Increase Contrast a 2 pt secondary-ink border.
- **Sound settings:**
  - Settings ▸ Music (`music.note`, after Sound; only with a music library): a grouped form of native controls, hueless (no lilac), scrolling, nothing clipped at 520 pt wide.
  - Playback: Volume leveling (its caption says what the choice does), Crossfade (Off, 2…12 s, plus a remembered in-between length; "Albums played in order stay gapless."), After a video.
  - Output · device name: Match source sample rate (disabled with the reason on a one-rate output), the current rate, and Bit-perfect: Yes, or No with every reason, or Nothing playing; a symbol and words, never colour alone.
  - Equalizer, remembered per output: On, a preset ("Custom" when none matches), ten native vertical sliders (±12 dB in whole steps, filled from a 0 dB line, values in tabular figures; VoiceOver "125 hertz", "+3 decibels"), disabled while off or with no output. No pre-amp: boosted bands lower the level.
  - Hold to Compare bypasses the bands while the pointer holds it, and ends on release, drag out, focus loss or leaving the screen. From the keyboard or VoiceOver it is a switch ("Stop Comparing"). Switching the equalizer off ends any comparison.
  - A song on the streaming path says, at Crossfade and in Equalizer, that neither applies to it.
  - Every Controls menu or key change is announced to VoiceOver; these items work with nothing playing.
  - Lyrics: Look up lyrics online (on by default; says it sends title, artist, album and length to lrclib.net; turning it off clears the cache). Menu Bar: Show in menu bar.
