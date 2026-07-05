# Root Wall Combo V1

Status: active workbench for the first layered art-quality test. Not final art.

This folder isolates one high-risk question:

Can the World Tree concept-art richness be carried by a `32px` gameplay grid when the main detail lives in a tall module, transition edge, decals, and light instead of a single ground tile?

## Files

| File | Role |
| --- | --- |
| `root_wall_combo_layout_192x128.png` | Native `6x4` layout workbench. Not final art. |
| `root_wall_combo_layout_grid_4x.png` | Nearest-neighbor review preview. |
| `modules/` | Native module templates for root wall, contact edge, glow, and decal. |
| `masks/` | Layer masks for the next art pass. |
| `reference/` | Native reference samples extracted from approved concept art. |
| `model_generations/` | Image-model outputs kept as art-direction source material, not final tiles. |
| `ART_TARGET_BRIEF.md` | Requirements for the next hand-painted/native art pass. |
| `manifest.json` | Machine-readable summary. |

## Current Decision

Do not continue making isolated `32x32` moss tiles.

The first model-generated source is saved in `model_generations/root_wall_combo_model_source_v1.png`.

Do not shrink that image into final tiles. Use it as quality reference/source direction for native modules or a targeted model regeneration pass.
