# Blazebunny milestones

Everything the owner has asked for, nothing dropped. Status: `[x]` done in code (not all
committed), `[ ]` to do. Design context and the proposed order live in
`docs/superpowers/specs/2026-11-17-roadmap-design.md`; M1/M2 plans are in
`docs/superpowers/plans/`.

## Done in the dark-glass round (uncommitted until the owner says commit)

- [x] Dark theme, near-black window, soft light behind the chrome, hairline borders.
- [x] Large light page title; toolbar title hidden.
- [x] Header compacted to one row: title + image count + filter pills (was three lines).
- [x] Sidebar and month headers restyled dark.
- [x] Footer text bigger (10 pt to 12 pt), bar 32 pt; shows thumbnail count while
      metadata is still being read.
- [x] Rename libraries in the sidebar (double-click or context menu, Esc cancels).
      Display name only; the folder on disk is never renamed.
- [x] Selecting a library (no image selected) shows a summary in the right sidebar:
      count, types, sources, size, date range, with-prompt count, date added, folder.
      It follows the active filters or saved search.
- [x] Thumbnails are made while metadata is still being read (alternating time slices,
      visible items first). Tested; not yet watched live on the 23k folder.
- [x] Core: `LibrarySummary`, `LibraryIndex.summary`, `createdAt` (with tests).

## Open items from this round

- [ ] Show progress while listing files ("Listing files… 0" stays frozen on big folders).
- [x] Verified live that thumbnails appear while metadata is being read (8k thumbnails visible
      while with-prompt count was still climbing on the 23k folder).
- [ ] Balance the layout further: decide whether the sidebar is part of the main block
      (current call: sidebar and inspector are full-height columns; footer under the grid).
- [ ] Inspector empty state and filter row can still be tightened after the new typeface.

## M3: preferences and typeface

- [x] Preferences window (Settings scene, also holds viewer settings later).
- [x] Typeface chosen by the owner: Space Grotesk for text, Space Mono for numbers and data.
      Bundled in `Resources/Fonts`, registered at launch, applied through `.dsFont(...)`.
- [x] Preferences toggle to turn the typeface off (system font fallback). Checked live.
- [x] AGENTS.md amended (free bundled resources allowed, licences in `NOTICE`); `NOTICE` added.
- [ ] Apply the typeface to the AppKit grid month headers and sidebar badges/section titles
      (they still use the system font).
- [ ] Dot-matrix numerals for library statistics (reference style), where it fits.

## M4: ghost (temporary) folders

- [x] When adding a folder, choose "Open as ghost" (checkbox in the Open panel; ghost button
      at the bottom of the sidebar; File > Open Ghost Folder… ⇧⌘O).
- [x] A ghost leaves no thumbnails, index or other data behind: stored only in a private
      temporary directory (mode 0700), deleted on Close Ghost, on quit, and orphans of a
      crash are removed at the next launch. `GhostStorage` in Core, tested (4 tests).
- [x] Not remembered across launches (not in saved libraries, not as the library to reopen).
- [x] Very visible: amber line-ghost icon, dashed outline around the whole content area,
      dashed row in a "Ghosts · leave no trace" sidebar section, badge and
      "Deleted when closed" in the summary.
- [x] Verified live: data only under the temp dir while open; none after Close Ghost, after
      quit, or after a kill -9 plus relaunch; real library folder unchanged.
- [x] The Open panel's remembered folder (`NSNavLast*` in the app's own defaults) is removed
      after a ghost is chosen. (Found in review round 1; it was wrongly called system state.)
- [x] Ghost bases are named with the owning process id, so a second running copy never
      purges them as orphans.

## M5: folder trees

Design: `docs/superpowers/specs/2026-11-17-libraries-and-folders-design.md`; plan for stage 1:
`docs/superpowers/plans/2026-11-17-m5-stage1-folder-tree.md`. Stages 2 to 8 are not started.

Stage 1 (folder tree inside today's one-folder libraries), built 2026-11-17, uncommitted:
- [x] Core: schema v3 (`dirs`, `items.dir_id`, index `items_dir_sort(dir_id, date)`), migration from v2 fills them from
      `rel_path` without reading disk; thumbnails and metadata kept. `directoryTree()`, `dirID(forPath:)`,
      `items/summary/facetCounts/monthHistogram(... folder:)`, `items(... limit:)`, `optimize()`.
      Scanner records every directory (empty ones too) and prunes them only on a trustworthy listing.
      `SearchQuery.folder` (a path) so saved searches remember their folder. 79 tests pass (62 before).
- [x] App: Folders section (disclosure tree, counts, expand state per library), folder scope feeds grid,
      summary, filter pills, facet counts, saved searches and Save Search; context line above the title;
      clicking the library shows everything; two-phase load (first 400 rows, then the rest).
- [x] Alive sidebar per DESIGN-SYSTEM.md (glow, tinted icons, tinted selection with marker, hover).
- Scope is an integer match on `dir_id` (leaf: `=`, otherwise a recursive CTE over the small `dirs` table).
  Finding: with no planner statistics SQLite filtered a source or full-text match first and the folder
  afterwards (a source filter in an 8k subtree: 59 ms, search 95 ms); `INDEXED BY items_dir_sort` when a scope is
  set fixes it (6 ms and 38 ms). `PRAGMA optimize` did not help.

Measured with `swift run -c release bbscopebench` (generated 100 000 items, 1 109 folders, an 8 000-file
branch; internal SSD, warm; best of 5; no real data):

| What | Budget | Measured |
|---|---|---|
| Tree build, 1 109 folders | about 34 ms | 2.2 ms |
| Select an 8k-item folder: first 400 rows | 50 ms | 0.2 ms |
| Select an 8k-item folder: complete (items, counts, facets, summary) | 150 ms | 22 ms |
| Select a 92-item leaf folder: first rows / complete | 50 / 150 ms | 0.03 / 15 ms |
| Whole library (100k): first 400 rows / complete | 50 / 150 ms | 0.1 / 86 ms |
| Filter change (source) inside the 8k folder | 100 ms | 6 ms |
| Filter change (source), whole library | 100 ms | 71 ms |
| Text search in the 8k folder (selective / word in 66% of items) | 100 ms | 7.6 / 38 ms |
| Text search, whole library (selective / word in 66% of items) | 100 ms | 8.4 / **130 ms** |
| Month histogram in the folder / whole library | n/a | 2.6 / 37 ms |
| Memory (RSS) after generating and querying 100k | bounded | 74 to 82 MB |

Not met at the time: a whole-library full-text search for a word that 66% of the images contain took 130 ms (budget
100 ms). Fixed in the speed pass below (first rows in 14 ms, the full list in 47 ms on rows shaped like a real
library's, where the old path took 331 ms).
Other notes: a reload because of a filter no longer recounts the whole library (`counts()` is 15 ms at
100k); the folder tree is rebuilt off the main thread; writing 100k metadata rows takes 27 s (FTS triggers,
not new, not measured on the UI path). Not measured: scrolling and thumbnail delivery, launch time, main-thread
cost of rebuilding the `FolderTree` for tens of thousands of folders.

## M6: full-screen viewer

Built 2026-11-28 (`Viewer.swift`), not committed.

- [x] Open with double-click and with the Space bar, as expected on macOS. Esc, Space or ⌘W close it;
      on close the grid selects the image the viewer ended on and scrolls to it.
- [x] Navigate left/right and up/down to move through images (also Home, End, Page Up/Down, and a click
      at either edge).
- [x] Ultra-fast stepping: the image is the grid's thumbnail at once, the sharp original after a 60 ms
      rest, with three neighbours ahead and two behind decoded quietly. The viewer has its own
      `PreviewModel` (its box is the screen), and the inspector's text is not laid out while it is open.
- [x] Mini thumbnail strip along the bottom (fifteen cells around the current image, so it costs the
      same at 100 or 100 000 images).
- [x] Background chosen in Preferences > Viewer: black (default), white, cream, frame, custom colour.
- [x] Controls only as an overlay while the mouse moves; otherwise no controls at all (cursor hides too).
- [x] Top bar zoom keys: Fit, 50%, 100%, 200%, 400% (keys 0 / f fit, 1, 2, z toggles, + and −). At a
      zoom step the original is decoded at full size and panned in a scroll view; 200% and up show
      pixels unsmoothed.

Measured with `--bench` (generated 40-image ghost folder, 2560 x 1440 pt at 2x, release build):

| What | Main-thread CPU | Stalls over 8.3 ms |
|---|---|---|
| Open the viewer | 88 ms (worst 70 ms, the window and first layout) | 1 |
| Arrow held, 60 steps at 30 per second | 168 ms in all (worst 4 ms) | 0 |
| Zoom to 100% / back to fit | 11 / 10 ms | 0 |
| Close (inspector and grid catch up) | 49 ms (worst 30 ms) | 1 |

Not verified, needs the owner's eyes: the feel on a real library (only a generated folder was used),
the transitions of the bar and strip, a viewer opened from a window on the second display, panning at
100% with a trackpad, and whether up/down should move by a grid row instead of one image.

## M7: full-metadata inspector

- [x] Show 100% of the metadata that can be shown for each image: every single small
      piece of information (EXIF, TIFF, GPS, IPTC, XMP, maker notes, PNG chunks, file info).
      Done 2026-12-10 (`AllMetadata.swift`): an "All metadata" section at the bottom of the inspector,
      read from the file for the image the selection rests on (150 ms, off the main thread, nothing
      stored in the index). Groups: File, Image, Content Credentials (what the store names: tool,
      software, actions, source type, signer; never verified), PNG text, EXIF, EXIF lens and body, TIFF,
      Location (coordinates in one row), IPTC, XMP (only what it adds: ImageIO echoes EXIF, TIFF and
      IPTC as XMP), maker notes per maker, then any other dictionary ImageIO has (JFIF, PNG, GIF…).
      Values in words where they are codes (exposure program, flash, metering, sRGB intent, IPTC source
      types…), with units (1/250 s, f/2.8, 35 mm, ISO 200, -0.7 EV, 273.5 m), dates as 2024-05-01; a
      value an earlier group already shows is not repeated.
- [x] Laid out grouped, each group foldable (remembered) and long ones showing their first 8 rows and
      "Show all". Icons: Lucide line icons (owner's choice, 2026-12-10, from a page comparing them
      with SF Symbols), bundled unmodified as SVG with the ISC licence, drawn as templates by
      `LineIcon` so they take the tints. Tints by meaning only: the camera's
      cyan on EXIF, the location rose on Location (as reserved), the image's source tint on Content
      Credentials and PNG text; every other group grey.
- [x] Everything can be copied: a row (the key on hover, or the context menu: value or "label: value"),
      a group (the key in its header), everything ("Copy All"), as plain text, one "label: value" line
      per field under each group's title.
- [x] Decided by the owner (2026-12-10): the File group shows only what the inspector does not show
      above (the exact size in bytes, the file's dates, the folder); name and kind are still copied.
      The section stays open at the bottom of the inspector.

## M8: comparer and saved selections

- [ ] Image comparer for any number of selected images.
- [ ] A collection tray that can open in a sidebar and be filled by dragging, so you can
      scroll huge libraries, prepare a comparison, then open it.
- [ ] Optionally save the selection to the sidebar. Saved searches stay a core strength:
      quick, album-like. Proposal: saved searches (live filters) and saved selections
      (fixed lists) coexist with different icons.

## M9: more generators detected and laid out

- [x] Find which flags GPT/ChatGPT, Gemini and others embed so they can be detected and
      laid out (research done: see roadmap item 7). OpenAI: C2PA in PNG `caBX`
      (strings `OpenAI`, `ChatGPT`, `GPT-4o`). Google: C2PA from `Google LLC`, IPTC credit
      "Made with Google AI". Firefly and Flux: C2PA, strings unpublished.
- [x] Implement (2026-12-10, `ContentCredentials.swift`): the C2PA store is read where each format
      keeps it (PNG `caBX` before the first IDAT, JPEG APP11 segments joined in order, the WebP `C2PA`
      chunk; at most 8 MB) and byte-searched for names. Midjourney and Stable Diffusion rules stay first;
      then the credentials; then camera and screenshot, because an AI edit of a photo keeps the camera's
      EXIF (its camera data still shows in the inspector). A known issuer counts only with an AI mark
      (IPTC `trainedAlgorithmicMedia` or its composite): a Pixel signs every photo as `Google LLC`. Names
      only AI tools carry (OpenAI, ChatGPT, Firefly) are enough alone. An AI mark from a tool we do not
      name gives "Other AI", only with a store (an XMP mark alone is what Midjourney's downloads carry).
      The inspector says "Looks like OpenAI" and its help says the data is read, not verified. SynthID
      and other invisible watermarks cannot be read this way.
- [x] Sources OpenAI, Google AI, Firefly and Other AI in the Source filter, the grid glyphs (generic
      symbols, never a company's mark), the inspector, the summary and the Generated view, with four
      tints on free hues (`docs/DESIGN-SYSTEM.md`).
- [x] Libraries indexed before: once per library (`detection_version` 2), the scan sends back to
      "metadata pending" only the images whose source may read differently now (no prompt and no
      source, Midjourney by its XMP mark only, photos of phones that sign C2PA or with a C2PA or AI mark
      in their XMP, PNGs that failed); their thumbnails stay.

Measured (2026-12-10):

| What | Before | After |
| --- | --- | --- |
| Metadata pass, 3 000 generated images (2 000 JPEG, 1 000 PNG, 102 MB), 12 at once, warm cache (`bbbench --no-thumbs`, 8 rounds each, median) | about 9 000 files/s (5 300 to 10 200) | about 8 400 files/s (7 000 to 10 500): within the noise |
| Queue the re-read, 100k rows, once per library, in the scan (`bbscopebench`) | – | 81 ms |
| Open the index, 100k rows (`bbscopebench`) | 0.22 ms | 0.22 ms |

A JPEG is now opened twice (ImageIO, then a 64 KB read for APP11); the pages are already in memory from
the first read, which is why it does not show. Tests: `ContentCredentialsTests` (stores made up in code,
shaped like JUMBF, never from a real image), `DetectionUpdateTests`.

## Review round 1 (Opus, code + performance, 2026-11-17)

Fixed, with tests (62 pass):
- [x] CRITICAL: a rescan of an empty, missing or half-readable root wiped the index; pruning now
      needs a complete listing, a reachable root, and a non-empty result for a non-empty library.
- [x] A batch read while the disk vanished was recorded as permanently failed; it is now not
      saved and stays pending.
- [x] Thumbnail loader: stale in-flight entries after a library switch left cells blank forever.
- [x] Stale progress and errors from a cancelled scan no longer reach the new library.
- [x] SQLite busy timeout (5 s); id list for priority thumbnails bound as one JSON parameter
      (the statement cache grew without bound).
- [x] One `ThumbnailStore` per directory (two stores overwrote each other's thumbnails).
- [x] Metadata/thumbnail interleave: thumbnails get about as long as the metadata batch, not 85%
      of the time (metadata was ready 3.4x later than necessary).
- [x] Inspector no longer sticks on "Reading metadata…" for an image selected early.
- [x] Reload while scanning every 3 s instead of 2; forgetting a library releases everything.
- [x] Folder open as ghost and library at once now explains itself instead of silently choosing.
- [x] PNG text chunks capped at 16 MB; files over 128 MB are not read whole for thumbnails.

Deferred (ranked by gain), to do later:
- [x] Thumbnail pack/offset/length in `BrowseItem`, packs read with `pread` and no shared lock (speed pass).
- [x] While scanning, no full grid `reloadData` when only thumbnails changed (they reach the cells directly);
      the summary is read only while it is visible (speed pass).
- [x] Index on `file_name COLLATE NOCASE` (first rows of a name-sorted view: 0.2 ms); `kind` needs no index of
      its own (it is in the browse index); month histogram cached (speed pass). Still open: page `items()` for
      libraries beyond 100k.
- [x] `ioConcurrency` by volume type: 6 on a solid-state disk, 2 on anything else (speed pass; 1.7x on the SSD).
- [ ] "Recently Added" uses the embedded date, not when the file entered the library.
- [ ] Refresh stale bookmarks; symlinked files and folders are skipped; zero-byte files are
      marked failed; delete the index of a forgotten library.
- [x] Tests added in the speed pass: scanner cancel mid-batch, priority ordering, ThumbnailLoader across a
      switch, summary with search plus facets, ghost lifecycle at the model level.
- [x] AGENTS.md sweep (round 2), finished in the speed pass: no `.font(...)` in views (symbols use `.dsIcon`),
      the grid's AppKit sizes and colours come from `DS`, spacings and radii are tokens.

## Review round 2 (Opus, UI/UX, 2026-11-17)

Fixed:
- [x] Saved searches: "Save as New Search" is now the primary action; overwriting is a menu choice, and
      the context-menu update only appears on the active search. Deleting a saved search and
      forgetting a library ask for confirmation.
- [x] Slow-click rename only arms when the library is shown plain (no filters or search).
- [x] Filter pills toggle their popover; Midjourney/Camera groups show whenever the view contains them.
- [x] Empty states: "Looking for images…", "No Images", and "No images match “text”".
- [x] Edit > Find (⌘F) focuses the search field; Rescan is disabled when the folder is offline.
- [x] Copy buttons say "Copied" briefly and read "Copy Text" / "Copy Parameters"; Esc clears the
      selection (back to the summary).
- [x] One ghost wording everywhere (`GhostText`): "Ghost · temporary", "Close Ghost", and "Your files are
      never changed".
- [x] Accessibility: grid cells have a name and the source in their label; popover rows expose their
      selected state; slider labelled; ghost button named "Open Ghost Folder"; the ghost icon is
      decorative where text already says ghost; the sidebar honours Reduce Transparency.
- [x] Contrast: tertiary text raised to secondary; Midjourney tint lightened for text.
- [x] Coherence: month header uses the brand typeface; `.monospacedDigit()`/`.fontWeight` removed from
      the app code; `DS.Tint.ok` and `DS.Tint.warning` (distinct from the ghost amber).
- [x] Microcopy: "Clear All" everywhere, "Fit/Fill Thumbnails", "Color", "Sort order".

Deferred (needs a decision or is larger):
- [ ] Sidebar structure: nest Views, folders (M5) and saved searches/selections (M8) under their library
      (disclosure group or a library switcher). Best decided at the start of M5.
- [ ] Filter row at narrow widths: wrap the pills under the title or add an overflow menu/edge fade.
- [ ] Multi-selection inspector state ("12 images") with counted actions; run copy off the main thread.
- [ ] Toolbar layout (inspector toggle at the trailing edge) and menu homes: View > Sidebar/Inspector,
      Library > Save Search; decide Space and double-click for the viewer (M6) and Open in default app.
- [ ] Increase Contrast handling; keyboard access for the date histogram and colour swatches (use a
      palette Picker); popover materials via `glassPanel`.
- [x] Literal sweep (speed pass): spacings and radii outside `DS` are gone (`Radius.large` 12 and `hair` 2
      added; 6 and 10 already existed as `iconGap`, `pillInset`, `iconText`), the filter pills and `PillStyle`
      share one capsule (`PillChrome`), icon sizes sit on a small scale set with `.dsIcon`, the grid's AppKit
      literals are tokens. Left on purpose: the window and column widths, the dash patterns of the ghost
      outlines, the orientation glyphs in the Shape popover, the prompt's line spacing.
- [ ] Specific alert titles; "HD · hd" flag parameters shown as "On"; drag a folder onto the window.

## Review round 3 (Opus, hierarchy, type and colour, 2026-11-17)

Applied (spec in `docs/DESIGN-SYSTEM.md`):
- [x] Real semibold (wght 600) through a font variation; `captionStrong` removed; caption is semibold
      uppercase with +0.6 tracking; title tracking -0.3.
- [x] Mono sizes 0.5 pt smaller than sans on label and meta (even line width); `RichText` mixes
      sans words and mono numbers in one line (header count, footer).
- [x] Hero number on one baseline with its unit; thousands separator pulled in.
- [x] Summary bars neutral (not the accent) with a track and a 2 pt minimum; counts primary; one
      row rule instead of a doubled line.
- [x] Popovers use the dark glass fill (they were the system grey, 3.2:1 text); pill outline 0.20;
      active filter text lightened; filter-group label secondary with a tinted icon.
- [x] Source tints matched in lightness (indigo, green, teal) and `Tint.ok` removed; connected-drive
      icon neutral, offline coral; one 0.15 opacity for tinted fills; 22 pt badges.
- [x] Footer: sans words, mono numbers, no duplicate thumbnail count while scanning.
- [x] Inspector numbers all through the mono; Job ID at label size; "⌘C" hint removed from the button;
      Preferences uses the body role; month headers take their font from the type scale.

Left as is on purpose: base sizes 13/12/11/10, display 40 and title 20, system primary/secondary
text, the 2 pt selection ring, 9% hairline, 16 pt left edge shared by title, month header and grid,
ghost signals, 28 pt rows, 92 pt label column, no glass on the inspector.

## M10: grid layouts and spacing (owner, 2026-11-17)

- [ ] Choose how a folder is shown, at a glance, from the toolbar (one control, remembered per
      project): **Square** (1:1, cropped: today's Fill), **Square, whole image** (today's Fit),
      **Justified rows** (true proportions, every row flush), **Masonry** (columns, true proportions),
      and possibly a **packed / mosaic** layout ("isotope": mixed sizes packed tightly). Confirm the
      last one's meaning with the owner before building.
- [ ] Preferences: horizontal and vertical spacing between images, separately, as numbers with a
      live preview.
- [ ] Notes: the index already stores width and height per item, so rows and columns can be laid out
      without opening files. Layout must stay O(n) and smooth on 100k items; month sections and
      the "fill the row exactly" behaviour must carry over; thumbnail size slider keeps working
      (as target row height or column width).
- [ ] Keep Space-to-view, keyboard navigation and selection ring identical in every layout.

## Icons (owner, 2026-11-17, nice to have)

- [ ] A rounder, more "designed" and less formal line-icon set than SF Symbols, if a good free one
      fits. Candidates to evaluate: Phosphor (MIT, rounded line weights), Lucide (ISC), Tabler (MIT).
      Needs: all icons in one family and weight, consistent with the type (round terminals), usable
      from SwiftUI as template images, and listed in `NOTICE` with its licence. Decide with a
      side-by-side mock like the typeface and sidebar ones.

## Owner notes, 2026-11-17 (later)

- [x] Summary bars: one fixed count column per table so every bar starts and ends at the same x
      (a longer number used to push its bar left). Rule added to DESIGN-SYSTEM.md.
- [x] Hero number: the squeezed thousands separator is centred in its gap.
- [x] Inspector deviations accepted by the owner (2026-11-17) and applied: no rule on value rows (hover highlight), `DS.Tint.location` rose #E2ABC6 reserved for the Location group (M7), "Copy Exposure" as the one filled button for photos.
- [ ] The inspector (right sidebar) must be beautiful, not only technical: a clear focal point,
      calm rhythm, a little delight. Fable was asked to design it (summary, one image, several images,
      folder); apply its design when it arrives.
- [ ] Icons: demo of five free families made (Phosphor regular and duotone, Lucide, Tabler, Iconoir);
      owner to choose, then bundle with licences in NOTICE.

## Owner notes, 2026-11-17 (evening)

- [x] Libraries can be reordered by dragging in the sidebar (order remembered). Quick version for the
      current flat list.
- [ ] Group libraries (one level) with drag and drop, collapse and rename; lives in the library switcher
      of stage 2 (design updated).
- [x] The scan status no longer sits on "Listing files… 0": the listing reports its count every 1000
      entries; a scan that stops with an error now says "Scan stopped · Rescan with ⌘R" in the footer
      instead of leaving a stale status. Measured listing of the 23k real folder: 1.1 s (release).
      Likely cause of the stuck status seen by the owner: two copies of the app scanning the same
      library. Not reproduced in the speed pass (it ran one copy per library); the listing now also
      starts only after the first grid is shown.
- [x] ~~Double click opens the original~~ reverted by the owner: a double click must NOT open Preview. It will open the full-screen viewer (M6); until then it does nothing. Opening in another app is a context-menu choice.
- [x] Inspector preview: sharp previews cached (48) and the wait before decoding cut from 250 to 90 ms.
      Preview source: the cached 512 px thumbnail at once, then the real file downsampled to 1200 px
      (slow on an external disk; the speed review should look at prefetching neighbours).

## Right-click menu and shared actions (owner, 2026-11-17)

- [x] Grid context menu organized in two groups with icons: **Copy** (Prompt, Text Only, Parameters,
      Path) then **Open and locate** (Show in Finder, Open in Default App). One list of actions with
      one name and one icon each (`Actions.swift`, `AppAction`) is shared by the grid menu and the
      sidebar menus, so the same action looks the same everywhere; the icons move to Iconoir later with
      no change at the call sites.
- [ ] Add to the menu when the features exist: **Add to Tray**, **Add to Compare**, **Add to
      Collection**, and "Open With" (a list of apps). Use the same `AppAction` list and icons in the
      inspector buttons, the menu bar and the toolbar.
- [ ] Return key: currently "open in default app"; revisit with the viewer (Space and double click
      open the viewer, a menu key for Open in Default App).

## Speed and quality pass, before the viewer (owner, 2026-11-17)

Order decided: speed and quality pass first (the viewer's ultra-fast navigation needs the same
prefetch and caching), then the full-screen viewer (M6), then the remaining stages.

Done 2026-11-17 (uncommitted until the owner says commit). 113 tests pass (79 before): 95 in Core, 18 in the
new `BlazebunnyTests` target for the app's own logic.

- [x] Animated backdrops removed (owner: speed beats flourish): the window light and the sidebar glow are
      now still gradients. Idle CPU went from **9 to 16% to 0.0%** (measured with `ps`).
- [x] **Stutter when opening and closing the side panels.** Measured first: the layout pass itself was cheap
      (0.1 ms); what jumped was every thumbnail being resized and re-wrapped on every frame, while AppKit and
      SwiftUI animate the panel. Now the rows keep the width they had while a panel slides (`JustifiedFlowLayout.
      layoutWidth`), and when the width has rested for 60 ms the grid reflows **once** and the thumbnails on
      screen **glide** to their new places in 0.24 s, ease-out (first-last-invert-play with layer transforms;
      thumbnails that were off screen fade in, nothing else moves, none of it with Reduce Motion). The image at
      the top left stays where it is, so the same pictures are in view before and after, also deep in a
      library. Dragging the window edge still reflows live. The thumbnail size slider and ⌘+/⌘− use the same
      glide (at most one reflow every 0.1 s while dragging: 16 layout passes for a drag that took 80); Fill/Fit
      cross-fades. What is left of the cost of a panel toggle (about 100 to 160 ms of main-thread CPU spread
      over its animation) is AppKit's split view and SwiftUI laying out the panels: the grid's share in a
      profile is about 2%.
- [x] **Dragging libraries to reorder.** Cause: each library row carried a double-tap gesture and a
      simultaneous tap gesture; a SwiftUI gesture on a list row makes the list wait for the gesture to fail
      before it can select or drag the row. The rows now carry no gesture: `RowClicks`, a view behind the row
      that is never hit, watches mouse-down events as they pass (two clicks: rename; one click on the selected
      row, not held and not moved: slow-click rename). The list's own `.onMove` does the drag with its own
      insertion line. The same watcher works for folders and saved searches, and nothing stands in the way of
      `.draggable` / `.dropDestination` when libraries get groups. **Not verified by hand**: the screen was
      locked during this work, so no real drag could be made; the owner has to try it.
- [x] **Inspector preview.** The grid's thumbnail shows at once (no grey flash: it is set in the same pass
      as the selection). The original is decoded off the main thread at the size the panel can show (768 px
      for the default panel on a Retina screen, not 1 200), only when the thumbnail is not already enough (on
      a non-Retina screen it is: the original is never read). While an arrow key is held nothing is decoded.
      When the selection rests, the next two images in the direction of travel and the one behind are decoded
      one after the other at low priority, kept in a 192 MB cache, and cancelled when the selection moves
      on; the sharper image cross-fades in. `PreviewModel` and `PreviewDecoder` are written for the viewer.
      Larger stored thumbnails are **not** justified: a real 23k library's 512 px thumbnails average 57 KB
      (1.3 GB); 1 024 px would be about three to four times that (4 to 5 GB per 23k, about 20 GB per 100k).
- [x] **Thumbnails without the index lock**: each grid item carries its thumbnail's location, packs are read
      with `pread` on any number of threads, requests of cells that scrolled away are cancelled, and the
      memory cache is bounded by bytes (192 to 512 MB by the Mac's memory; it held 3 000 images whatever
      their size).
- [x] **Reads never wait for the scanner**: the index has a writer connection and two read-only ones (lists,
      lookups) on the same WAL database.
- [x] **No full grid reload for thumbnails**: the scan hands each batch of thumbnails to the grid, which
      fills the cells on screen; the grid's items are read again only when files were listed or metadata was
      read. The summary is read only while the inspector shows it; the source counts of the filter row come
      from the items in memory.
- [x] **SQL**: schema 4 adds `items_browse`, one index in date order that holds everything the grid, the
      counts, the facets and the summary read, so those queries never touch the wide rows (prompt, XMP). About
      15 MB per 100k items, built in a fraction of a second at the first launch after the update; the plain
      date index is dropped. `items_name` for name-sorted views. Query plans checked with EXPLAIN QUERY PLAN
      on a generated 100k index: SQLite, having no statistics, started from the big match and sorted, so the
      index is chosen in code (the browse index for a whole library by date, the folder index inside a
      folder, SQLite's own choice for a search with at most 5 000 matches and for a view by name). Month
      histogram: the dates only, grouped in Swift, kept until the index changes. FTS5 needed no change (the
      match itself takes 1 to 6 ms; a one-letter prefix 27 ms): no `prefix` index, no rebuild. `PRAGMA
      optimize` is not used (no gain once the index is chosen in code).
- [x] **Launch**: the first rows are read off the main thread while the window is being built, the scan
      starts after the first grid is shown, counts are three small index scans. Launch no longer grows
      with the library (about 400 ms at 23k and at 100k). The 300 ms budget is **not met**: what remains is
      AppKit and SwiftUI creating the window (the app's own code is about 3% of the main thread's work in a
      launch profile).
- [x] **Scan**: 6 files at once on a solid-state disk, 2 on anything else or unknown (`VolumeKind`, from the
      disk's own description in IOKit). A USB enclosure that does not say what it holds counts as unknown.
- [x] **SwiftUI**: `ContentView` reads only what changes rarely; the toolbar controls, the header row, the
      grid, the placeholder, the library count in the sidebar and the preview image each read their own
      state, so a scan's progress, the thumbnail size or a step through the images redraws one small view.
      Fonts are made once (every text asked Core Text for its font at every draw). The scan reports about
      ten times a second instead of after every batch. While an arrow key is held the image follows every
      step and the text of the inspector follows ten times a second.
- [x] **Code quality**: `LibraryIndex` and `LibraryModel` split by concern, `GridView` into view, layout
      and cells; the grid's month sections and positions are a `GridSnapshot` made off the main thread;
      dead code removed (`ThumbnailLoader.missing`, the per-view month loop, `PreviewImage`'s own loader);
      literals moved to `DS` (see review round 2); no Swift 6 warnings.

### Before and after

Same Mac (M4 Max, internal SSD), release builds, generated data only. "Before" is the last commit with the
same timing code added. The app figures were taken with the screen locked (the window is drawn but not
shown): CPU time of the main thread is what the app itself spent; wall-clock times include the main
thread waiting for the window server and are best read as "not worse than".

Index queries, `swift run -c release bbscopebench --extra` (100 000 items in 1 109 folders, rows shaped like a
real library's: 2.6 KB each; warm; best of 5):

| What | Budget | Before | After |
|---|---|---|---|
| Whole library: the grid's items | 150 ms | 68 ms (206 with the counts, facet and summary the reload also read) | 22 ms |
| Filter by source, whole library | 100 ms | 177 ms | 18 ms |
| Search, word in most items: first rows / all | 100 ms | no first rows / 331 ms | 14 ms / 47 ms |
| Search, selective word | 100 ms | 32 ms | 13 ms |
| Search, one letter | 100 ms | not measured | 77 ms |
| Folder of 8 000 items: the grid's items | 150 ms | 5.5 ms | 6.9 ms |
| View by name: first rows / all | 50 / 150 ms | 138 ms / 138 ms (in the `sqlite3` shell) | 0.2 ms / 147 ms |
| Month histogram, whole library | n/a | 67 ms every time | 8 ms once, then kept |
| Summary, whole library (now only while shown) | n/a | part of every reload | 37 ms |
| One image's detail while a scan writes (median / worst) | n/a | 24 ms / 72 ms | 0.006 ms / 0.04 ms |
| 8 000 thumbnail reads on 8 threads, idle / while a scan writes | no lock | 101 ms / 35 s | 10 ms / 9 ms |
| At 23 000 items, what one reload read: whole library / filter / search | 30 ms | 42 / 34 / 67 ms | 4.7 / 3.3 / 10 ms |
| Writing: 100 000 new rows / their metadata | n/a | 1.6 s / 39.8 s | 4.8 s / 41.8 s |

The app, `--bench` on generated folders of 23 012 and 100 000 images (`before / after`, 23k then 100k):

| What | Budget | 23k | 100k |
|---|---|---|---|
| Warm launch to a grid with its thumbnails | 300 ms | 529 to 557 / **394 to 420 ms** | 765 to 788 / **398 to 421 ms** |
| Switch to the whole library: first rows | 50 ms | 36 to 40 / 24 to 36 ms | 39 / 26 to 33 ms |
| Switch to the whole library: complete | 150 ms | 68 / 34 to 55 ms | 154 / 65 to 73 ms |
| Filter by source: complete | 30 / 100 ms | 48 to 71 / 15 to 32 ms | 131 to 171 / 45 to 56 ms |
| Search, common word: first rows | 30 / 100 ms | 187 (the full list) / 23 to 31 ms | 278 to 306 / 20 to 26 ms |
| Main thread per reload (applying the items to the grid) | small | 6 / 0.2 ms | 12 to 28 / 0.2 ms |
| Arrow key held, 60 images: main-thread CPU | fluid | 1 932 / 517 to 656 ms | 1 943 / 472 to 545 ms |
| Size slider dragged: main-thread CPU, layout passes | fluid | 826 / 444 to 495 ms, 80 / 16 | 843 / 451 to 546 ms, 80 / 16 |
| Fill / Fit: main-thread CPU | fluid | 46 / 20 ms | 51 / 22 ms |
| Filter change: main-thread CPU | fluid | 76 / 32 to 42 ms | 77 / 35 to 45 ms |
| Inspector open or close: main-thread CPU | fluid | 176 / 151 to 159 ms | 169 / 159 to 166 ms |
| Sidebar open or close: main-thread CPU | fluid | 143 / 101 to 119 ms | 128 / 127 to 139 ms |
| Fast scroll (30 000 pt/s): thumbnail wait, median / 95% | no lock | 3.9 / 6.2 ms / 3.7 / 5.9 ms | 4.2 / 6.1 / 3.4 / 5.5 ms |
| Memory after the whole bench | bounded | 422 / 169 to 241 MB | 217 / 238 to 317 MB |
| Idle CPU | about 0% | 0.0 / 0.0% | 0.0 / 0.0% |

Also measured: preview of 8 MB PNGs stepped every 0.6 s on the internal SSD: sharp 107 to 132 ms after every
step before; after, 105 to 120 ms for the first and at once for each next one (already decoded). Scan of the
23k folder (`bbbench`): 31.9 s at 2 files at once, 18.6 s at 6. First scan in the app: the grid was fully
reloaded 20 times at 23k (47 at 100k) taking up to 14 ms (27 ms) of the main thread each; now 18 (44) times
taking up to 1.5 ms (0.2 ms).

Inferred, not measured: the preview on an external disk (no such disk with generated data: the gain there
should be larger, since each original is read once, in advance, and never when the thumbnail is enough);
scrolling at 120 Hz and the feel of the glide (no screen was on); the thumbnail path during a scan inside
the app (measured in `bbscopebench` only). Scrolling itself did not change (the cells were already cheap);
flinging back over a thousand thumbnails now decodes them again where the old cache had kept all of them,
which is the price of the bound on memory.

### Remaining

- [ ] The owner tries by hand: dragging libraries, slow-click and double-click rename, the glide when the
      side panels open and close and when the slider moves, arrowing with the inspector open.
- [ ] Launch under 300 ms: only a lighter window could do it (a plain AppKit window, or showing the grid
      before the side panels exist). Decide whether it is worth it.
- [ ] A view sorted by name at 100k takes 147 ms to complete (its first rows are immediate).
- [ ] The first listing of a new library writes rows three times slower (4.8 s per 100 000 files) because of
      the two new indexes; it happens once per file and is small next to reading the disk.
- [ ] During the first scan the grid still reloads every 3 s while metadata is read (dates and order change);
      a diff that moves cells instead would keep the scroll position steadier.
- [ ] Page `items()` beyond about 300k items; `SidebarTableTweaks` searches the window for the table at
      every update (about 5 ms at launch).
- [ ] Changed on the way, to confirm: a new folder, filter, search or sort starts at the top of the grid (it
      kept the old scroll offset); the inspector keeps its scroll position while stepping through images; the
      main window's default size is 1440 x 900 (the size was attached to the Settings scene and did nothing).

## Thumbnails: format, size, placeholder, decode path (owner, 2026-11-18)

The owner's words: thumbnails "must be super fast", like Midjourney's web grid (small previews, a colour
placeholder that fades into the image). Decided before: no 1 024 px thumbnails. Everything below was
measured on generated data only: 21 source images made in code (7 photo-like, 7 flat illustrations, 7
noisy generative pieces; 1 to 11 megapixels; PNG), and a folder of 12 000 copies of them. Same Mac as
the speed pass (M4 Max, 12 + 4 cores, internal SSD, 2x display). The shootout tool is a throwaway and is
not in the repo.

### Format shootout (512 px thumbnails)

Quality is SSIM on luma against the uncompressed 512 px thumbnail; decode is ImageIO as the grid calls
it; "8 at once" is the time per thumbnail with 8 threads decoding.

| Format, setting | Average size | SSIM | Encode | Decode, 1 thread | Decode, 8 at once | First decode in a process |
|---|---|---|---|---|---|---|
| JPEG 0.75 (kept) | 61.0 KB | 0.9909 | 0.7 ms | 0.79 ms | 0.11 ms | 6 ms |
| JPEG 0.60 | 43.5 KB | 0.9829 | 0.6 ms | as 0.75 | as 0.75 | 6 ms |
| HEIC 0.70 (about the same SSIM as JPEG 0.75) | 37.0 KB | 0.9873 | 17.9 ms | 2.45 ms | 0.40 ms | 93 ms |
| AVIF 0.70 (about the same SSIM) | 35.3 KB | 0.9863 | 29.9 ms | 8 to 9 ms | about 2 ms | 99 ms |
| WebP, JPEG XL | not possible: ImageIO reads them but cannot write them (macOS 15 to 27), and a third-party encoder is against the rules | | | | | |

- **At equal size** (the size of JPEG 0.75) SSIM is 0.9909 for JPEG, 0.9945 for HEIC, 0.9943 for AVIF.
  **At equal SSIM** HEIC needs 61% of the bytes and AVIF 58% (photo-like 63 / 64%, flat 33 / 33%, noisy
  generative 86 / 77%). On colour, HEIC and AVIF are worse: PSNR over red, green and blue at equal size is
  33.7 dB for JPEG and 32.3 dB for both (they halve the colour resolution; saturated edges show it).
- **Decode is what a fast grid pays for**, and JPEG wins it by 3 to 4 times over HEIC and 10 times or more over
  AVIF. A JPEG can also be decoded straight to half its size (0.56 ms on one thread, 0.08 ms with 8 at
  once); HEIC and AVIF cannot (0.56 and 2.1 ms with 8 at once, no faster than whole).
- **Reading is not the cost.** Warm, a 61 KB thumbnail is read from its pack in 0.003 ms. Cold (file
  cache bypassed): 0.18 ms for 61 KB, 0.145 ms for 37 KB, one at a time; 0.026 and 0.022 ms with 8 at
  once. A smaller file saves 0.03 ms of a cold read and costs 1.7 ms (HEIC) or 7 ms (AVIF) of decode.
- **Encode** runs during scans: 0.7 ms for JPEG is nothing next to decoding the original; 18 to 30 ms
  would be a visible part of a scan of small images.
- **Choice: JPEG, 512 px, quality 0.75, unchanged.** No pack-file change is needed. The only thing HEIC
  would buy is disk space (about 3.8 GB instead of 6.2 GB per 100 000 thumbnails of this kind); JPEG at
  0.60 would save 29% with a measurable loss (SSIM 0.983 against 0.991 shown 1:1). Both are the owner's
  call; neither makes anything faster.

### Size shootout

What the screen shows (the stored thumbnail stretched or shrunk by the layer, linear filtering) against
the original scaled straight to that size; SSIM, JPEG 0.75, all 21 images, the long side in pixels:

| Stored | Size | 170 px | 256 px | 340 px | 512 px | 680 px | 928 px |
|---|---|---|---|---|---|---|---|
| 640 px | 90 KB | 0.946 | 0.978 | 0.986 | 0.990 | 0.976 | 0.944 |
| **512 px** | 61 KB | 0.960 | 0.990 | 0.991 | 0.991 | 0.960 | 0.922 |
| 384 px | 37 KB | 0.973 | 0.992 | 0.986 | 0.962 | 0.930 | 0.888 |
| 320 px | 28 KB | 0.981 | 0.990 | 0.977 | 0.942 | 0.907 | 0.861 |
| 256 px | 19 KB | 0.987 | 0.991 | 0.958 | 0.913 | 0.875 | 0.827 |

Noisy generative images are the worst case: stored at 512 they score 0.991 at 512 px, 0.930 at 680 and
0.848 at 928; stored at 384, 0.936 at 512; at 320, 0.903.

Where those sizes are, on a 2x display (`JustifiedFlowLayout`: cells grow from the slider's value to
fill the row, so a cell is 1.0 to about 1.3 times the slider's value):

- **Smallest cells** (slider 80, cells about 85 pt): a picture is 170 px on its long side in Fit, 255 px
  in Fill for 3:2 and 302 px for 16:9.
- **Default** (slider 160, cells 169 to 191 pt): 340 to 382 px in Fit; 507 to 573 px in Fill for 3:2,
  600 to 680 px for 16:9.
- **Largest** (slider 360, cells 390 to 470 pt): 780 to 940 px in Fit, 1 200 px and more in Fill.

So: a 512 px thumbnail is first enlarged when the picture is wider than 512 px on screen, which is a Fit
cell above 256 pt, or a Fill cell above 171 pt (3:2) or 144 pt (16:9). **512 px is the smallest size
that is not enlarged at the default cell size**; 384 and 320 are (0.962 and 0.942 where 512 gives 0.991;
0.936 and 0.903 on noisy images). **No single size fits all**: at the largest cells 512 px is already
enlarged 1.6 to 1.8 times today (0.92; 0.85 on noisy images), and at the smallest cells it is shrunk
three times by the layer, which loses more than a smaller image would (0.960 against 0.987).

- **Small end, done**: cells that show at most 256 px decode the JPEG at half size (`ThumbnailDecoder.
  smallPixel`). No second tier on disk: the JPEG decoder makes the half-size image directly.
- **Large end, proposal, not done** (owner's decision): keep 512 px on disk and, at the top slider
  sizes, replace the few thumbnails on screen (6 to 12) with a decode of the original once scrolling
  rests, as the inspector's preview already does; costs no disk space, needs the disk attached. The
  alternative is 640 px thumbnails: 48% more bytes for 0.976 instead of 0.960 at 680 px.

### What was slow, and what changed

- [x] **Showing a thumbnail cost the main thread about 0.6 ms**, half of all its work in a fast scroll.
      Cause (found with `sample`): Core Animation draws an image again on the main thread, when its layer
      is first shown, unless the image is already in the window's colour space and in plain 8-bit BGRA
      (`CA::Render::copy_image`: for an image straight from ImageIO it asked ImageIO for a surface; for an
      sRGB bitmap on a wide-gamut display it converted the colours). Thumbnails are now decoded into
      that layout and the window's colour space on the decoding thread (`ThumbnailDecoder.decodeForLayer`,
      `ThumbnailLoader.displayColorSpace`, updated when the window changes display).
- [x] **Decoding did not use the cores.** `CGImageSourceCreateImageAtIndex` with "cache immediately"
      takes 0.55 ms per thumbnail on 1 thread and still 0.55 ms per thumbnail on 16 (it decodes one at
      a time). ImageIO's thumbnail call takes 0.79 ms on 1 thread, 0.21 on 4, 0.11 on 8, 0.085 on 16. The
      grid uses that one (`ThumbnailDecoder.decode`). One thumbnail now costs more processor time in
      total (about 1.4 ms on one core with the colour conversion, against 0.55), spread over every core
      and none of it on the main thread.
- [x] **Half-size decode for small cells** (above). At the smallest size, a 30 000 pt/s fling over 5 300
      cells: 95% of thumbnails shown within 7.8 to 10.9 ms against 12.6 to 16.1 ms decoding them whole,
      2 to 7 stalls over 8.3 ms against 6 to 16; a quarter of the memory per cell. The main thread's time
      is the same (1.4 s: at that size it is AppKit making and placing 2 600 cells a second).
- [x] **Placeholder.** Each thumbnail's colours as 16 samples (4 x 4, 16 bits each: 32 bytes,
      `ThumbnailPlaceholder`), worked out from the thumbnail when it is made and stored in a table of
      their own (`item_placeholders`, schema 5): the browse index and the grid's query are untouched.
      The app reads the table once when a library opens, off the main thread. A cell with no decoded
      thumbnail draws the colours (a 4 x 4 image stretched by the layer with linear filtering: no blur
      filter, nothing over the image) where the picture will be, and the thumbnail replaces them. It
      fades in over them (0.18 s) only when the cell has waited 50 ms or more (a first scan, a cold
      start), never when scrolling faster than 1 500 pt/s, never with Reduce Motion.
- [x] **Libraries from before** (schema 4): the migration only creates the empty table. Their thumbnails
      keep showing as they are; their colours are worked out from the packs in the background after
      the first grid is up (`PlaceholderBackfill`: 12 000 in 0.6 s; at that rate 5 s per 100 000), with or
      without the library's disk. Packs may hold more than one format (the decoder reads the format
      from the bytes), so a later change of format needs no change of layout; a thumbnail whose bytes
      are not where the grid's item says is looked up again in the index.
- [x] **Scan: files at once by the number of cores** on a solid-state disk (`VolumeKind`: cores minus 2,
      at least 6, at most 12; it was 6). Making a thumbnail is decoding the original, and the disk keeps
      up: 12 000 PNGs in 98 s at 6, 57 s at 12, 48 s at 16.
- [x] **First scan: the thumbnails on screen were not made first.** Right after a reload the grid did not
      know yet which cells were visible, so the scan worked through files nobody was looking at until the
      next reload: on the 12 000 folder the first thumbnail appeared 6.9 to 8.0 s after launch. The grid now
      asks again once the rows are laid out: 1.2 s, for the whole first screen.
- [x] **Scan status stuck on "scanning".** Progress reports hop to the main thread one by one and two could
      arrive out of order; on a scan with nothing to do, "done" was sometimes overwritten by the report
      before it (seen once in eight runs of the bench, which then waited for ever). Late reports are dropped.
- [ ] **Not needed, measured**: read-ahead in the scrolling direction (a cell waits 2 ms for its
      thumbnail, 95% under 4.4 ms: less than a frame, and the colours are there meanwhile); a larger or
      differently sized decoded cache (flinging back over 1 900 cells re-decodes 1 300 of them with no
      stall over 8.3 ms; the bound stays 192 to 512 MB by bytes, which is four times as many cells
      when they are small).

### Before and after

App figures: `--bench` on the 12 000 folder, window 1440 x 900 on a 2x display, warm library, release
build, a copy of the app with its own preferences domain. Ranges are 5 runs before and 6 to 14 after, on
a quiet machine; the window was sometimes hidden behind the lock screen (the numbers did not differ).
While other programs kept the Mac very busy (load average 100 to 360) the fast scroll took 740 to 834 ms of
main-thread CPU after and 1 844 to 1 996 ms before, with 0 to 6 stalls over 8.3 ms after and 54 to 59 before. "Before" is commit 23cb747.

| What | Before | After |
|---|---|---|
| Pack size per 100 000 thumbnails (generated set; a real library averages 57 KB) | 6.2 GB | 6.2 GB (format unchanged) |
| Index per 100 000 items | 279 MB | 284 to 288 MB (+5 to 9 MB of placeholders) |
| Grid query, 100 000 items (`bbscopebench --placeholders`) | 26.0 ms | 25.4 ms |
| Reading every placeholder, 100 000 (once per library, off the main thread) | n/a | 29 ms, about 10 MB in memory |
| Saving 100 000 thumbnails to the index | 0.50 s | 0.98 s with their colours (5 µs each) |
| Scan, 12 000 PNGs of 1 to 11 megapixels, internal SSD (`bbbench`) | 98.4 s (122 thumbnails/s) | 52.4 s (229/s); 99.2 s with placeholders at the old 6 files at once |
| Scan on an external USB disk (kind unknown: 2 files at once), 1 200 of the same PNGs | not measured | 84.6 s (14 thumbnails/s, 73 MB/s: the disk is the limit; 68 s at 6 at once) |
| First scan in the app: first thumbnail on screen | 8.0 s | 1.2 s |
| Fast scroll, 30 000 pt/s for 3 s (1 740 to 1 800 cells): main-thread CPU | 1 681 to 1 868 ms | 632 to 714 ms |
| Fast scroll: stalls over 8.3 ms / over 16.7 ms | 42 to 56 / 0 to 32 | 0 to 1 / 0 |
| Fast scroll: wait for a thumbnail, median / 95% / worst | 5.6 to 5.9 / 12.6 to 21.8 / 22 to 33 ms | 1.9 to 2.5 / 3.3 to 4.4 / 5 to 10 ms |
| Fling back, 60 000 pt/s for 2 s: main-thread CPU | 934 to 1 006 ms | 430 to 484 ms |
| Fling back: stalls over 8.3 ms; wait, median / 95% | 36 to 67; 8.4 to 10.2 / 22 to 29 ms | 0 to 1; 2.1 to 3.9 / 3.9 to 8.2 ms |
| Slow scroll, 3 000 pt/s: main-thread CPU | 500 to 601 ms | 424 to 432 ms |
| Open a folder: wait for its thumbnails, median | 11.8 to 13.3 ms | 3.5 to 4.2 ms |
| Cell draw cost of the placeholder in a fast scroll (`sample`, main thread) | n/a | 4 of about 300 busy samples (about 1%) |
| Warm launch to a grid with its thumbnails | 428 to 563 ms | 377 to 435 ms (two runs of fifteen: 640 and 695) |
| Memory after the scroll phases: resident / physical footprint | 807 to 887 MB / 404 MB | 214 to 279 MB / 108 MB |
| Idle CPU | 0.0% | 0.0% (0.01 s of CPU in 20 s) |
| Side panels, size slider, Fill / Fit, filter, search, arrow keys | | unchanged (within a few ms) |

About the memory line: the bound on decoded thumbnails is the same (512 MB on this Mac). The old images
lived in surfaces and purgeable memory that the system counts differently (518 MB more was "reclaimable"),
and the new bitmaps are only counted once the app itself touches them, so the figures say "not worse",
not "four times less".

### Not verified, needs the owner's eyes

- Sharpness at the largest cell sizes (unchanged by this work, and soft by the numbers above) and at the
  smallest (should be a little crisper: half-size decode instead of shrinking three times).
- The placeholder colours and the fade: seen only in pictures of the window's layers taken by the
  bench (`BB_THUMB_DELAY_MS=400 BB_SNAPSHOT_DIR=...`), where the colours are in the right place and the
  image fades over them. Those pictures do not show the layer's smoothing, so on screen the colours
  should be a soft blur where the pictures show sixteen blocks. Whether 0.18 s and the 50 ms threshold feel
  right, and whether a fade on the first screen at launch is wanted, only a screen can tell.
- The scan with 12 files at once while using the app: the scan runs at utility priority and nothing was
  slower in the bench, but nobody scrolled a real library during a real scan.
- Colours on a display with another profile, and moving the window between two displays.

### Decisions for the owner

- Disk space or not: HEIC would make packs 39% smaller (3.8 GB per 100 000 instead of 6.2) at 3 to 4
  times the decode time and 25 times the encode time; JPEG 0.60 would make them 29% smaller with a small
  measurable loss. Recommendation: neither.
- The largest cells: originals for the cells on screen at the top slider sizes, 640 px thumbnails, or
  leave them as they are.
- 12 files at once on a solid-state disk (it was 6): keep, or cap lower on laptops.

## Tactile port: speed check (2026-11-25)

`--bench` on a generated folder of 12 000 small PNGs (`--ghost`, so every run starts with a first scan
and the phases start once it is done), window 1803 x 1216 on a 2x 60 Hz display, release builds. "Before"
is 146da78 (the last commit before the Tactile language), "first port" is 143e6de, "after" is this
change; 3 to 4 runs each, alternated. Main-thread CPU per phase; stalls are waits over 8.3 ms.

| What | Before | First port | After |
|---|---|---|---|
| Folder / whole library | 58 to 87 / 51 to 72 ms | 145 to 185 / 147 to 178 ms | 98 to 124 / 102 to 123 ms |
| Filter by source on / off | 27 to 33 / 23 to 29 ms (1 to 2 stalls) | 203 to 234 / 194 to 253 ms (2 to 27) | 86 to 103 / 75 to 92 ms (0 to 2) |
| Search, common word / clear | 44 to 58 / 37 to 46 ms | 256 to 282 / 221 to 256 ms (6 to 29 stalls) | 82 to 87 / 72 to 76 ms (1) |
| Arrow key held, 60 images | 629 to 804 ms, 7 to 12 stalls | 707 to 884 ms, 13 to 26 | 585 to 760 ms, 13 to 21 |
| Twelve slow selection steps | 226 to 280 ms | 407 to 480 ms | 360 to 371 ms |
| Sidebar open or close (each) | 30 to 148 ms | 32 to 187 ms | 105 to 165 ms |
| Fast scroll / fling back | 800 to 938 / 536 to 582 ms | 912 to 983 / 290 to 608 ms | 709 to 872 / 521 to 534 ms |
| Size slider dragged | 346 to 388 ms | 371 to 400 ms | 334 to 385 ms |
| Memory after the bench | 162 to 225 MB | 214 to 263 MB | 257 to 305 MB |

What the first port cost, found with `sample` and by switching pieces off one at a time:

- [x] **Rolling digits** (`contentTransition(.numericText)`). SwiftUI draws the roll on the main thread,
      in Core Graphics, blurring every glyph for every frame. The summary's 40 pt total alone cost about
      120 ms of the main thread per filter change; the header subtitle, the status bar, the gauge and the
      share bars added the rest. The total now rolls with `RollingNumber` (each changed digit slides in,
      offset and opacity composited by Core Animation); the others change in place.
- [x] **The gauge animated again on every change** (0.6 s of redrawing the summary). It now draws itself
      once, as the charts rule says, and moves at once afterwards.
- Not the cause, measured: the shell gradient, the well's inner shadow and the card's shadow (switching
  all three off changed nothing).

Still open:

- [ ] Folder, filter and search cost about 40 to 60 ms more of the main thread than before (no stalls
      to speak of): the summary's charts lay out again on every change. A slow selection step costs about
      8 ms more and the sidebar toggle more too; `sample` shows ordinary SwiftUI layout and rendering
      spread over the inspector, no single cause.
- [ ] Memory after the bench is about 80 MB higher.

## Review round 3 (Fable, code review and bug hunt, 2026-12-08)

Fixed, with tests (`ReviewPassTests`, `ReviewPassModelTests`, one more in `GridSnapshotTests`):

- [x] **A library whose folder was away opened empty.** The library id comes from the volume, and a
      folder that cannot be reached has no volume to ask: the id came out different, so the app made a
      new, empty library instead of showing the index ("Folder not connected", nothing to browse), and
      when the disk was plugged in it scanned everything again into that second library. A folder that
      is away is now matched to the library that remembers its path (`LibraryLocation.directory`); a
      library opened in a stand-in place is opened again in its own when the folder is back.
- [x] **The viewer could show an image of the library opened before.** Its cache of decoded originals
      goes by item id, ids start from 1 in every index, and only the inspector's cache was emptied on a
      library change (also true after closing a ghost).
- [x] **A scan that stopped left its status behind.** A disk pulled or a folder moved during a scan left
      "Reading metadata…" and the running dots in the status bar for good; a folder that was gone before
      the scan started was reported "Up to date" and "No Images". `FolderScanner.run` now says whether
      it ran to its end, the model goes back to rest and looks at the folder again. The app also looks
      again when it comes to the front, so a folder that is back without a disk being mounted is scanned.
- [x] **A folder that is no longer in the index showed the whole library** (a selected folder or a saved
      search scoped to a folder that was removed or renamed on disk). It now shows nothing
      (`LibraryIndex.folderScope`).
- [x] A write that failed half way (a full disk) left the ids of rolled-back folder rows in memory: the
      next scan in the same session attached files to no folder, or to another one.
- [x] A cancelled scan kept listing the folder to its end (minutes on a large or slow disk, while the
      next library's scan wanted the same disk); the listing now stops at the next report.
- [x] Copy Prompt read one row per selected image on the main thread (everything can be selected); it
      now reads off the main thread.
- [x] Small ones: Shift-click in the Date popover could index past the months after they were read
      again; a library that failed to open kept the saved searches and thumbnails of the one before; a
      scan failure of the library before stayed in the status bar of an offline one; a grid path from
      another list could land on an item of another month (`GridSnapshot.position(of:)`).

Speed, before / after (same Mac, release builds; no query or scan path changed, checked because the
scanner and the index were touched). `bbscopebench`, 100 000 generated items:

| What | Before | After |
|---|---|---|
| Whole library: first 400 rows / complete | 0.08 / 104.5 ms | 0.08 / 95.8 ms |
| Folder of 8 000: first 400 rows / complete | 0.30 / 34.7 ms | 0.26 / 32.6 ms |
| Grid reload: whole library / source filter | 24.6 / 20.6 ms | 26.1 / 20.3 ms |
| Grid reload, search: common word / one letter / selective | 49.8 / 80.4 / 14.2 ms | 50.7 / 79.6 / 13.4 ms |
| Items by name, whole library | 217.3 ms | 211.7 ms |
| Summary / counts | 40.6 / 12.6 ms | 39.1 / 14.4 ms |
| Month histogram, whole library (first call) | 14.9 ms | 12.7 ms |

`bbbench` on a generated folder of 3 000 PNGs (640 px, 33 MB), 12 files at once: listing 0.1 s before
and after; metadata and thumbnails 1.9 to 2.2 s before (2 runs), 1.8 to 2.8 s after (5 runs, one slow).
Both are within the noise of the machine: nothing is faster or slower.

Found and left (not broken enough, or a decision for the owner):

- [x] **Online-only (dataless) files.** The scanner opened every file, so scanning a folder kept in
      iCloud Drive or Dropbox downloaded all of it. Done 2026-12-10 (owner: "do what the user naturally
      expects"): a browser does not download the cloud behind the user's back.
      - The listing marks a file whose `lstat` has `SF_DATALESS` (`OnlineOnly`), which reads no contents.
        It is indexed with name, size and date; its metadata and thumbnail wait (state 4, `holdOnline`).
        A file read before the cloud freed it keeps what was read.
      - The grid draws a quiet cloud in its empty cell (tooltip and VoiceOver say "online only"); the
        status bar says "N online only".
      - Opening one (the viewer, Open in Default App) downloads it, as the Finder does, and it is read at
        once, thumbnail first. The inspector has a Download key for one image. Selecting, arrowing and the
        viewer's look-ahead never download.
      - Downloading all of them is an explicit choice per library: a click on "N online only" asks, with
        the count and the size; the library's menu turns it off again.
      - Checked on real iCloud Drive with generated images evicted by `brctl evict`: after a scan the
        files are still dataless; after the choice they are downloaded and read.
      - Cost: one `lstat` per file in the listing, about 1 µs (3 700 files in 3 to 5 ms; 100 000 about
        0.1 s, off the main thread). `bbbench` on 3 000 generated PNGs: listing 0.1 s, as before.
      - Fable review, same day, fixed: turning the download off now restarts a running scan (it kept
        downloading to the end); quick on/off changes are written in order; a download in flight no
        longer stays "Downloading…" after a library switch (ids repeat across libraries); the viewer
        downloads the image it rests on after 150 ms, not every image arrowed through, and downloads
        wait on their own queue, not the cooperative pool; a file read before it went to the cloud
        is downloaded when opened but no longer starts a rescan for nothing; a file due a new read
        (detection update) that goes to the cloud waits in its own state (5) and is due again once
        downloaded, instead of losing the update; held files no longer count as read in the lap.
      - Left: the viewer and the inspector check `lstat` on the main thread for the image shown and its
        neighbours (at most six per step, microseconds on a local disk; a stalled network share could
        hold it).
      - Tests: `OnlineOnlyTests` (7).
- [ ] Libraries left by the first bug above may still be in `Application Support/Blazebunny/Libraries`
      (a second copy of an index and its thumbnails). Nothing deletes them; the same job as "delete the
      index of a forgotten library" above.
- [ ] A file that failed once (metadata or thumbnail) is not tried again until its size or date changes.
- [x] A PNG with a chunk of 16 MB or more before its image data is recorded as failed (no size, no
      date); a PNG with many large chunks before the image data is read through to them. Fixed
      2026-12-10: the walker (`ByteWindow`) jumps over the chunks it does not need with a seek, reads
      text chunks up to 16 MB and skips larger ones; PNGs that failed are read again once (M9).
- [x] `Library.init` opens the index (and runs a migration, if one is due) on the main thread when a
      library is selected. Measured 2026-12-10 (`bbscopebench`, 100k rows): opening takes 0.22 ms, so it
      stays. Rule kept from here on: no heavy migration at open; work that walks every row (such as the
      M9 re-read) runs in the scan, off the main thread.
- [x] While the viewer is open, a scan that removes the image on screen leaves it there with no title.
      Fixed 2026-12-10: the viewer moves to the image now at that place (closes on an empty grid), and a
      selection loses the images a scan removed (`BugPassModelTests`).
- [x] Deleting the selected saved search selects the library but keeps the search's filters. Fixed
      2026-12-10: it selects the library through `selectSidebar`, which resets the query.
- [x] (Done in 67bf9b7: the tests ask the loader again.) The app's tests can fail when the Mac is short of memory: three `ThumbnailLoaderTests` expect a
      thumbnail to still be in the loader's `NSCache` right after it was loaded, and `NSCache` empties
      itself when the system reports memory pressure (seen in 9 runs of 100 with the pressure level at
      "warn" and 50 GB of swap in use, in none of 90 once it was back to normal). Not a fault of the
      app; the tests could ask the loader again instead of looking into the cache.

## Review round 3, pass 2: the summary and the rest of the UI (Fable, 2026-12-08)

The owner's point: the gauge for "with a prompt" took the first and biggest place of the summary
for a ratio many libraries do not have. Reasons and rules are in `docs/DESIGN-SYSTEM.md`
("Library summary").

- [x] **The gauge shows the share of the library** a view holds (a folder, a built-in view, a saved
      search, filters, a search), compact (144 pt wide, about 80 pt tall, it was about 190), with
      "492 of 3.012 images in <library>" beside it. The whole library shows no gauge.
- [x] **With a prompt is one thin bar** with its count and share, low in the summary, hidden when no
      image of the view has a prompt.
- [x] Sources and Types only with two or more rows; one type or source is a line of the details.
      "Added per month" is "Images per month". The details have the blocks' rule; no "Zero KB".
- [x] A library with no prompts or generator data: the status bar says "1.612 indexed" (prompts only
      when there are some, thumbnails only while some are missing); no "Unknown" badge on an image
      with no known source; an empty built-in view says what is missing instead of "No Matches".
- [x] Empty states: the welcome fills its column (it sat in a box of backdrop with the status bar's
      rule as a dash under the button) and its button is the accent key; "Clear All" is a key and
      is not shown when there is nothing to clear; with no library the inspector says "Nothing
      Open" and fills its card.
- [x] Tooltips that name the key: Copy Prompt (⌘C), Open (Return), the preview (Space).
- [x] `ThumbnailLoaderTests` no longer fail when macOS empties the loader's `NSCache`: they check
      what each request delivers, and what is in memory only when it is still there.
- [x] The bench sets the inspector open before the phases that depend on it (a toggle lost to a
      busy window server left folder, filter and search measured with the summary closed) and
      saves pictures of a folder, a filter and a search (`04-folder`, `04-filter`, `04-search`).

Speed. `--bench` on a generated folder of 3 012 small PNGs (60% with a Midjourney-style prompt,
`--ghost`), window 1753 x 954 visible and active on a 2x 60 Hz display, release builds; "before" is
1f9869f with only the bench change above. Main-thread CPU per phase, three runs each, alternated:

| What | Before | Charts drawn in whenever they appear | After |
|---|---|---|---|
| Folder (the gauge appears) | 131 to 148 ms | 164 to 186 ms | 144 to 194 ms |
| Back to the whole library | 168 to 176 ms | 155 to 168 ms | 124 to 151 ms |
| Filter by source on (the gauge appears) | 179 to 184 ms | 159 to 201 ms | 116 to 136 ms |
| Filter off | 123 to 140 ms | 111 to 133 ms | 118 to 180 ms |
| Search, common word / clear | 94 to 103 / 100 to 116 ms | 127 to 138 / 110 to 121 ms | 91 to 101 / 86 to 105 ms |
| Folder of 12 large images | 131 to 155 ms | 158 to 171 ms | 141 to 147 ms |

The middle column is why charts that appear after the summary has settled are drawn at rest
(`chartsDrawIn`): a gauge sweeping in on every folder, filter and search cost 15 to 45 ms each.
The "after" runs were made before the last small changes (empty states, tooltips, the details'
rule); the whole bench could not be run again with the window in front (four later runs had the
window hidden behind another app, so their numbers mean nothing and are not recorded).
To do: one full `--bench` of this change with the window visible.

`bbscopebench` (100 000 generated items; no query changed, Core is untouched): summary 41.3 ms,
with a search 66.6 ms, counts 13.8 ms, grid reload 24.4 ms (source filter 20.4 ms), month
histogram 16.8 ms first call; all budgets "ok". The gauge adds no query: it divides the summary's
total by the library's total, both already in the model.

Left for the owner (taste):

- [ ] Sources and "With a prompt" say nearly the same thing in a Midjourney library (63% twice).
      The bar could go, or become a line of the details.
- [ ] "Unknown" as a source name (a plain PNG is not unknown, it just says nothing): "No metadata"
      or "Other"?
- [ ] Built-in views that are empty for a library (Generated in a folder of photos) still show in
      the sidebar; they could be hidden, dimmed or carry counts.
- [ ] "Recently Added" goes by the image's own date, not the day it was added.
- [ ] The gauge appears and leaves with the scope, so the blocks under it move by about 110 pt.
- [ ] In the viewer the strip covers the bottom of a tall image while the mouse moves.

## Review round 3, pass 3: the flight log (Fable, 2026-12-08)

The owner asked for one graphic touch of Blazebunny, informative and not overdone, "a kind of
easter egg". It is the pilot's flight log. Design rules: `docs/DESIGN-SYSTEM.md` ("Flight log").

- [x] **The status bar says what a scan did** when it ends having read something: "3,012 images in
      1.8 s" for 8 seconds in place of "Up to date", with "new record" when it was the library's
      fastest scan. The count is what that scan read itself (`ScanProgress.metadataRead`, new;
      `metadataDone` counts everything the index holds), the time is the whole scan.
- [x] **Clicking "Up to date" (or ⌥⌘L) turns the inspector card over** to the flight log: the
      pilot's portrait, the last flight and the top speed (images a second; only scans of 200
      images or more count), then facts about the whole library read from the index when the log
      opens (first to last image, the busiest day, the biggest image, the wordiest prompt), then
      how far the grid was scrolled by hand in this session, as a length on this display (points
      times the display's own millimetres per point). Done, the same click, or selecting an image
      turns it back. It never opens by itself and has no menu item.
- [x] Laps are kept in the index's `library` table (`flight_last`, `flight_best`), so they are in
      the app's own data, never in the scanned folder, and a ghost's go away with it.
- [x] Nothing on the main thread grows with the library: the facts are four reads off the main
      thread on the list connection, each taking it on its own (a grid reload asked meanwhile waits
      for one at most); the scroll distance is one addition per scroll event, counted only between
      AppKit's live-scroll notifications (a gesture with its momentum, or the scroller), so jumps
      the app makes (back to the top, the anchor of a reflow) are not counted. A wheel that sends
      no gesture is not counted either: the distance is "at least".
- [x] The portrait is bundled by `scripts/build-app.sh` (`Resources/Pilot/PilotLog.jpg`, 95 KB,
      cropped from `Resources/Icon/AppIcon-large.png`) and decoded once, off the main thread.
- [x] Tests: `FlightLogTests` (Core: facts, laps and records, what a scan read itself),
      `FlightLogTextTests` and "Flight log in the model" (app: every line of text, the lap in the
      status bar, the log closing when an image is selected or the library goes away).
- [x] The bench ends with `flightlog.open` and `flightlog.close` (pictures `09-flightlog*`, the
      turn at four moments); its scroll phases are told as live scrolls, so the distance is counted
      while they are measured. `BB_FLIGHT_DEMO=1` adds an earlier, faster lap to the ghost's index
      so the pictures show the record's bar and the "new record" line.

Speed. `bbscopebench` (100 000 generated items): flight log facts 166 ms in all (four reads of
about 40 ms; off the main thread, only when the log is opened); every budget still "ok" (grid
reload 24.9 ms, summary 39.2 ms, counts 12.4 ms).

`--bench` on the generated folder of 3 012 PNGs (`--ghost`, release builds, two runs each,
alternated; "before" is e28faef). **The window was not visible in any of these runs** (launched
from a shell that is not in front, macOS did not let the app come forward), so the stall counts
mean nothing and only the main thread's CPU time is given, as a check that nothing got heavier:

| Phase | Before | After |
|---|---|---|
| scroll.slow | 611 / 684 ms | 629 / 693 ms |
| scroll.fast | 882 / 1001 ms | 980 / 1013 ms |
| scroll.back | 739 / 742 ms | 739 / 748 ms |
| scroll.small.back | 704 / 739 ms | 682 / 712 ms |
| flightlog.open (the turn, the log, the facts arriving) | | 124 / 125 ms |
| flightlog.close | | 138 / 207 ms |

To do: one `--bench` with the window visible and in front, before and after (scroll and the two
flight log phases).

Left for the owner (taste):

- [ ] The name and the words: "Flight log", "Flights", "Cargo", "Wordiest", the pilot's lines.
- [ ] No menu item on purpose. If it should be easier to find: one line in the Library menu.
- [ ] The record is images a second over the whole scan, so a library on a slow disk has a slow
      record; it is per library, never compared between libraries.
- [ ] Rows that could jump to their image (the biggest image, the wordiest prompt) do not yet.

## The pilot in the bunny field (2026-12-09)

The first-scan field's kawaii bunnies (12 x 12) became the pilot of the icon, in the dark-faced
pixel style the owner chose (`docs/design/bunny-sprites/2026-12-08/`, `b-pixel24-dark`). Codex's sheet
is far finer than the field (about 45 art pixels per pose), and a mechanical reduction kept the
silhouettes but lost the faces, so the six poses were drawn again by hand on 20 x 20 dots: ivory
outline and features, graphite body (`DS.Palette.dotBody`), Ember flames and lenses, smoke over the
sleeping one (`DS.Palette.dotSmoke`); the picture and the carrot were redrawn at the same size.

- Dots: 3.5 pt on a 5 pt pitch (was 5 on 8), so a bunny is still about 100 pt; the field keeps its
  height (42 rows, two rows of slots) and width (seven slots). Dots a frame: 6,384, was about 2,500.
- Drawing: the unlit dots are one path drawn once in a still layer; each frame fills one path per ink
  for the lit dots only, instead of one fill per dot.
- Motion: the flames flicker between the two Embers in 0.12 s steps; a bunny that sits or is ready to
  race leaps (drawn in the hop pose for 0.22 s) after the pass. Still with Reduce Motion.
- Measured (release, off screen): one frame of the field as a picture 2.75 ms before, 2.79 ms after;
  the work of the worst frame (every slot revealed, 2,661 lit dots) 0.21 ms on the main thread.
- Tests: `BunnyFieldTests` (every sprite 20 x 20 in the legend's inks, every pose of the pool drawn,
  a still field does not move).

## Review round 4: M7, M9 and the bug pass (Fable, 2026-12-10)

Fixed:
- [x] XMP lists of structures (`xmpMM:History`) gave every element the same key, so rows shared ids:
      elements are numbered now.
- [x] An XMP value was dropped when any group had the same value (a rating of 3 under the EXIF file
      source 3): only values the echoed groups (EXIF, TIFF, Location, IPTC) show, and only values that
      say something on their own, are dropped.
- [x] Tool names were searched in the whole XMP packet, so a prompt naming "Gemini" made an image Google
      AI: only the credit fields (`photoshop:Credit`, `xmp:CreatorTool`, the digital source type) and
      the C2PA store are searched.
- [x] Rows queued by the detection update showed "reading" until read again, and a failed re-read
      erased their source: they get their own state (3, "due a new read") that keeps showing what was
      stored, and a failed re-read keeps it. The update runs only when the folder is reachable.
- [x] A ComfyUI workflow of hundreds of KB was set whole in a `Text`: values over 2,000 characters
      show their start and size; copying gives the whole value.
- [x] A 0/0 rational (NaN) would trap: guarded.
- [x] An AI edit of a photo (Magic Editor, Generative Fill) became Google AI or Firefly and left Photos:
      a photo with a camera stays a photo unless its credentials say it was generated whole, and its
      caption is never a prompt. The composite type is told apart from "generated".
- [x] Nits: a name split across two JPEG APP11 segments is found (the repeated JUMBF header goes); the
      byte window grows by 1 MB at most; the section reads again when the file's date changes and
      long groups start short for each image; "Show all" is grey (one accent at a time); the summary
      lists every source; "Other AI" reads "Looks AI-made".

Left as they are: compressed PNG text over 8 MB does not inflate (64 MB output cap; such files have
not been seen); `dropVanishedSelection` is O(selection) per full reload (a few ms at 100k selected).

## Themes (owner, 2026-11-17)

- [ ] Preferences > Appearance: **Accent theme** with System (default), Neon (Griddo's lime and magenta),
      Graphite (monochrome), Violet, Rose, and a **Colored icons** switch. Spec in `docs/DESIGN-SYSTEM.md`
      ("Themes (accent)"). Small work, after the speed pass: one theme value read in one place
      (replaces `Color.accentColor` and `NSColor.controlAccentColor` in about a dozen spots), the grid's
      AppKit selection ring wired separately, fills use a per-theme `onAccent` (a bright accent needs dark
      text). No full theming (no light/dark or font per theme). More themes later, one row each.
