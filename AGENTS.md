# AGENTS.md — Blazebunny

Guidance for coding agents (and humans) working in this repository.

## What this is

A native macOS image-archive browser. Design: `docs/superpowers/specs/2026-11-16-blazebunny-design.md`.
Current plan: `docs/superpowers/plans/2026-11-16-blazebunny-m1.md`.

## Layout

- `Sources/BlazebunnyCore` — everything that is not UI: PNG text reader,
  Midjourney prompt parser, metadata reader, SQLite index, scanner, thumbnail
  packs. Must stay fully unit-tested.
- `Sources/Blazebunny` — SwiftUI app with an AppKit `NSCollectionView` grid.
- `Sources/bbbench` — CLI that runs the scanner on a folder and prints timings.
- `Sources/bbscopebench` — CLI that builds a generated 100k index (rows shaped like a real library's)
  and times every query the app makes against the speed budgets; `--extra` adds what the UI feels
  while a scan writes, `--placeholders` what the thumbnail colours cost.
- `Tests/BlazebunnyCoreTests` — Swift Testing; fixtures are generated in code.
- `Tests/BlazebunnyTests` — the app's own logic that is not UI (grid snapshots, thumbnail loader,
  the model's ghost lifecycle).
- `scripts/build-app.sh` — assembles and ad-hoc signs `build/Blazebunny.app`.
- `Resources/Pilot/PilotLog.jpg` — the pilot's portrait for the flight log (the back of the
  inspector card, opened from the status bar's "Up to date"; `docs/DESIGN-SYSTEM.md`, "Flight log").
  Our own art, cropped from the icon's master; keep it small.
- `scripts/make-icon.swift` — builds `Resources/AppIcon.icns` from the two masters in `Resources/Icon/`
  (large from 128 pt up, small for 16 and 32 pt). The masters were generated with Codex; the proposals
  and the reasons for the choice are in `docs/design/icon-proposals/2026-12-08/README.md`.

## Rules

- **Never write inside a scanned folder.** Open source files read-only; never
  rename, touch dates, or create files next to them. A test guards this.
- **No third-party dependencies.** Apple frameworks and the system SQLite only.
  This is about code. **Free, openly licensed resources may be bundled** (fonts under
  the SIL OFL, line icons under ISC/MIT): unmodified, with the licence text kept in
  `Resources/` and each one listed in `NOTICE` before it is committed. Currently:
  Space Grotesk (text) and Space Mono (numbers and data), switchable off in Preferences;
  eleven Lucide line icons (`Resources/Icons`, drawn by `LineIcon`) for the groups of the
  inspector's All metadata section. Elsewhere icons are SF Symbols.
- **No real user data in the repo.** Never commit real images, prompts, author
  names or file names from anyone's archive. Tests build their own PNGs.
- **No network access** in the app.
- Code, comments, docs and commit messages in English.
- Run `swift test` before committing; run `gitleaks dir .` before the first
  commit and `gitleaks git .` before pushing.
- **Speed is a feature** (the budgets are in
  `docs/superpowers/specs/2026-11-17-libraries-and-folders-design.md`). Nothing that grows with the
  library runs on the main thread: the grid's data is a `GridSnapshot` made off the main thread, views
  read the index through its read-only connections, thumbnails are read with `pread` from the location
  each `BrowseItem` carries and decoded with `ThumbnailDecoder.decodeForLayer` (an image in any other
  layout or colour space is drawn again by Core Animation on the main thread). A SwiftUI view reads only what it shows (a new piece of state that changes
  often gets its own small view). Measure before and after with the commands below and record the
  numbers in `docs/MILESTONES.md`; an optimisation that does not show in them is reverted.
- Swift 6 language mode; macOS 15 minimum.
- **UI goes through the design system** in `Sources/Blazebunny/DesignSystem.swift`:
  spacing from `DS.Space`, sizes from `DS.Size`, radii from `DS.Radius`, tints
  from `DS.Tint`. Toolbar: system controls only (view-level actions such as
  Save Search live there). Filter row: `PillStyle` only, 28 pt. Buttons elsewhere: `KeyStyle`
  (`.primaryKey`: the one accent key of a view, such as Copy Prompt; `.key`: a raised graphite
  key). No one-off sizes or colours in views.
- **Visual language: Tactile** (`docs/design/mockup-v3-tactile.html`, approved 2026-11-25).
  Graphite surfaces that feel raised or sunk instead of glowing: the window is a shell, the header,
  filters and grid sit in one sunk well, the inspector is a raised card, controls are raised keys.
  The **ivory key** marks what is selected (sidebar row, active filter); the **accent** (Ember) marks
  the one primary action, the selection ring and the tip of a chart. Radii on the shadcn scale:
  8 for controls and cells, 12 for cards and wells, 14 the window, discs only for dots and avatars;
  no capsules. **No glass, no blur, no glow.** Build every surface from the shared modifiers in
  `DesignSystem.swift` (`raised`, `raisedKey`, `sunk`, `ivoryKey`), never ad hoc in a view.
  **Nothing over the image grid**: thumbnails stay sharp, unfiltered and uncovered. Clear
  medium-weight titles, quiet grey secondary text, one accent at a time; colour on ivory turns ink
  (or a dark variant, like `Tint.ghostInk`) so contrast holds.
- **Dots are only for activity** (`DotActivity.swift`): the status bar's working / scanning / done
  panel and the first scan of a library (the bunny field). Never for names or numbers. Each
  animation tells, simplified, what is happening, and it is paused when nothing happens.
- **Charts** (`Charts.swift`) are refined graphics: thin strokes, a soft area, dashed guides; a
  gradient only on a gauge's bar or under a line.
- **Typeface and type scale:** words are Space Grotesk (sans), numbers and data are Space
  Mono. Set text only with `.dsText(.role, .text / .number)` (roles in `DS.TextStyle`:
  display, title, headline, reading, body, label, meta, caption); never `.font(...)`, a
  literal size, or `.monospacedDigit()`. It falls back to the system font when the
  Preferences switch is off. Before adding or changing a size, read
  `docs/DESIGN-SYSTEM.md` (the scale, why, and where to look) and update it with the reason.
  The summary's total rolls its digits when it changes (`RollingNumber`). Never
  `contentTransition(.numericText)` on text that changes with every filter: it blurs each glyph
  on the main thread for every frame (about 120 ms per change for the display total, measured).
- **Motion** is short and purposeful: micro-motion under 0.5 s (keys sink when pressed, the ivory
  key springs in, copy confirms in place, charts draw themselves once). Respect Reduce Motion.
  Never animate during fast scroll.
- Design references: `docs/design/mockup-v3-tactile.html` (approved look and components) and
  `docs/design/mockup-v2.html` (layout). Third-party concepts that inspired them are mood
  references only: we do not copy their product, layout or assets, and their files stay out of
  the repo.

## Commands

```bash
swift build
swift test
swift run -c release bbbench <folder> [--io N] [--no-thumbs] [--limit N]
swift run -c release bbscopebench [--count N] [--extra] [--placeholders] [--reuse <dir>]
scripts/build-app.sh && open build/Blazebunny.app
swift scripts/make-icon.swift Resources/Icon/AppIcon-large.png Resources/Icon/AppIcon-small.png
# Timings of the running app (generated demo folders only, never a real library):
BB_PERF_LOG=/tmp/bb.log build/Blazebunny.app/Contents/MacOS/Blazebunny --open <folder> --ghost [--bench]
```

`BB_PERF_LOG` writes launch and reload timings; `--bench` then drives the app through the side
panels, the size slider, folder, filter, search, scrolling and arrowing, logs the main thread's CPU
time and stalls for each, and quits. `BB_SNAPSHOT_DIR=<dir>` saves pictures of the window at the key
moments (`Perf.swift`, `PerfBench.swift`). Signpost intervals (`grid.apply`, `grid.reflow`) show in
Instruments under Points of Interest. `BB_THUMB_DELAY_MS=<n>` makes every thumbnail arrive late (to see the
placeholder colours and the fade in the pictures); `BB_WHOLE_THUMBNAILS=1` turns the half-size decode off.
`BB_FLIGHT_DEMO=1` (with `--bench`) gives the ghost an earlier, faster scan, so the flight log's pictures show a record.

A bench run must never touch the real app's settings or libraries: use `--ghost`, or run a copy of the
app with another bundle identifier and `CFFIXED_USER_HOME=<a temp folder>` (without `--ghost`, `--open`
adds the folder to the saved libraries of whatever preferences domain the app has).
