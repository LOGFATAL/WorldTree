# World Tree 10x8 Block v1

Status: correct production-path validation package. This replaces the rejected single-image art pass and source-crop collage experiments.

## Goal

Create one `10x8` tile validation block that proves the World Tree art direction can be rebuilt from native asset masters while preserving the refined mood of the approved concept art.

This is not a full map and not a full TileSet. It is a small production-quality test scene assembled from the minimum assets needed for this block.

## Scale

| Item | Value |
| --- | --- |
| Base tile | `32x32 px` |
| Block size | `10x8 tiles` |
| Native preview | `320x256 px` |
| Human review preview | `1280x1024 px`, nearest-neighbor only |
| Camera target context | Must still feel suitable inside a `32x18` tile, `1024x576 px` logical viewport |

`32x32` is the logic and ground grid. Taller art can exceed one tile, but its footprint must stay aligned to the 32px grid.

## Art Direction

Reference the existing approved World Tree concepts:

- `ig_0258b17c56fee09e016a180fca3f8881919383299f786eb92b.png`
- `assets/concepts/world_tree_mvp_opening_area_v2.png`
- `assets/vertical_slice/treehouse_slice_v2_art/treehouse_vertical_slice_art_target_v2.png`
- `assets/vertical_slice/treehouse_slice_v2_art/treehouse_modular_asset_sheet_source_v2.png`

These images are art targets, not production atlases to cut apart.

The block must feel like a small part of the World Tree recovery story:

- a safe mossy route near the World Tree roots
- old warm stone emerging through living moss
- polluted or life-water at the lower-left edge
- corruption pressing in from the lower-right
- amber lamp warmth as human/settlement memory
- cyan life glow as World Tree recovery energy
- one vertical root/cliff edge proving height and footprint handling

## Highest-Priority Quality Rule

All formal deliverable assets must be high-quality, refined, hand-painted pixel art.

If a generated asset is only technically correct but lacks refined hand-painted pixel quality, reject it immediately and do not advance the task from it.

## Production Rules

- Do not generate a full beautiful scene and extract assets from it.
- Do not downscale high-resolution art into `32x32` assets.
- Do not use concept art crops as final production tiles.
- Do not treat procedural noise as moss, stone, bark, water, or corruption.
- Build asset masters first, then assemble the validation preview.
- Keep ground, edges, props, decals, and glow as separate layers.
- The preview may be beautiful, but it must be beautiful because the assets are good.

## Expected Files

| File | Purpose |
| --- | --- |
| `LAYOUT_SPEC.md` | Tile coordinates, layer plan, and asset needs. |
| `layout_grid_320x256.png` | Native layout diagram. |
| `layout_grid_4x.png` | Nearest-neighbor layout review. |
| `ground_tiles_32.png` | Minimal native 32px ground asset master. |
| `edge_tiles_32.png` | Minimal native 32px edge/transition asset master. |
| `props_32_width.png` | Tall props/root wall/lamp master with declared footprints. |
| `decals.png` | Cyan glow, purple corruption flecks, moss clusters, small leaf/flower decals. |
| `block_preview_320x256.png` | Native assembled validation block. |
| `block_preview_4x.png` | Nearest-neighbor preview only. |
| `block_preview_with_player_320x256.png` | Native scale check with player. |
| `block_preview_with_player_4x.png` | Nearest-neighbor scale-check preview. |
| `ASSEMBLY_NOTES.md` | What was accepted, what remains rough, and what should become production assets next. |

## Current Next Step

Create `layout_grid_320x256.png` and `layout_grid_4x.png` from `LAYOUT_SPEC.md`.
