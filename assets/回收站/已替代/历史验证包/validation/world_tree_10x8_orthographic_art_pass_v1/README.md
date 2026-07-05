# World Tree 10x8 Orthographic Art Pass v1

Status: art-pass work package. No accepted final art target yet.

This folder is the production handoff for the next native `320x256` hand-painted pixel-art pass.

It exists because two previous routes were rejected:

- procedural pixel noise looked messy and did not meet the hand-painted quality bar
- AI-generated full scenes risked large-image generation, downscaling, and wrong 45-degree/isometric perspective

## Non-Negotiable Rules

- Canvas stays `320x256 px`.
- Grid stays `10x8` square tiles.
- Base tile stays `32x32 px`.
- View is orthographic top-down RPG, not isometric and not diamond-grid.
- No high-resolution image may be downscaled into this target.
- No random procedural noise may be treated as final moss, stone, roots, or light.
- Concept crops are quality references only; do not cut them into production tiles.

## Files

| File | Role |
| --- | --- |
| `paintover_base_layout_320x256.png` | Native orthographic structure layout, clean. |
| `paintover_base_layout_with_grid_320x256.png` | Same layout with grid and footprint review. |
| `paintover_layer_stack_preview_320x256.png` | Colored masks composited over the layout. |
| `paintover_*_4x.png` | Nearest-neighbor review previews only. |
| `masks/` | Native `320x256` masks for major art regions. |
| `reference_crops/` | Native `320x256` 1:1 crops from approved concept art, used only as quality references. |
| `palette_and_material_refs/` | Extracted palette and native material samples for the hand-painted pass. |
| `ART_PASS_EXECUTION.md` | Step-by-step execution and rejection checklist for the next art pass. |
| `art_pass_rejection_review_20260605.md` | Rejection record for the first soft/paint-sampled target attempt. |

The first `art_pass_target_*` attempt was rejected and moved to:

`assets/_asset_trash/rejected_art_pass_20260605/soft_painted_art_pass_target_v1/`

## Layer Intent

The hand-painted pass should paint over the base layout while preserving these categories:

- walkable moss ground
- old stone path
- mud/soft transition patches
- top-left root/cliff mass
- right-side raised bank/cliff face
- bottom-left water
- bottom-right corruption
- lantern with 32px footprint and taller visual height
- cyan life glows embedded in roots/terrain
- player footprint readability

## Quality Bar

The next art pass must feel closer to the reference crops than to the layout image.

Look for:

- deliberate pixel clusters, not random dots
- moss density that has quiet areas and accent clusters
- old stones with readable shape, chips, cracks, and moss in the joints
- roots with volume, bark highlights, and dark undercuts
- cyan and amber lights that are localized and useful for composition
- purple corruption that stays localized instead of becoming visual noise

## Rejection Conditions

Reject the pass immediately if:

- it becomes 45-degree/isometric
- it uses a non-320x256 source that was resized down
- it looks like flat colored blocks with noise sprinkled on top
- tile boundaries become more important than material shape
- props do not declare footprint, pivot, and visual bounds
- it no longer resembles the approved World Tree concept art language

## Current Accepted Output

There is currently no accepted `art_pass_target_320x256.png` in this folder.

The next target must be created at native `320x256` with crisp pixel clusters and a controlled palette. Do not restore the rejected soft target as a production baseline.
