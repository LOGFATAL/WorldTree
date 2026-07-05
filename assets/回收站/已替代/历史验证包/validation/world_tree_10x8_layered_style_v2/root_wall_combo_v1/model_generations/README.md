# Root Wall Combo Model Generations

Status: model-generated art source and quality reference. Not final production tiles.

## Current Source

| File | Role |
| --- | --- |
| `root_wall_combo_model_source_v1.png` | First image-model generation for the root wall combo direction. |

## Technical Facts

- Generated with the built-in `image_gen` model path.
- Copied from the Codex generated image cache into this project folder.
- Source size: `1536x1024 px`.
- This is not a native `192x128` production asset.
- Do not downscale it directly into final tiles.

## Why It Is Kept

This image finally restores the core visual target that code-generated images missed:

- high-detail ancient root wall
- moss and stone integration
- embedded cyan life glow
- localized purple corruption
- hand-painted pixel-art mood closer to the approved concept art

## How To Use It

Use it as a model-source/reference image for the next production step:

- redraw or regenerate native-size modules from it
- extract art-direction decisions: root density, glow placement, stone/moss relationship, corruption localization
- use local crops as references for native `96x128`, `192x32`, `32x32`, and `16x16` assets

Do not use it as a direct final TileSet source by shrinking the whole image.
