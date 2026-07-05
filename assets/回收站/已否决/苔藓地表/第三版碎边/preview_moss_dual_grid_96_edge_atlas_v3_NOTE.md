# preview_moss_dual_grid_96_edge_atlas_v3

Status: `preview`, `not-final`
Created: 2026-06-07

## Purpose

Third controlled edge pass for the `96x96` WorldTree moss dual-grid tileset.

This version rejects the v2 diagonal hatching direction. The goal is a natural moss boundary made from small broken pixels, tiny leaf clusters, and irregular silhouette chips.

## Inputs

- Shape/topology source: `preview_moss_dual_grid_96_edge_atlas_v1.png`
- Shader fill source: `preview_moss_fill_864_v1_seamfixed.png`
- Visual direction reference: dense irregular moss/leaf boundary, no diagonal brush strokes

## Locked Constraints

- Atlas size remains `384x384`.
- Tile size remains `96x96`.
- Tile layout remains `4x4`.
- Red shader mask pixels remain unchanged.
- No diagonal hatching or long directional strokes.
- The `preview_` prefix is required because this is not a formal delivery asset.

## Validation

- v1 red mask pixels: `74340`
- v3 red mask pixels: `74340`
- v1 transparent pixels: `52128`
- v3 transparent pixels: `51647`

The transparent pixel reduction is intentional: v3 adds small moss fringe pixels outside the original silhouette. The red shader mask topology is unchanged.

## Art Changes

- Removed v2-style diagonal hatching.
- Added short irregular outer fringe pixels.
- Added tiny cardinal leaf clusters near hard silhouette corners.
- Added small non-directional lichen dots inside the edge band.
- Kept the base edge quieter than the dense reference so this can still function as terrain, not a bush wall.

## Review

Strengths:

- More natural than v2.
- Better matches the requested fine broken boundary direction.
- Keeps dual-grid and shader-fill structure intact.

Risks:

- Still not as dense as the reference image; this is intentional for base terrain readability.
- Hard 96px tile corners may still need a dedicated high-density decal layer if the map foreground wants richer vegetation.
- Needs in-Godot TileMap testing at nearest filtering and integer scale.

## Next Recommendation

Use v3 as the current edge atlas candidate. If more density is needed, add it through a separate edge-decal layer rather than baking the whole dual-grid edge into a heavy leaf mass.
