# preview_moss_dual_grid_96_edge_atlas_v2

Status: `preview`, `not-final`
Created: 2026-06-07

## Purpose

Second controlled edge pass for the `96x96` WorldTree moss dual-grid tileset.

This pass keeps the demo-derived dual-grid topology intact while making the edge less blunt.

## Inputs

- Shape/topology source: `preview_moss_dual_grid_96_edge_atlas_v1.png`
- Shader fill source: `preview_moss_fill_864_v1_seamfixed.png`

## Locked Constraints

- Atlas size remains `384x384`.
- Tile size remains `96x96`.
- Tile layout remains `4x4`.
- Red shader mask pixels remain unchanged.
- The `preview_` prefix is required because this is not a formal delivery asset.

## Validation

- v1 red mask pixels: `74340`
- v2 red mask pixels: `74340`
- v1 transparent pixels: `52128`
- v2 transparent pixels: `51575`

The transparent pixel reduction is intentional: v2 adds a small amount of outer moss fringe and broken edge pixels. The red shader mask topology is unchanged.

## Art Changes

- Added a rougher 1-3 px outer moss fringe.
- Added small dark broken pixels along the silhouette.
- Added sparse grass/lichen strokes inside the edge band.
- Recolored the edge band to sit closer to the seamfixed fill.
- Preserved pure red fill regions for `texture_overlay` shader replacement.

## Review

Strengths:

- Edge is less blunt than v1.
- The silhouette reads more organic at `96px` scale.
- Shader-fill test remains structurally valid because the red mask is unchanged.

Risks:

- Some inner grass clumps are still a little visible for a base terrain edge.
- The seamfixed fill is acceptable for testing, but still has broad repeated value clouds.
- This atlas still needs in-Godot TileMap testing with the real shader and camera scale.

## Next Recommendation

Use this as the current Godot test candidate. If the in-engine preview still feels noisy, make v3 by reducing grass clump brightness and increasing only the tiny dark edge pixels.
