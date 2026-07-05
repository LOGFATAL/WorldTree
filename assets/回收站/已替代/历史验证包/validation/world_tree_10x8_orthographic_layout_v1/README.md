# World Tree 10x8 Orthographic Layout v1

Status: approved only as a structure and perspective check. Not approved as final art.

This folder corrects the previous direction mistakes:

- no large AI image is used as production source
- no downscaling into a 320x256 target
- no 45-degree isometric or diamond-grid view
- no procedural detail is treated as hand-painted final art

## Purpose

This layout proves the intended map view before art production:

- canvas: `320x256 px`
- grid: `10x8` square tiles
- base tile: `32x32 px`
- camera language: orthographic top-down RPG map, not isometric
- tall props use a `32px` footprint while their visual height can exceed one tile

## Files

| File | Role |
| --- | --- |
| `orthographic_layout_320x256.png` | Clean native 320x256 layout, no grid. |
| `orthographic_layout_4x.png` | Nearest-neighbor preview for human review only. |
| `orthographic_layout_with_grid_320x256.png` | Native layout with grid and footprint boxes. |
| `orthographic_layout_with_grid_4x.png` | Enlarged footprint review preview only. |

## What This Is Not

This is not a high-quality hand-painted pixel-art validation block.

The art-quality pass still has to be produced natively at the target scale. The next art pass must preserve the same orthographic layout rules while raising the visual quality toward the approved concept images.

## Structure Notes

- Top-left block: elevated root/cliff mass, grid-aligned.
- Right block: raised bank/cliff face, grid-aligned.
- Center/lower area: walkable stone path and player footprint.
- Bottom-left: water patch.
- Bottom-right: localized corruption patch.
- Lantern: one 32px footprint with taller upright art.

The next pass should not add random pixel noise. It should replace flat structure with controlled hand-painted clusters, material transitions, and localized glow/shadow while keeping the same square grid logic.

