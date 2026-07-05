# WorldTree Moss Dual Grid 96

Status: `preview`, `not-final`
Created: 2026-06-07

This folder is the new `96x96` dual-grid moss terrain path.

## Current Files

| File | Role | Status |
| --- | --- | --- |
| `preview_moss_fill_source_v1.png` | ImageGen source texture | preview, not final |
| `preview_moss_fill_864_v1.png` | Center-cropped `864x864` fill texture for shader tests | preview, not final |
| `preview_moss_fill_864_v1_tilecheck_2x2.png` | 2x2 repeat check | preview, not final |
| `preview_moss_fill_864_v1_seamfixed.png` | Seam-reduced `864x864` fill texture for shader tests | preview, not final |
| `preview_moss_fill_864_v1_seamfixed_tilecheck_2x2.png` | 2x2 repeat check for seamfixed fill | preview, not final |
| `preview_reference_dual_grid_96_nearest_from_tilemapdemo.png` | Correct `384x384` / `4x4` / `96x96` reference atlas nearest-scaled from `TilemapDemo.png` | preview reference, not final |
| `preview_moss_edge_style_source_v1.png` | ImageGen source for 96px moss edge thickness/fringe style | preview style source, not final |
| `preview_moss_edge_style_source_v1_PROMPT.md` | Prompt and review for the edge style source | record |
| `preview_moss_dual_grid_96_edge_atlas_v1.png` | First topology-preserving shader-test atlas | preview, not final |
| `preview_moss_dual_grid_96_edge_atlas_v1_shaderfill_preview.png` | Local preview with red mask replaced by fill texture | preview, not final |
| `preview_moss_dual_grid_96_edge_atlas_v1_shaderfill_preview_grid.png` | Local preview with `96px` grid overlay | preview, not final |
| `preview_moss_dual_grid_96_edge_atlas_v1_NOTE.md` | Method and review for edge atlas v1 | record |
| `assets/回收站/已否决/苔藓地表/第二版斜线边缘` | Rejected v2 atlas, previews, and note | archived |
| `assets/回收站/已否决/苔藓地表/第三版碎边` | Rejected v3 atlas, previews, and note | archived |
| `world_tree_texture_overlay_864.gdshader` | Godot shader variant for `864x864` fill texture sampling | preview integration helper |
| `preview_rejected_marching_squares_mask_atlas_v1.png` | Incorrect generated marching-squares mask atlas | rejected |
| `preview_rejected_marching_squares_mask_atlas_v1_guide.png` | Incorrect generated marching-squares guide atlas | rejected |

## Scale Contract

- Base cell: `96x96 px`
- Dual-grid atlas target: `4x4` tiles, each `96x96`, total `384x384`
- Fill texture target: `864x864`, matching the old reference ratio of `tile_size * 9`
- The fill texture should be sampled by shader behind hand-authored red mask regions.
- The correct tile topology must come from `D:/godot_project/repeated-texture-on-tilemap-demo-godot-main/Assets/TilemapDemo.png`, scaled `6x` with nearest filtering from `64x64` to `384x384`.
- Do not replace the reference topology with a newly generated marching-squares interpretation.

## Fill Texture Rules

The fill texture should stay quiet and clean:

- fine moss and tiny grass only
- no stones
- no wood
- no roots
- no flowers
- no big grass clumps
- no paths
- no strong shadows
- no obvious focal object

Large grass, roots, stones, flowers, corruption marks, and leaf clusters belong in edge tiles, decals, or props, not in the base fill.

## v1 Review

Strengths:

- Clean material-only output.
- No stones, wood, roots, flowers, or prop objects.
- Works as a first `864x864` fill source for shader testing.
- 2x2 tilecheck does not show a strong hard seam.

Risks:

- Yellow-green grass tips are slightly more visible than ideal.
- Some darker soft patches may become repetitive over large areas.
- It still needs to be tested under the red-mask dual-grid edge shader before accepting the palette.

Next step:

Use `preview_reference_dual_grid_96_nearest_from_tilemapdemo.png` as the shape source for the `384x384` / `4x4` / `96x96` dual-grid edge atlas. Only refine the non-red edge art; do not change the red mask topology.

## Seamfixed Fill v1 Review

`preview_moss_fill_864_v1_seamfixed.png` is a technical cleanup pass on `preview_moss_fill_864_v1.png`.

It improves:

- hard left/right and top/bottom repeat seams
- shader-fill continuity inside large red-mask regions
- suitability for Godot repeat sampling with `overlay_scale = 1.0 / 864.0`

It does not solve:

- large-scale repetition from the source image's soft cloudy value patches
- visible motif repetition over very large terrain areas
- final palette and density tuning

Current recommendation:

Use the seamfixed fill for the next shader/dual-grid tests. For final production, make a cleaner authored seamless fill with lower contrast, fewer repeated grass motifs, and weaker broad value clouds.

## Edge Style Source v1 Review

`preview_moss_edge_style_source_v1.png` is useful for studying `96px` edge thickness, moss fringe, and dark underside treatment. It is not a final tileset and does not preserve the required 16-tile topology.

When applying this style:

- keep the red mask topology from the nearest-scaled reference
- use an edge band around `10-24px`
- keep grass tips mostly on the outer edge, not scattered through the fill
- reduce yellow-green accents compared with the style source
- match `preview_moss_fill_864_v1.png` more closely than the generated edge source

## Edge Atlas v1 Review

`preview_moss_dual_grid_96_edge_atlas_v1.png` is the first topology-preserving shader-test atlas.

It preserves:

- `4x4` tile order from the nearest-scaled reference
- `96x96` tile size
- pure red shader mask regions
- transparent outside regions
- original edge occupancy

It changes:

- non-red edge colors
- edge darkening
- subtle moss variation

It is not final art. It should be used to test the shader workflow and Godot autotile behavior before any hand-refined v2 edge pass.

## Edge Atlas v2 Review

`preview_moss_dual_grid_96_edge_atlas_v2.png` is superseded by v3.

It preserves:

- all red shader mask pixels from v1: `74340`
- `4x4` tile order
- `96x96` tile size
- `384x384` atlas size

It changes:

- adds a small 1-3 px outer moss fringe
- adds broken dark silhouette pixels
- adds sparse grass/lichen strokes inside the edge band
- uses `preview_moss_fill_864_v1_seamfixed.png` for the local shader-fill preview

Rejection reason:

The edge became less blunt, but the added diagonal hatching felt artificial and visually noisy. Do not use v2 as the Godot candidate.

## Edge Atlas v3 Review

`preview_moss_dual_grid_96_edge_atlas_v3.png` was rejected after review and moved to the asset recycle bin.

It preserves:

- all red shader mask pixels from v1: `74340`
- `4x4` tile order
- `96x96` tile size
- `384x384` atlas size

It changes:

- removes v2-style diagonal hatching
- adds short irregular outer moss fringe pixels
- adds tiny leaf clusters near hard silhouette corners
- adds subtle non-directional lichen dots inside the edge band
- uses `preview_moss_fill_864_v1_seamfixed.png` for the local shader-fill preview

Current art direction:

The topology remains useful, but the final fine edge treatment will be hand-painted. Do not treat v2 or v3 as production candidates.
