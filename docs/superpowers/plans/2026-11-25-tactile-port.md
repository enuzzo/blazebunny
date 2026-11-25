# Tactile port — plan

Bring the approved v3 visual language (`docs/design/mockup-v3-tactile.html`) into the app.
Owner approved the mockup on 2026-11-25. Rules that came out of the review:
medium radii (shadcn md = 8 for controls, 12 for cards), no glow, no glass, ivory key = selected,
accent = the one primary action, numbers in Space Mono that roll when they change, dots only for
activity and the first scan (never names or numbers), charts as refined graphics.

## Scope (this pass)

1. **Tokens** (`DesignSystem.swift`): shell, well, card and ivory surfaces; ink colours; dot colours;
   radii 6 / 8 / 12 / 14; Ember accent (`accent`, `accentHi`, `onAccent`) applied with `.tint`;
   shared depth modifiers `raised()`, `sunk()`, `ivoryKey()`; a spring for selection.
2. **Surfaces**: window backdrop = graphite shell, no glow; sidebar on the shell (no material, no glow);
   the header, filters and grid sit in one sunk well; the inspector is a raised card. Status bar on the shell.
3. **Controls**: `PillChrome` becomes an 8 pt raised key, active = ivory with ink text. New `KeyStyle`
   (`.primary` accent, `.plain` dark) replaces `.borderedProminent` / `.bordered` in the inspector and
   filter row. Copy confirms in place (label swap, check).
4. **Sidebar**: selected row = ivory key with ink text and icon; icons neutral (colour only as dots).
5. **Grid**: selection ring in the accent, radius 8; the grid stays uncovered.
6. **Numbers**: `contentTransition(.numericText())` on the header count, status counts and the summary.
7. **Summary** (inspector, nothing selected): display total, semicircle gauge (with a prompt), line
   chart of images per month with a soft area (new `summaryMonths`, read with the summary), thin bars
   for sources and types.
8. **Status bar**: activity dots (14 x 6 `Canvas`): scanning while listing/reading, working while
   making thumbnails, done (green check, then hides), waiting when offline. Replaces the spinner.
9. **First scan** (`contentState == .looking`): the bunny field — file slots revealed by a beam,
   12 x 12 kawaii sprites, found count in Space Mono updated at most once a second.
10. **Inspector preview**: a sunk bezel around the image.
11. **Docs**: `docs/DESIGN-SYSTEM.md` and the visual-language rules in `AGENTS.md`.

Not in this pass: the mockup's custom top bar (the toolbar stays system controls, as AGENTS.md
requires), the travelling selection key across `List` rows (rows are separate hosting views; the
ivory fades in place instead), accent themes in Preferences.

## Performance guardrails

Every animation is a `TimelineView` that pauses when idle (the activity dots stop on done/idle;
the bunny field only runs while `.looking` is on screen). Nothing new runs on the main thread that
grows with the library. Reduce Motion: static frames. Check with `bbscopebench` and the `--bench`
run before and after; record numbers in `docs/MILESTONES.md`.

## Verify

`swift build`, `swift test`, `scripts/build-app.sh`, then run the app on a generated demo folder
with `--ghost` and `BB_SNAPSHOT_DIR` to look at the window; first scan seen on a fresh ghost folder.
