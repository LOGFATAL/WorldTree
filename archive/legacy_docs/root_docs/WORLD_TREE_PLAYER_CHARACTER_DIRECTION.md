# World Tree Player Character Direction v0.1

## Current Playable Sprite

Godot scene currently uses this legacy placeholder:

`assets/characters/player_sapling_v2_map_readable/preview_player_sapling_v2_96x160_temp_nearest.png`

Scale reset and player-size lock, 2026-06-08:

The `96x160 px` target is no longer locked because the project returned to a `32x32 px` base grid.

The production standing sprite target is now `32x64 px`: one `32px` cell wide and two `32px` cells tall. The `64x96` sprite remains an identity/style reference only. The temporary `96x160` file remains a nearest-resampled prototype placeholder, not final character art.

Current v2 files:

| File | Use |
| --- | --- |
| `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_white_source.png` | original generated source on white background |
| `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_transparent_source.png` | cleaned transparent source |
| `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_64x96.png` | legacy identity/style reference; not the production size |
| `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_64x96_in_map_preview.png` | legacy map scale check |
| `assets/characters/player_sapling_v2_map_readable/preview_player_sapling_v2_96x160_temp_nearest.png` | temporary native-size prototype placeholder, not final art |
| `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_resample_comparison.png` | scaling method comparison |

Previous v1 files:

| File | Use |
| --- | --- |
| `assets/characters/player_sapling_v1/player_sapling_v1_chromakey.png` | original generated source on magenta key |
| `assets/characters/player_sapling_v1/player_sapling_v1_transparent_source.png` | cleaned transparent source |
| `assets/characters/player_sapling_v1/player_sapling_v1_80x128.png` | larger review/reference sprite |
| `assets/characters/player_sapling_v1/player_sapling_v1_64x96.png` | previous in-map playable sprite |
| `assets/characters/player_sapling_v1/player_sapling_v1_64x96_in_map_preview.png` | scale check on MVP map |

## Character Identity

The player is the last living branch of the World Tree, shaped into a small sapling spirit.

Must keep:

- Large wooden mask-like head.
- Cyan glowing eyes.
- Cyan life crystal in forehead and chest.
- Branch crown with small fresh leaves.
- Warm bark body with moss collar.
- Small water flask or lantern tied to the water-purification loop.
- A restrained hint of purple corruption as burden/status, not a permanent huge wing.

Avoid:

- Large staff in the default walk sprite.
- Excessive bark micro-lines that blur at map scale.
- Too many leaves on small animation frames.
- Huge purple corruption silhouette in the idle/default state.
- Proportions that make the player larger than key map props.

## Current Scale Decision

The base cell is now `32x32 px`.

The production player standing frame is locked to `32x64 px`.

Baseline integration:

- frame canvas: `32x64 px`
- visual footprint: `1x2` cells
- pivot / y-sort origin: bottom-center, around `(16,64)` in frame space
- logical movement footprint: start from one `32x32` cell at the feet
- `64x96` and `96x160` are historical comparison files, not production target sizes

Before locking the character:

- author or clean a true `32x64` standing sprite instead of downscaling the old candidate as final art
- compare `32x64` against the 32px TileMap route
- verify face, eyes, and chest crystal readability
- verify collision footprint and door relationship
- verify the `2048x1024` camera framing

Doors and buildings may cover multiple `32px` logical cells. Do not derive their final pixel sizes from the archived 96px terrain route.

## v2 Integration Notes

The v1 sprite had a good identity but clashed with the map because it kept too much portrait-level detail after resizing. v2 is the current map-readable direction:

- Fewer branches and leaves.
- Larger head/eye/chest reads.
- Stronger outer contour.
- Less bark micro-detail.
- More compact silhouette.
- White-background source instead of magenta key.

For cleanup, use border-based near-white removal rather than global white replacement. This keeps cyan crystals and warm highlights intact while avoiding magenta fringe.

## Next Character Art Step

After the new static player size is approved in-game, create a first animation sheet:

- Canvas per frame: `32x64 px`
- Directions: down, side, up
- Frames per direction: 4
- Total first sheet: `4 columns x 3 rows`

For the first animation pass, keep motion simple:

- Slight head bob.
- Root feet alternating.
- Lantern/flask small sway.
- Cyan chest glow stable.
- Purple corruption mostly static.

