# App icon proposals — 2026-12-08

Ten directions for the Blazebunny app icon, from the most essential (dot matrix, pixel) to the most
graphic (3D character, vinyl toy). Generated with Codex CLI (`image_gen`), one fresh session per
proposal, prompts in `prompts/` and the exact text sent next to each image (`*.prompt.md`).

Open `index.html` through a local server (`.claude/launch.json`, "design-pages") to compare them
masked as macOS icons, at 64/32/16 px and in a Dock, and to vote and comment.

Brief shared by all: Tactile palette (graphite, ivory, ink, one Ember accent), full-bleed square
artwork (the squircle mask is applied later), one original bunny character, cute but tough, with a
nick in one ear. No text, no existing mascots.

Discarded: `01-dotmatrix` (the dots drew a bottle, not a bunny, and no face). Relaunched as
`01b-dotmatrix` with an exact 16 × 16 dot map; if this direction wins, the real icon is drawn in code.

Round 1 votes: `choices-round1.txt` (favourite: 07-goggles, with a flat one).

Round 2 (`r2-*`): the goggles pilot as the one character, with 07-goggles.png as character reference.
Three 3D (more badass, icon head, dash) and three flat (black flame ears, flat pilot, ivory key with
the pilot). Discarded: `r2-d-flat-emberears` (black ears vanished on graphite, notch unreadable),
relaunched as `r2-d2-flat-emberears` on a lighter graphite with an ivory inner stripe.

Owner's votes on round 2: favourite `r2-a-pilot3d-blaze`, also liked `r2-b-pilot3d-iconic`; the owner
left the final call to the designer.

Choice (2026-12-08): `r2-a-pilot3d-blaze` from 128 pt up (App Store, Dock, large Finder views) and
`r2-b-pilot3d-iconic`, the simpler drawing of the same character, for 16 and 32 pt, where the fur and
the realistic flames of the first turn to noise. Masters in `Resources/Icon/`, built into
`Resources/AppIcon.icns` by `scripts/make-icon.swift`, which adds the macOS grid, the shadow and a
Tactile hairline of light along the tile's top edge. Checked as macOS 27 draws it (NSWorkspace icon):
no grey legacy container.

Later, for in-app graphics: the owner liked the idea of `10-stackpeek` (the bunny inside what the
app shows, maybe animated), with this character instead.
