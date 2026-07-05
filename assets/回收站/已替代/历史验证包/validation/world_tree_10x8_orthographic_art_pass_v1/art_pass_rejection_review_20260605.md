# Art Pass Rejection Review - 2026-06-05

Verdict: rejected.

The first `art_pass_target_*` files were moved to:

`assets/_asset_trash/rejected_art_pass_20260605/soft_painted_art_pass_target_v1/`

## Why It Was Rejected

- The canvas size was correct at `320x256 px`, but the image did not read as controlled native pixel art.
- `art_pass_target_320x256.png` contained `35145` unique RGBA colors.
- `art_pass_target_with_player_320x256.png` contained `36062` unique RGBA colors.
- The preview looked softened and paint-sampled instead of built from deliberate pixel clusters.
- Material detail was too blended to become a reliable basis for Godot tiles, props, or decals.

## What Still Passed

- Canvas size: `320x256`.
- Layout direction: orthographic square-grid, not isometric.
- General mood direction: closer to the World Tree concept mood than the flat blockout.

## Production Decision

Do not continue from this image.

The next accepted pass must be painted or generated at native pixel size with controlled palette, hard cluster edges, declared tile footprints, and no hidden high-resolution downscale step.

## Next Target

Create a new native `320x256` art pass only after the following are true:

- The source process is explicitly native-size from the start.
- Pixel clusters remain crisp at 1x.
- The material language can be separated later into terrain, dual-grid edges, props, decals, and tall modules.
- The pass resembles the approved World Tree concept art language, not generic grass/stone pixel art.
