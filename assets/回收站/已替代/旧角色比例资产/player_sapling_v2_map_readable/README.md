# Player Sapling v2 Map-Readable Assets

Status: source and historical review folder.

## Current Production Target

The player standing sprite target is locked to `32x64 px`.

- Base grid: `32x32 px`
- Visual size: `1x2` cells
- Frame canvas: `32x64 px`
- Pivot / y-sort origin: bottom-center, around `(16,64)`
- Movement collision: start with a small foot-area shape inside the bottom `32x32` cell, then tune in Godot

## Existing Files

| File group | Status |
| --- | --- |
| `player_sapling_v2_white_source.png` | Original generated source on white background. |
| `player_sapling_v2_transparent_source.png` | Cleaned transparent source for identity/style extraction. |
| `player_sapling_v2_64x96*` | Historical map-readable scale candidates; use only for identity, silhouette, palette, and readability reference. |
| `player_sapling_v2_80x128*` | Historical larger review candidates. |
| `preview_player_sapling_v2_96x160_temp_nearest.png` | Temporary historical prototype placeholder, not production art. |
| `player_sapling_v2_resample_comparison.png` | Historical scaling comparison. |

Do not promote a downscaled `64x96`, `80x128`, or `96x160` file as final `32x64` art. The final player sprite should be authored, cleaned, or generated directly for the `32x64` frame.
