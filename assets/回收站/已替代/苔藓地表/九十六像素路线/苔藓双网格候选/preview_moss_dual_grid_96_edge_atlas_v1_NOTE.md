# preview_moss_dual_grid_96_edge_atlas_v1

Status: `preview`, `not-final`, `shader-test atlas`
Created: 2026-06-07

## Files

| File | Role |
| --- | --- |
| `preview_moss_dual_grid_96_edge_atlas_v1.png` | `384x384` atlas with preserved red shader mask and generated edge color treatment |
| `preview_moss_dual_grid_96_edge_atlas_v1_shaderfill_preview.png` | local preview with red mask replaced by `preview_moss_fill_864_v1.png` |
| `preview_moss_dual_grid_96_edge_atlas_v1_shaderfill_preview_grid.png` | same preview with `96px` grid overlay |

## Method

This atlas preserves the topology from:

`preview_reference_dual_grid_96_nearest_from_tilemapdemo.png`

The script did not generate new dual-grid shapes. It only recolored the existing non-red edge pixels.

Region handling:

- Pure red mask pixels remain `#ff0000` for shader replacement.
- Transparent pixels remain transparent.
- Existing non-red edge pixels were recolored from `preview_moss_fill_864_v1.png` samples, with an outer darkening band and sparse moss variation.

## Review

Strengths:

- Correct `4x4` / `96x96` topology is preserved.
- Red mask remains clean for `texture_overlay` replacement.
- Edge color now blends better with the `864x864` fill than the original nearest-scaled reference.
- Outer dark edge improves readability against dark background.

Risks:

- Edge art is still procedural and somewhat mechanical.
- The silhouette remains the exact 6x nearest shape, so it can feel blockier than a final 96px hand-refined edge.
- Grass tips are understated compared with the ImageGen edge style source.
- Some fill pattern repetition is visible inside the small atlas preview; actual world-space shader sampling may reduce this in-map.

Next step:

Use this atlas only for a Godot shader/autotile test. If the topology and shader workflow pass, create `v2` by hand-refining edge pixels while preserving the same red mask topology.
