# Moss Fill Mask Validation

Status: technical validation scene, not final art approval.

## Purpose

This validation checks whether a larger moss fill material can coexist with `32x32` terrain logic without creating a high-detail/low-detail split.

The scene uses:

- a `512x512` no-scaling crop from the V1 moss ImageGen source,
- a `512x512` red diagnostic mask made of exact `32x32` cells,
- the existing `world_tree_texture_overlay.gdshader`,
- nearest-filtered world-space sampling,
- the current player sprite as a scale reference.

## Files

- Scene: `res://scenes/moss_fill_mask_validation.tscn`
- Overlay script: `res://scripts/moss_fill_mask_validation.gd`
- Diagnostic mask: `res://assets/tiles/world_tree_moss_32/_templates/moss_512_map_mask_validation_32x32.png`
- Fill source crop: `res://assets/tiles/world_tree_moss_32/model_generations/world_tree_moss_fill_model_source_v1_crop512_center_clean.png`
- Static preview: `res://assets/tiles/world_tree_moss_32/model_generations/moss_fill_mask_validation_scene_preview.png`
- Static checker: `tools/validate_moss_fill_scene.py`

## Controls

- `F1`: toggle the `32px` grid overlay.
- `F2`: toggle labels.

## Verdict

The structure is viable:

- `512x512` fill does not inherently conflict with `32px` terrain masks.
- The fill remains continuous across cells because it is sampled in world space.
- A small edge/contact layer can visually bind the mask boundary to the fill.

The current V1 fill art is not accepted as final:

- visible checker/noise base,
- repeated leaf motifs,
- excessive color count and softness,
- source-image artifact risk.

Use this scene to validate the pipeline. Replace the fill texture with a stronger V2 source when ImageGen is available again.

## Verification

Run:

```powershell
& 'C:\Users\LOGFATAL\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' 'C:\Users\LOGFATAL\Documents\New project 2\tools\validate_moss_fill_scene.py'
```

Expected:

```text
moss fill validation scene checks passed
```
