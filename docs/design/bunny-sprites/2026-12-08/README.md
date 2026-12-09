# Scan-field bunny proposals — 2026-12-08

The first scan of a library shows a field of 12 x 12 dot bunnies in six poses (`BunnyField` in
`Sources/Blazebunny/DotActivity.swift`). The owner found them crude and asked for the new
Blazebunny character (the goggles pilot of the app icon) in several styles.

Five sprite sheets by Codex CLI (`image_gen`), one fresh session each, the same six poses in each:
sitting, hop with a flame trail, front, ready to race (goggles down), arms crossed with one ear
flopped, asleep with smoke instead of fire. No wink (the owner dislikes it). References:
`ref-pilot.png` (the icon's small master) and `ref-flat.png` (the flat pilot proposal).

- `b-pixel24` pixel art on 24 x 24: each pixel can become a dot, so it keeps the "dots only for
  activity" rule; needs a hand transcription to a 24 x 24 grid.
- `c-flatsticker` flat stickers, closest to the flat icon character.
- `e-clay3d` tiny clay figures, the icon's own rendering.
- `a-dots16` dense LED dots (Codex ignored the 16 x 16 grid: about 40 x 40).
- `d-monoline` ivory outlines on black bodies, flames and lenses in Ember.

Open `index.html` through the local server (`.claude/launch.json`, "design-pages") to see each
sheet, the poses at 24/32/48 px and a moving field, and to vote.

Choice: pending (owner).

## Round 2: dark faces (2026-12-08)

The owner liked all five styles but not the light ivory face of the first three (dots, pixel, flat sticker):
with an outline, a dark face reads better (as in `d-monoline`). The three were drawn again from the same
pilot reference, with the body and face in graphite `#2A2B30` and only the outline and features in ivory:
`a-dots16-dark`, `b-pixel24-dark`, `c-flatsticker-dark` (prompts in `prompts/`). All three kept the brief;
in `c-flatsticker-dark` pose 3 is the head only.

**Chosen (owner, 2026-12-09): `b-pixel24-dark`.** In the app the poses are drawn again by hand on 20 x 20
dots (`BunnyField.sprite` in `Sources/Blazebunny/DotActivity.swift`): Codex's sheet has about 45 art
pixels per pose and a mechanical reduction kept the silhouettes but lost the faces.
