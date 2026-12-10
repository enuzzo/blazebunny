# Blazebunny design system

How big things are, and why. The code is the source of truth: `Sources/Blazebunny/DesignSystem.swift`
(tokens) and `Typeface.swift` (fonts). This page records the reasoning and where it came from, so the
next decision starts from the same place instead of from taste.

## The Tactile language (v3, 2026-11-25)

Approved by the owner on the mockup `docs/design/mockup-v3-tactile.html` after several rounds; this
replaces the dark frosted-glass language. What the owner asked for and why:

- **Contrast and hierarchy**, not glow: graphite surfaces that feel raised or sunk. The window is a
  shell (`shellTop` to `shellBottom`), the header, filters and grid sit in one sunk well (`well`), the
  inspector is a raised card (`cardTop` to `cardBottom`), controls are raised keys (`keyTop` to
  `keyBottom`). One set of modifiers builds them: `raised`, `raisedKey`, `sunk`, `ivoryKey`. No glass,
  no blur, no glow ("the glow of the reference, no").
- **The ivory key means "selected"** (sidebar row, active filter pill): `ivoryTop` to `ivoryBottom`
  with `ink` / `ink2` content. Anything coloured that sits on ivory takes a dark variant so it keeps
  about 4.5:1 (the ghost: `Tint.ghostInk`; the owner caught the light amber vanishing there).
- **The accent (Ember `#F26A21`) means "do this"**: the one primary key of a view (`KeyStyle.primary`,
  Copy Prompt), the selection ring, the tip of a chart, the scan beam. Set on the window with `.tint`.
- **Radii: "medium" like shadcn.** The reference's corners were too round: 8 for controls and cells,
  6 for a key inside a track, 12 for cards and wells, 14 for the window; discs only for dots; no capsules.
- **Numbers stay type.** Space Mono; the summary's big total rolls its digits when it changes
  (`RollingNumber`: each changed digit slides in, composited by Core Animation). Other numbers change
  in place: `numericText` blurs every glyph on the main thread for each frame of the roll, and with
  a dozen rolling texts a filter change cost 200 ms of the main thread instead of 30 (measured
  2026-11-25, `docs/MILESTONES.md`, "Tactile port"). It stays only on the sidebar counts and the
  first-scan count, which change during a scan, not on every filter. The owner
  tried dot-matrix numerals (bitmap, then a sampled rounded font, rolling and snapping) and dropped them:
  too much motion, not credible, "not for the sake of it".
- **Dots are only for activity**, and each animation must tell what is happening: the status bar panel
  (14 x 6: a beam lighting the files it finds while scanning, thumbnails made one by one while working,
  a green check when done) and the first scan of a library (the bunny field: file slots revealed by the
  beam as the pilot bunny in six poses, pictures, a rare carrot). The pilots are 20 x 20 dots on a 5 pt
  pitch, dark-faced like the owner's choice (2026-12-09, `docs/design/bunny-sprites/2026-12-08/`): ivory
  outline and features, graphite body (`dotBody`, a step above a file's dot), Ember flames and lenses
  that flicker, smoke (`dotSmoke`) over the sleeping one; drawn by hand after Codex's pixel sheet,
  because a mechanical reduction lost the faces. (The first kawaii bunnies, 12 x 12, came before the
  icon.) Pure functions of time in a `Canvas`, the unlit dots drawn once underneath, paused when idle.
- **Charts are refined graphics** (`Charts.swift`): a semicircle gauge with fine ticks and the only
  gradient on its bar, a smooth line over a soft area with hover, thin bars. Each one earns its room
  (see "Library summary" below: the gauge is compact and shows the one ratio every library has).
- **Micro-motion** under 0.5 s: keys sink 1 pt when pressed, the ivory key springs in, copy confirms in
  place with a check that draws itself, charts draw themselves once. Reduce Motion turns it all off.

## How to decide a size (the method)

1. Start from what the information *is* (a title, a control label, a number you scan, a note), not
   from how it should look.
2. Pick the matching **role** below. Never type a literal size in a view: add or reuse a token.
3. Build hierarchy with **size, weight and colour together** and keep the number of levels small
   (primary / secondary / tertiary). De-emphasise the secondary thing instead of shouting the primary.
4. Check it in the real app with real data (a 23k library, a long name, a ghost frame), not on a mock.
5. If a role is missing, add it here first with the reason and a source, then in code.

## Type scale

Base: Apple's macOS text styles (13 pt body). Typeface: Space Grotesk for words (variable font,
real weights 300 to 700), Space Mono for numbers and data (Regular and Bold); switchable off in
Preferences, then SF. Measured facts behind the choices (round 3, 2026-11-17): the mono's x-height
and cap height match the sans, but it is about 12% wider; its punctuation takes a full character cell;
its line box is 1.48 em against 1.28 em.

| Role (`DS.TextStyle`) | Size / weight | Mono size | Tracking | Used for | Why |
|---|---|---|---|---|---|
| `display` | 40 / regular (mono) | 40 | thousands separator pulled in by 0.3 em | the one big statistic | One display number per screen; the separator would otherwise read "23 . 193". Sits on one baseline with its unit. |
| `title` | 20 / medium | 20 (regular) | -0.3 | page or view title; in the mono, the gauge's value | Between Apple Title 2 (17) and Title 1 (22); tighter tracking at larger size. The gauge's number is the second statistic of the summary, so it takes this role and leaves `display` to the total (one display number per screen). |
| `reading` | 15 / regular | n/a | 0 | the prompt | Text read in sentences; about 22 pt leading. |
| `headline` | 13 / semibold (600) | n/a | 0 | popover and sheet titles, month headers | Real 600 gives a clear step over body. |
| `body` | 13 / regular | n/a | 0 | sidebar rows, default copy | Apple macOS default. |
| `label` / `labelStrong` | 12 / regular, semibold | 11.5 | 0 | pills, inspector rows, footer | Apple Callout. Mono 0.5 pt smaller evens the width. |
| `meta` / `metaStrong` | 11 / regular, semibold | 10.5 | 0 | counts, notes, sidebar section titles | Apple Subheadline. |
| `caption` | 10 / semibold, UPPERCASE | n/a | +0.6 | inspector section titles | Apple minimum; looser tracking for small caps. |

Rules:
- **Numbers and data are mono, words are sans**, including inside one line: `RichText` sets
  "23.193 indexed" with the number in mono and the word in sans.
- **Levels are kept apart by colour and weight, not by more sizes.** 13, 12, 11 are close (ratio about
  1.08); do not add 14 or 16.
- **Avoid light weights** for UI text. Regular, medium, semibold, bold only.
- **Secondary = secondary colour, not thinner or smaller.** Tertiary is never used for text (2.2:1).
- **Uppercase only for the tiny `caption` role**, never sentences.
- **One rule for tables:** the thing you compare is primary (counts, values); names and labels in the
  inspector keep their colour as the label side.
- **One title per view.** The header row owns it.

## Colour

Dark window `#0C0D0F`. Text uses the system levels so it adapts to Increase Contrast.

| Token | Value | Use |
|---|---|---|
| text primary / secondary | system `.primary` (about 0.85) / `.secondary` (about 0.55); 14.0 / 6.3 on the window | values and titles / labels and notes |
| `Palette.hairline` | white 0.09 | panel edges (decorative, exempt from the 3:1 rule) |
| `Palette.rowRule` | white 0.10 | table row rules (one rule, never doubled) |
| `Palette.controlStroke` | white 0.20 | outline of a control that is off (1.8:1; the chevron is the second cue) |
| `Palette.dataBar` / `dataTrack` | white 0.45 / 0.08 | bars that show proportion: neutral, never the accent |
| `Tint.activeText` | accent lightened 35% | text of an active filter (about 8:1) |
| accent (system) | unchanged | selection and active state only, never data |
| `Tint.midjourney` | #ADB8FF | source Midjourney, only where it is named |
| `Tint.stableDiffusion` | #8ED6A0 | source Stable Diffusion |
| `Tint.camera` | #7CCFE3 | source camera |
| `Tint.openAI` | #7FDCC4 | source OpenAI (from Content Credentials, "looks like") |
| `Tint.google` | #C9E27A | source Google AI (idem) |
| `Tint.firefly` | #E59BE8 | source Firefly (idem) |
| `Tint.otherAI` | #A9B4C2 | another AI tool named by its Content Credentials |
| `Tint.ghost` | #F2B861 | ghosts only |
| `Tint.warning` | #F57361 | offline / needs attention |
| `Tint.fill` | 0.15 | opacity of every tinted fill |

The four credential tints (2026-12-10) sit on hues no other tint used: mint between the camera's cyan and
Stable Diffusion's green, lime between that green and the ghost's amber, orchid between the library's violet
and the location rose, and a steel grey. A first try (gold, lilac, peach) fell on the ghost's amber and the
library's violet. Read every source tint through `DS.Tint.source(_:)`.

Rules: one accent at a time; a source tint appears only where that source is named; status shows by
exception (the connected-drive icon is neutral, the offline one is coral); a group label that is not a
control is secondary and only its icon carries the tint, so it never reads as an active filter.

## Tables and bars: one grid

Every table sits on one clean column grid, so rows compare at a glance. For a table with bars
(Types, Sources): label (flexible) | bar (constant width, `DS.Size.dataBar`) | count (right-aligned
mono in ONE fixed width for the whole table, sized for its longest number:
`digits * DS.Size.monoDigitWidth`). Bars therefore start and end at the same x in every row whatever
the number looks like; a count with more digits must never push its bar. The same applies to the
label | value columns of the inspector: one label column width (`DS.Size.inspectorLabel`), values
left-aligned on the same x.

## Library summary (2026-12-08)

What the inspector shows when no image is selected. Rule: **a chart must earn its room, and must
still make sense for a folder of plain photos.** The owner's note that started it: the gauge for
"with a prompt" took the first and biggest place for a ratio many libraries do not have.

Top to bottom:

1. **The total** (`display`, rolling) with the view's name.
2. **Share of the library**, the gauge. Only when the view is a part of the library (a folder, a
   built-in view, a saved search, filters, a search): "this is 16% of the library", with
   "492 of 3.012 images in <library>" beside it. Every library has this ratio, it changes with every
   folder and filter, and it costs nothing (the view's total and the library's total are both in
   the model already). The whole library has nothing to compare itself with, so it shows no gauge:
   a gauge standing at 100% would be decoration. Weighed and dropped: thumbnails ready or share
   indexed (100% except during a scan, and the status bar's dots already tell that), disk space
   (Finder's job, and it does not move with a filter), with a prompt (not universal).
   The gauge is `DS.Size.gauge` (144) wide with an 8 pt arc and 41 ticks, about 80 pt tall with its
   caption beside it; it used to span the inspector (about 190 pt tall). Its value is a `title`
   mono number: whole numbers from 10% up, one decimal below, never "100" for a part and never "0"
   for something (`GaugeChart.percentText`).
3. **Images per month**, the line (was "Added per month": the dates are the images' own, not the
   day they were added).
4. **Sources** and **Types**, thin bars, only when there are two or more: a table of one row at
   100% says nothing, so a single type or source is a line of the details ("Type PNG"). A lone
   "Unknown" source is not shown at all.
5. **With a prompt**, one thin bar with its count and share in the block's note (about 40 pt).
   Hidden when no image of the view has a prompt.
6. **Details** (size, dates, type, source, folder), set apart by the same rule as the blocks.

The same rule outside the summary: the status bar names prompts only when there are some and
thumbnails only while some are missing; an image with no known source gets no "Unknown" badge in
the inspector; a built-in view with nothing in it says what is missing ("No Photos: no image in
<library> carries camera data") instead of "No Matches" with a Clear All that clears nothing.

Charts draw themselves once, when the summary appears. One that appears later because the view
changed (the gauge of a folder, the bars of a view with two sources) is drawn at rest
(`chartsDrawIn` in the environment, off 1.5 s after the summary appears): drawing it in on every
folder or filter cost 15 to 45 ms of the main thread per change (measured, `docs/MILESTONES.md`).

## Flight log (2026-12-08)

The one place the pilot bunny appears inside the app, and it is found, not shown: the back of the
inspector card. Rule: **it only says what the numbers say** (a scan's own count and time, facts read
from the index), and it never sits over the grid, opens by itself or asks for anything.

- **Where.** The status bar's rest state ("Up to date" with the done panel) is a plain button: a
  click, or ⌥⌘L, turns the inspector card over (`InspectorCard`, `FlipCard`). Done, the same click
  or key, or selecting an image turns it back. No menu item and no toolbar button: it is an easter
  egg. The tooltip on the status bar names it.
- **The status bar's line.** When a scan that read something ends, "Up to date" is replaced for
  8 seconds by what it did: "3,012 images in 1.8 s", in the primary colour (the rest of the bar is
  secondary), with a small flame glyph and "new record" when it beat the library's fastest scan. A
  scan that found nothing new says nothing ("Up to date" already does). No accent: the accent stays
  with the selection ring and the primary key.
- **The portrait.** A 5:4 crop of the icon's large master (`Resources/Pilot/PilotLog.jpg`, 720 px
  wide, 95 KB; `DS.Size.portraitAspect`), the full width of the card, in a `framed()` surface: the
  picture clipped to the control radius (8) with a dark line around it and a faint light under its
  lower lip, like a sunk well with nothing drawn over the picture. It is the only raster picture in
  the chrome, so it gets the card's whole width once instead of several small appearances.
- **Text.** `caption` "FLIGHT LOG", the library's name as the card's `title`, one `label` line from
  the pilot in the secondary colour, then `InfoTable`s like the inspector's (Flights, Cargo, This
  session). No new text role. Labels fit the 92 pt label column on one line ("Wordiest", not
  "Longest prompt").
- **Chart.** One `ThinBar`: the last scan's speed against the library's record, only when they
  differ (a full bar says nothing; then the row reads "That one.").
- **Motion.** The card turns over in 0.42 s (`DS.Motion.flip`): it narrows to its edge and widens
  again with the other face, one affine transform, no perspective and no blur. The portrait settles
  into its frame once (scale 1.06 to 1, `DS.Motion.gauge`). Reduce Motion: both just change.
- **Voice.** Short, a little cocky, never a claim the numbers do not make: "1,673 images a second.
  Try to keep up.", "400 a second. Didn't even lower the goggles.", "Short hop. Give me a real
  folder.", "Nothing new since the last flight. I checked." (`FlightLogText.quip`, tested).

## Spacing, size and shape

- Icons are SF Symbols, line forms only, except the group icons of the inspector's All metadata
  section: Lucide line icons (owner, 2026-12-10, chosen from a page that set both sets side by side),
  bundled unmodified as SVG and drawn by `LineIcon` as templates at `iconBadge` (14 pt, the size at
  which their 2 px stroke on a 24 grid matches the weight of a 12 pt symbol).
- 4 pt base grid, 8 pt for layout (`DS.Space`: 4, 8, 12, 16, 24; `iconGap` 6 between a small icon and its
  label in a control, `pillInset` 10, `iconText` 10 in sidebar rows, `sheet` 20 around a sheet, `hairGap` 2
  above and below a value that becomes a link). 4 pt for tight internals (icon padding, pill padding); 8
  and up between components.
- Controls are 28 pt high (`DS.Size.control`); the header row is 52 pt; the footer 32 pt.
- Radii (Tactile, shadcn scale): 2 (`hair`: histogram bars, tiny glyphs), 4 (`small`: hover fills), 6
  (`inner`: a key inside a track, chips), 8 (`medium`, `cell`: every control and thumbnail), 12 (`large`,
  `panel`: cards, wells, the ghost outline), 14 (`window`). One key shape for the whole filter row
  (`PillChrome`, used by `PillStyle` and by the filter pills); no capsules except the 4 pt chart bars.
  Status badges are `DS.Size.badge` (22) high, whatever their kind.
- Grid: thumbnails 80 to 360 pt (160 by default, steps of 40), month header 40 pt, selection ring 2 pt with
  the image stepping 4 pt back, source badge 18 pt with a 10 pt glyph (`DS.Size.thumbnail*`, `monthHeader`,
  `selectionRing`, `selectionInset`, `cellBadge`). Popovers 280 / 360 pt wide, sheets 380.
- Hairline borders at 9% white; one accent at a time; ghost tint (amber) only for ghosts.
- A ghost's dashes always run **around** what they mark, never along its edge (owner, 2026-12-10: on the
  selected ghost row they ran over the ivory key's border and cut into it). The sidebar row's dashes sit
  where an ordinary row's key ends and the ivory key shrinks 3 pt inside them (`Size.ghostKeyInset`); the
  well's outline sits outside the well with concentric corners; the badge's dashes are its own border.
- Charts: the gauge is 144 wide (`DS.Size.gauge`: its 41 ticks still read as ticks, and the caption
  keeps half the inspector) with an 8 pt arc (`gaugeStroke`); thin bars are 4 pt (`dataBarHeight`);
  the dot in front of a named share is 6 (`chartDot`); percentages sit in a 32 pt column
  (`percentColumn`, wide enough for "100%"). Chart greys are tokens too (`Palette.barNeutral`,
  `gaugeStart`, `gaugeLit`).

## Sidebar

- Section titles all use one style (`SidebarHeader`: `headline`, 13 pt semibold, secondary colour): the
  same size as the rows below, set apart by weight and colour only (owner, 2026-11-17: a title smaller
  than its content looked wrong). Only the Ghosts title gets the amber tint and icon. A section title must say what the section *is*
  ("Libraries", "Views", "Saved Searches"), never repeat a name that is already on screen (the
  library name above the views was removed: it added nothing).
- Rows are 28 pt (`DS.Size.sidebarRow`) with a fixed 20 pt icon column and a 10 pt gap (`DS.Space.iconText`)
  before the text. Rows sit flush with the section title's left edge (no extra inset); only the Folders
  section keeps a 14 pt chevron column in front of the icon (so folders with and without subfolders line
  up) and indents 14 pt per level (`DS.Size.sidebarIndent`). Counts are the mono, secondary, right-aligned.
- Folders (stage 1): the tree mirrors the disk, siblings sorted with `localizedStandardCompare`, counts are
  the number of images in the folder *and everything below it*. A folder with no image anywhere below it is
  hidden (a folder of documents or an empty one is noise in an image browser; the Core tree still has them).
  Which folders are open is remembered per library (`expandedFolders` in UserDefaults), never for a ghost.
- Context line above the title (`ContextLine`, 11 pt): `Folder · library › parent`, `Saved search · live · in
  library › folder`, `View · in library`, `Library · everything, subfolders included`; the parts that lead
  somewhere are clickable. Kind in `metaStrong`, the rest `meta`, all secondary (ghost: amber kind).
- Primary things (libraries) and secondary things (views, saved searches) share the 13 pt body
  size; hierarchy comes from the section titles and spacing, not from many sizes.

## Sidebar: alive, not dull

> Superseded by the Tactile language (2026-11-25): no glow, no material, neutral icons (colour only as
> dots), the selected row is the ivory key. Kept as the record of how the sidebar got here.

Owner's note (2026-11-17): the sidebar is too muted; it should feel lively and pleasant, like Claude's own
session sidebar, without becoming a rainbow. Direction:
- **A soft coloured glow** behind the sidebar (cool blue to violet at low opacity, a little stronger than
  the main window's backdrop), so the glass has something to refract. Reduce Transparency removes it.
- **Colour in small, matched doses, on icons and dots only:** each kind of thing gets one tint of equal
  lightness (library, folder, saved search, collection, tray; ghost stays amber, offline coral). Text stays
  neutral; selection stays the system accent but as a clearly tinted fill with a thin leading marker rather
  than a flat grey. The palette is the existing matched-lightness tints (indigo #ADB8FF, green #8ED6A0, teal
  #7CCFE3, amber #F2B861, coral #F57361) plus at most two new ones chosen the same way; every pair keeps 3:1
  against the glass and never carries meaning by colour alone.
- **Rhythm and weight:** 28 pt rows, 20 pt icon column, 10 pt icon gap, section titles semibold 11 pt; row text
  at primary colour (not dimmed), counts in the mono and secondary. Hover and press feedback visible.
- **Small delight:** a short spring on expand/collapse and on drag targets; respects Reduce Motion.
- Still one accent at a time per region, and no glass over the image grid.

### Sidebar as built (stage 1)

- Tints (icon only, text stays neutral): library `Tint.library` violet #C2A8FF (the one new tint), folders
  `Tint.folder` #8ED6A0, Generated and Photos their source tints, other views secondary; saved searches keep
  their user-chosen colour dot. Pink is reserved for collections (stage 4).
- Selection: accent at 30% (`Tint.selection`) with a 3 x 14 pt accent marker at the leading edge; the
  system's grey selection is switched off (`SidebarTableTweaks`, `selectionHighlightStyle = .none`).
  Hover: white 7%. Both fade in 0.12 s, no animation with Reduce Motion.
- Glow: `SidebarGlow`, violet (13%) at the top left and cool blue (10%) at the bottom right, wide radii
  (460 to 480 pt), drifting a few points, under the 50% ultra-thin material. It is one backdrop behind the
  whole sidebar including titlebar and footer (applied outside the list, `ignoresSafeArea`), so it never
  stops at an edge. Rule (owner, 2026-11-17): colour and gradient are minimal, always blended into the
  interface and never cut; they must help reading, otherwise purity wins ("si, serve?"). Approved by the
  owner at this intensity.
- Padding: none extra in rows. Content is flush with the section title's left edge; selection, hover and
  the ghost's dashed frame are drawn around it (outset 4 pt), not by padding it. Applies to every badge. Reduce Motion stops the drift; Reduce Transparency removes glow and
  material (solid window colour).
- Chevron turns with a short spring (off with Reduce Motion).

## Motion

Speed beats flourish (owner, 2026-11-17): motion is there to keep the eye on the same pictures, never to
decorate. Tokens are in `DS.Motion`.

- **Grid reflow** (`reflowDuration` 0.24 s, ease-out): when the number of columns changes, the thumbnails
  on screen glide from where they were to where they belong; thumbnails that were not on screen fade in;
  everything off screen takes its place at once. The picture at the top left stays where it is, so the
  same images are in view before and after. One mechanism for every cause: a side panel opening or closing,
  the size slider, ⌘+ and ⌘−.
- **While a side panel slides** the grid's width changes on every frame. The rows are not laid out again
  during that time (they keep the width they had, clipped or with a gap at the right); the reflow starts
  once the width has rested for `reflowSettle` (0.06 s). Dragging the window edge is the user's own
  movement and reflows live, without a glide.
- **The size slider** reflows at most every `reflowStep` (0.10 s) while it is dragged; a step that starts
  while the previous one is still gliding continues from where the thumbnails are.
- **Fill / Fit** cross-fades the thumbnails on screen (same duration).
- **Inspector preview**: the grid's thumbnail appears at once; when a sharper image is ready it cross-fades
  in 0.15 s. A different image never fades (it would smear while arrowing).
- **Thumbnail placeholder** (2026-11-18): a cell whose thumbnail is not decoded yet shows the picture's
  colours, 16 samples (4 x 4) stretched and smoothed by the layer, where the picture will be (the whole
  cell in Fill, the picture's shape in Fit). It is the picture's own colours, not glass and not a blur
  filter, and it is under the image, never over it. A cell with no thumbnail made yet stays the plain
  `cellPlaceholder` grey. The thumbnail takes the colours' place at once when it arrives within
  `thumbnailFadeAfter` (0.05 s: a few frames; a fade there would only add delay) and cross-fades in over
  them in `thumbnailFade` (0.18 s, ease-out: shorter than the reflow, it happens far more often) when the
  cell has waited longer: a first scan, a cold start. Never while the grid scrolls faster than
  `fastScroll` (1 500 pt/s). Numbers and reasons in `docs/MILESTONES.md` ("Thumbnails").
- **Online-only file** (2026-12-10): its empty cell shows a line cloud (SF `icloud`, `iconRow` size,
  `Palette.cloudGlyph`, quieter than secondary text) in the middle, on the `cellPlaceholder` grey. It is
  in an empty cell only, so it never covers a picture, and it goes as soon as the thumbnail comes. No
  motion: nothing happens until the user opens the file. The status bar says "N online only" (a plain
  label key with the same cloud), and the inspector says why there is no preview, with a `.key`
  Download button.
- **Sidebar hover and selection**: `quick` (0.12 s).
- **Charts**: the gauge sweeps to its value in `gauge` (0.45 s, ease-out; it was 1.2 s), the line
  draws in 1.3 s and the bars fill in 0.9 s, once, when the summary appears; never again when the
  view changes (see "Library summary").
- With Reduce Motion none of these animate: the reflow still waits for the panel and then happens at once.
- Never animate during a fast scroll; never put anything over the thumbnails.

## Themes (accent)

> Tactile (2026-11-25): the default accent is Ember `#F26A21` (`DS.Tint.accent`), set on the window with
> `.tint`. The themes below are still to be built; an accent theme now also has to work as the scan beam
> and the tip of a chart.

Owner (2026-11-17): offer a small choice of accents in Preferences, because people look at many photos for
a long time and like to change or go monochrome. Deliberately NOT full theming: one accent plus one switch.
A theme is `accent`, `onAccent` (text and icons on an accent fill), `accentText` (the accent as text on the
dark glass) and `coloredIcons` (category icons tinted or neutral). Everything that says "accent" today
(selection ring, filled buttons, selected sidebar row, active filter pills, date histogram) reads the theme
accent instead of the system one; sources, ghost (amber) and warning (coral) keep their fixed colours, so no
theme may use amber or coral as its accent.

Rules: every accent passes 3:1 as a fill against the glass and 4.5:1 as text (`accentText`); a bright accent
needs a dark `onAccent` (white on lime is only 1.9:1). Curated, not a free colour picker.

| Theme | accent | onAccent | accentText | Notes |
|---|---|---|---|---|
| **System** (default) | macOS accent colour | white | accent lightened 35% | follows System Settings, as today |
| **Neon** | `#7CCF00` lime (Griddo's dark-mode primary) | `#192E03` (7.5:1 on the fill) | `#9AE600` (about 12:1) | optional second accent magenta `#F6339A` (5.4:1) reserved for the tray and compare highlights |
| **Graphite** (monochrome) | white 0.85 on a white 0.16 fill | `#0C0D0F` | white 0.9 | `coloredIcons` off: the photos are the only colour |
| **Violet** | `#A78BFA` | `#1B1233` | `#C4B5FD` | to verify against the library tint |
| **Rose** | `#F472B6` | `#2A0E1E` | `#F9A8D4` | to verify against Neon's magenta |

Source of Neon: Griddo (`apps/web/src/index.css`, oklch tokens converted to sRGB: dark primary
`oklch(0.768 0.233 130.85)`, light `oklch(0.841 0.238 128.85)`, magenta chart `oklch(0.656 0.241 354.308)`).
More themes can be added as one row each.

## Actions and menus

Every action has one name and one icon, defined once in `Actions.swift` (`AppAction`) and reused by the
grid context menu, the sidebar menus, the inspector and the menu bar. Context menus are grouped, in the
order people reach for things, with a separator between groups: copy, then open and locate, then (later)
organize (tray, compare, collection), then destructive items last in red. Titles are verbs with their
object ("Copy Path", "Show in Finder"); a trailing "…" only when a question follows. Menus show icons.

## Icons

- Line icons, not filled. SF Symbols by default (they are line-weight matched to SF/Space text);
  custom line shapes where SF has nothing right (the ghost). Bundled icon sets (Lucide, ISC) only
  with a `NOTICE` entry.
- Icon size follows the text next to it: 14 to 16 pt beside body/label text, 18 pt beside the
  20 pt title. The scale is in `DS.Size` (`microIcon` 8 inside pills, `dot` 8, `iconSmall` 12,
  `sidebarGlyph` and `iconBadge` 14, `iconRow` 16, `iconTitle` 18) and symbols are sized with
  `.dsIcon(...)`, never with a font in a view.

## Ghost folders

Temporary and private must be impossible to miss, so they use several redundant signals: amber
line-ghost icon, dashed outline (dashed = temporary/anonymous), a "Ghosts" sidebar section, a
badge and "Deleted when closed". The title inside the frame stays at the normal `title` size: the
frame carries the signal, the text stays calm.

## Full-screen viewer

A borderless window over the whole screen (menu bar and Dock hide), so nothing but the image and,
while the mouse moves, two raised cards: the top bar (close, name, "n of N", zoom keys, Open) and the
thumbnail strip. They hide again after 1.6 s at rest and as soon as a key is pressed; the cursor hides
with them. The current zoom step is the one accent key; the current strip cell has the accent ring.

- Backgrounds (`DS.Palette.viewer*`): black (default), white, cream (a warm paper white, 0.961/0.937/0.886),
  frame (the shell's graphite with the image on an ivory mat), or a custom sRGB colour.
- `DS.Size.viewerStripCell` 56: two sidebar rows tall, big enough to tell images apart, small enough that
  fifteen cells fit under a laptop's image. `viewerMat` 28 (the mat of "frame", like a print's margin) and
  `viewerMargin` 24 (`Space.xl`, the window's outer rhythm). `viewerSideArrow` 88: a wide click target at
  each edge for stepping with the mouse.
- Radii: cells and mat 8 (`Radius.cell`), cards 12, as everywhere else.

## Where to look when deciding (and what each is good for)

Check these before inventing a size or a pattern, and add what you learn here.

- **Apple Human Interface Guidelines, Typography** (primary source for macOS sizes, weights,
  minimums, hierarchy advice): https://developer.apple.com/design/human-interface-guidelines/typography
  (the `.md` suffix returns the full text with the tables). macOS table read on 2026-11-17:
  Large Title 26/32, Title 1 22/26, Title 2 17/22, Title 3 15/20, Headline 13/16 bold,
  Body 13/16, Callout 12/15, Subheadline 11/14, Footnote 10/13, Caption 1 10/13, Caption 2 10/13
  medium; default 13 pt, minimum 10 pt; "avoid light font weights"; "adjust font weight, size,
  and color ... to help people visualize hierarchy".
- **WWDC20 "The details of UI typography"** (tracking, leading, optical sizes):
  https://developer.apple.com/videos/play/wwdc2020/10175/
- **Refactoring UI** (Adam Wathan, Steve Schoger): hierarchy through weight and colour, not size
  alone; de-emphasise secondary information; labels vs values. Article excerpt:
  https://medium.com/refactoring-ui/7-practical-tips-for-cheating-at-design-40c736799886
  Treat third-party summaries of the book as examples, not rules.
- **Type scales and grids:** modular scales with a tight ratio for dense UIs, 4 pt for internals
  and 8 pt for layout (Material uses an 8 pt component grid and a 4 pt baseline): see the Uxcel
  lessons on typography systems https://uxcel.com/lessons/typography-systems-020 and the Figma
  design-systems typography guide https://www.designsystems.com/typography-guides/
- **Liquid Glass / system chrome:** the `liquid-glass` and `swiftui-expert` skills, for anything
  that touches system controls.

## Open questions

- Dot-matrix numerals for statistics (reference style): trial on `display` only.
- A larger `title` for empty states and the viewer; decide with the viewer design (M6).
