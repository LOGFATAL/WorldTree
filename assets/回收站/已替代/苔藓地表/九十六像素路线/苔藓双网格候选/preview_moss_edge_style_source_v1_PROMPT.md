# preview_moss_edge_style_source_v1

Status: `preview`, `not-final`, `edge style source`
Generated: 2026-06-07
Mode: built-in ImageGen

## File

`preview_moss_edge_style_source_v1.png`

Generated size:

`1254x1254 RGB`

## Purpose

This is a visual style source for the `96x96` moss dual-grid edge art.

It is not the final `4x4` atlas and must not define tile topology. The correct topology remains:

`preview_reference_dual_grid_96_nearest_from_tilemapdemo.png`

## Prompt

```text
Use case: stylized-concept
Asset type: WorldTree moss edge style source, non-final preview reference for a 96px dual-grid tileset
Primary request: Create a square pixel-art style source sheet showing mossy grass terrain edge treatments for a 96x96 dual-grid tileset. This is NOT the final 16-tile atlas and must not define the red mask topology. It is only a visual reference for edge art that will later be applied to a fixed mask template.
Input images: The visible red-mask dual-grid image is the topology reference. Do not redraw or reinterpret its tile shapes; only explore edge style details compatible with that kind of irregular moss boundary.
Scene/backdrop: flat top-down pixel-art terrain edge samples on a dark neutral background, several horizontal and curved moss edge strips, inner/outer corners, small concave notches, and a few short vertical edge examples.
Subject: mossy ground edge where quiet olive moss fill meets dark outside/background. Edge has richer 96px-scale details: irregular pixel grass tips, soft dark underside, muted olive moss fringe, small 1-3 pixel grass marks, subtle shadow at the outer edge, and a smooth color transition into the fill material.
Style/medium: hand-painted pixel art, top-down orthographic, crisp nearest-friendly pixels, compatible with WorldTree moss fill texture. More detailed than 16px, but still clean and game-readable.
Composition/framing: square source sheet with multiple edge samples separated by empty dark background. No red mask. No tile grid labels. No UI. Keep samples large enough to study edge thickness and pixel clusters.
Lighting/mood: soft ambient light, no cast shadows, no dramatic highlights.
Color palette: muted olive green, darker moss green, slightly warm shadow green, restrained yellow-green accents only in tiny grass tips. Match the existing preview moss fill texture: calm, low-noise, not dirty yellow.
Materials/textures: moss fringe, fine grass tips, compact pixel clusters, subtle dark edge shadow.
Constraints: Do not create a final tileset. Do not invent the 16 tile shapes. Do not use red fill masks. Do not include stones, wood, roots, flowers, paths, water, props, labels, or text. Edge thickness should feel usable for 96x96 tiles: roughly 10-24 px of visible edge detail. Inner transition must be gentle enough to blend with a clean moss fill texture. Outer silhouette may be irregular but must stay readable.
Avoid: full-canvas grass texture, complete map scene, rocks, logs, branches, flowers, large grass clumps, heavy noise, blurry painterly edges, diagonal isometric perspective, red mask color, UI labels, watermark.
```

## Review

Verdict: useful style source, not usable as final atlas art.

Strengths:

- Shows a workable `96px`-scale moss edge thickness.
- Outer fringe and dark underside are clearer than the 16px source.
- Provides good references for grass tips, soft edge shadow, and concave/convex edge treatment.

Risks:

- Interior grass tips are too frequent for a quiet base terrain.
- The color is slightly brighter/yellower than the current fill texture.
- The samples do not preserve the exact 16-tile topology and must not be traced directly as final masks.

Use:

Sample the idea of edge thickness, fringe density, and outer darkening, then apply those principles manually or procedurally while preserving `preview_reference_dual_grid_96_nearest_from_tilemapdemo.png`.
