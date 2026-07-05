# World Tree Tile And Camera Scale Spec

Status: locked `32px` baseline after the 2026-06-08 scale reset.

This file prevents art, camera, collision, and TileMap work from drifting into incompatible scales.

## Current Decision

The `96x96 px` base-cell route is no longer the production baseline.

Current baseline:

```text
32px logical grid + native-size multi-cell visual modules + nearest/integer rendering
```

The previous `96px` dual-grid terrain attempts are archived under `assets/回收站/已替代/`.

## Hard Baseline

| Item | Value |
| --- | --- |
| Base cell size | `32x32 px` |
| Terrain TileMap cell | `32x32 px` |
| Current viewport target | `2048x1024 px`, pending camera/framing revalidation under the 32px grid |
| Visible cell count at 2048x1024 | `64x32 cells` before camera zoom/crop decisions |
| Runtime scaling | integer scale only, nearest filtering |
| Player standing sprite target | `32x64 px`; one cell wide, two cells tall; old `64x96` and `96x160` files are historical references |
| Tall modules and props | may exceed one cell, but footprint, pivot, collision, and y-sort origin must align to the 32px world grid |

`32x32 px` is the logic cell, not the full visual-quality budget. The approved concept-art look must come from layered assets: base terrain, transition edges, tall modules, decals, props, lighting, and large set pieces.

## Asset Classes

| Class | Typical size | Rule |
| --- | --- | --- |
| Ground terrain | `32x32 px` | Moss, dirt, floor, shallow water, and simple walkable ground use one 32px cell. |
| Terrain transitions | `32x32 px` per cell | Dual-grid edges, moss-to-dirt, moss-to-water, and path transitions use 32px cells. |
| Shader fill materials | usually `256x256` or `512x512` | Fill textures are sampled in world space and may be larger than one cell. Current 32px moss validation uses `512x512`. |
| Player character | `32x64 px` | Native standing frame target. Visual height is two cells; logical movement footprint starts from one `32x32` cell at the feet. |
| Vertical terrain modules | `32x64`, `32x96`, `32x128`, or taller | Cliff fronts, raised banks, stair fronts, and root walls stack in 32px grid increments. |
| Small object props | smaller than the `32x64` player | Bottles, seeds, fruit, flowers, small tools, resource drops, and single small interactables should be generated on large clean canvases with generous empty margins before trimming. |
| Tall props | multi-cell visual bounds with declared footprint | Lamps, signposts, purifier posts, and ritual devices may be taller than their footprint. |
| Trees and large props | freeform multi-cell props | Broad canopies, giant roots, buildings, and set pieces must not be compressed into a single 32px cell. |
| Decals | `16x16`, `32x32`, or freeform trimmed sprites | Flowers, leaf clusters, glows, small roots, cracks, footprints, and corruption flecks sit above terrain and do not define collision. |

For every tall or broad asset, declare:

- **visual bounds**: how large the sprite is
- **footprint**: the tile area it logically occupies
- **pivot**: usually bottom-center or bottom-middle of the footprint
- **collision**: usually smaller than the visible art
- **y-sort origin**: should align with the footprint/pivot, not the top of the sprite

Player-specific baseline:

- **frame canvas**: `32x64 px`
- **visual footprint**: one `32px` cell wide, two cells tall
- **pivot / y-sort origin**: bottom-center, around `(16, 64)` in frame space
- **movement collision**: start with a small foot-area shape inside the bottom `32x32` cell, then tune in Godot
- **current old files**: use `64x96` and `96x160` only for identity/style comparison, not as production target sizes

## Production Rules

1. Do not make a large painting and shrink it into final `32px` terrain tiles.
2. Large concept art is allowed only as style, composition, color, and worldbuilding reference.
3. Final terrain tiles must be authored, redrawn, or generated for the target size from the start.
4. Shader fill materials may be larger than one cell because they are continuous world-space materials rather than per-cell detail.
5. Tall modules must be authored at native pixel size and aligned to the 32px grid through footprint/pivot metadata.
6. Stones, roots, cyan glow, corruption crystals, flowers, debris, and footprints belong in decals, props, or transition assets unless intentionally part of a specific terrain type.
7. Every production asset folder must state tile size, intended viewport/camera assumptions, and whether each file is final art, source art, test material, template, preview, rejected, or superseded.
8. Do not judge the project's visual quality from a single `32x32` ground tile. Judge it from a layered playable composition.
9. Do not author gameplay art at a larger size and downscale it as the main production route.
10. Whole-map overview scenes must use a dedicated simplified overview/LOD representation rather than shrinking gameplay art.
11. Every non-final deliverable asset saved into the project must start with `preview_`.
12. Non-final or rejected assets should live under `assets/回收站/` with Chinese category folders.

## Current Terrain Route

Current active terrain technical route:

`assets/tiles/world_tree_moss_32/`

This route already contains:

- `32x32` dual-grid mask template
- `128x128` 4x4 atlas target
- `512x512` moss fill validation material
- `world_tree_texture_overlay.gdshader`
- validation notes for world-space fill plus 32px masks

The next dirt and moss attempts should be rebuilt against this 32px route, not the archived 96px route.

## Camera Policy

The MVP target is still a moving camera like `Stardew Valley` or `Graveyard Keeper`, not a full-map static view.

The `2048x1024` viewport target is retained as the current display/logical target until programming and art revalidate camera framing. With a `32px` cell, it exposes `64x32` cells before zoom/crop decisions, so camera scale must be tested in-engine before locking final gameplay framing.

Do not solve camera framing by returning to `96px` terrain cells.

## Asset Review Gate

Before creating or accepting any new art asset, check:

- Does it declare the target pixel size before generation or editing?
- Will it be used at native pixel scale in Godot?
- Is any downscale being used as the main production method?
- Does it match the World Tree art direction rather than generic fantasy grass/stone?
- Does it belong in base terrain, edge transition, prop, decal, concept, preview, or recycle bin?

If any answer is unclear, stop and resolve the scale/category first.
