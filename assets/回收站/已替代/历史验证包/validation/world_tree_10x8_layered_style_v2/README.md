# World Tree 10x8 Layered Style Validation V2

Status: active art-direction validation package. Not final art.

This package tests whether the approved World Tree concept-art quality can be rebuilt through production layers instead of forcing a single `32x32` grass tile to carry the whole image.

## Non-Negotiable Rules

- Canvas remains `320x256 px`.
- Layout remains `10x8` square cells.
- Base logic tile remains `32x32 px`.
- View remains orthographic top-down RPG, not isometric.
- No final production asset may come from shrinking a larger painting.
- Previews in this folder are structure, footprint, and layer-responsibility maps unless explicitly marked as final art.
- The quality target remains the approved World Tree concept language: ancient roots, wet moss, warm lanterns, cyan life glow, localized corruption, and dense hand-painted pixel clusters.

## Why V2 Exists

The previous native `32x32` moss candidate proved a useful point: one small ground tile cannot carry the same visual richness as the concept art by itself.

V2 keeps the `32px` grid for gameplay and Godot TileMap logic, but moves visual richness into a layered stack.

## Layer Stack

| Layer | Native size | Purpose |
| --- | --- | --- |
| Base terrain | `32x32` | Quiet moss, mud, stone, shallow water base. Low noise, not final richness by itself. |
| Dual-grid edges | `32x32` per cell | Moss teeth, wet edges, path borders, mud transitions, under-shadows. |
| Tall modules | `32x64`, `32x96`, `64x96`, `96x128` | Roots, cliff faces, wood banks, treehouse supports, raised terrain. |
| Decals | `16x16`, `32x32`, freeform | Leaf clusters, roots, pebbles, cyan motes, corruption sparks. |
| Light/shadow | freeform overlays | Cyan life pools, amber lamps, contact shadows, local occlusion. |

## Current Files

| File | Role |
| --- | --- |
| `layer_responsibility_map_320x256.png` | Native map showing which layer carries visual responsibility. |
| `layer_responsibility_map_grid_4x.png` | Nearest-neighbor review preview. |
| `style_density_budget_320x256.png` | Where detail should be quiet, medium, or high. |
| `style_density_budget_grid_4x.png` | Density preview with grid. |
| `scale_capacity_comparison.png` | 32px / 48px / 64px route comparison. |
| `masks/` | Exact native masks for layers. |
| `modules/` | Native-size blank module templates with footprint/pivot markings. |
| `manifest.json` | Machine-readable package summary. |
| `root_wall_combo_v1/` | First focused combo workbench for root wall, moss edge, cyan glow, and decals. |

## Acceptance Gate

The next real art pass should be rejected if:

- it still depends on base grass noise for richness
- it cannot be separated into terrain, edge, module, decal, and lighting layers
- tall elements are squeezed into `32x32`
- the result loses the approved concept mood
- the result looks like generic RPG grass/stone instead of World Tree material

## Decision Point

If V2 cannot visually approach the concept-art target after one controlled layered pass, switch the project to a larger visual unit test:

- `48px` cells with about `21x12` visible tiles at `1008x576`
- or `64px` cells with about `16x9` visible tiles at `1024x576`

That decision should be based on art quality, readability, and production cost, not on habit.
