# World Tree Moss 32px TileSet

Status: formal 32px terrain production path, early technical baseline.

This folder is the clean target location for the World Tree moss/grass TileMap work. It replaces the mixed experimental folder under `assets/dual_grid/world_tree_moss_dualgrid_v1`.

## Scale

| Item | Value |
| --- | --- |
| Base tile | `32x32 px` |
| Dual-grid atlas target | `4x4 tiles`, `128x128 px` total |
| Fill material target | `512x512 px` |
| Runtime view target | `32x18 tiles`, `1024x576 px` |
| Filtering | nearest, no fractional scaling |

## Current Files

| File | Role |
| --- | --- |
| `moss_fill_512_v2_source_mirror_quilt.png` | Technical fill material derived from v2 source art. Good enough for shader testing, not final art. |
| `moss_fill_512_v2_source_repeat.png` | Source-faithful fill comparison. Preserves v2 detail but repeats visibly. |
| `moss_fill_compare_ac.png` | A/C review sheet for the two fill tests. |
| `world_tree_texture_overlay.gdshader` | Shader that replaces red mask pixels with world-space repeating fill. |
| `_templates/moss_dual_grid_mask_template_32x32_4x4.png` | Exact 32px dual-grid mask template for Godot setup. Template only, not final art. |
| `_templates/moss_dual_grid_mask_template_32x32_4x4_preview.png` | Enlarged review preview for the mask template. |
| `_templates/moss_512_map_mask_validation_32x32.png` | 512px diagnostic mask made from exact 32px cells. Template only, not art. |
| `MOSS_FILL_MASK_VALIDATION.md` | Notes for the independent Godot validation scene that tests 512px fill plus 32px mask logic. |

## Validation Scene

Current independent scene:

`res://scenes/moss_fill_mask_validation.tscn`

This scene tests the production structure, not the final art quality:

- 512px moss fill sampled in world space
- 32px-cell red mask controlling terrain shape
- existing `world_tree_texture_overlay.gdshader`
- player sprite included as scale reference

Static preview:

`assets/tiles/world_tree_moss_32/model_generations/moss_fill_mask_validation_scene_preview.png`

## Rejected Candidates

`native_moss_base_v1` was rejected and moved to:

`assets/_asset_trash/rejected_moss_base_20260605/native_moss_base_v1_diagonal_pattern_rejected/`

Reason: it was native-size and deterministic, but it read as a visible diagonal/procedural pattern and did not match the approved World Tree concept-art mood.

## Production Notes

The final dual-grid atlas must not be made by shrinking a large image. It should be painted or generated directly around the 32px cells:

- red mask area: replaceable fill
- 1-2 px dark under-edge
- broken moss clumps along the silhouette
- small yellow-green highlights used in clusters, not uniform noise
- no baked blue glow, roots, stone slabs, lantern light, or purple corruption in the base grass fill

The fill material can be `512x512` because the shader samples it in world space. The edge atlas remains `32x32` per tile because it controls gameplay-visible terrain shape.
