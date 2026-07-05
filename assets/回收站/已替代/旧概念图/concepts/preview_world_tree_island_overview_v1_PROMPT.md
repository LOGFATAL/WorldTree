# preview_world_tree_island_overview_v1

Status: `preview`, `not-final`, `overview source`
Generated: 2026-06-07
Mode: built-in ImageGen
Image:

`assets/concepts/preview_world_tree_island_overview_v1.png`

Generated size:

`1672x941 RGB`

## Purpose

First visual overview source for the opening island map. This image is meant to test the large composition: an island surrounded by polluted water, the World Tree at the center, and MVP gameplay landmarks distributed around it.

This is not final runtime art, not a TileMap, and not a direct 3x3 production slice. It is a visual mother image for later blockout, 3x3 expansion prompts, and asset extraction direction.

## Prompt

```text
Use case: stylized-concept
Asset type: WorldTree game map overview source, non-final preview concept art for later 3x3 expansion
Primary request: Create a wide top-down orthographic pixel-art overview of the first WorldTree island map. The scene is a lonely island surrounded on all sides by polluted purple-black water. A gigantic ancient World Tree stands exactly in the center of the island, much larger than any building, with massive roots spreading across the land. The island should feel playable as a dark fantasy ecological restoration RPG map, not a decorative poster.
Scene/backdrop: isolated oval island, corrupted water ring around it, dry mossy earth, old stone paths, broken ecological ruins, root platforms, polluted pools, one small treehouse safe point, one simple purifier area, one ruined basin, and a hidden root-cellar entrance near the tree base.
Composition/framing: full-map overhead/orthographic overview, 16:9 wide composition, island fully visible with generous water border around it. Center World Tree is the main anchor. Divide the composition naturally into a future 3x3 tile expansion: center area has the World Tree; left area has polluted water collection; right area has purifier/ruin; lower area has treehouse and early path; outer edges show corrupted water and dead shoreline. No labels, no UI, no text.
Style/medium: high-quality hand-painted pixel art concept source, dark fantasy World Tree ecology, readable game-map shapes first, controlled pixel clusters, not photorealistic, not isometric, not 45-degree diamond grid.
Lighting/mood: melancholic but hopeful, dim natural light, subtle cyan life glow near the World Tree and purified water, small amber warmth near the treehouse, localized purple corruption near polluted water.
Color palette: deep bark browns, muted moss greens, warm gray stone paths, cyan life accents, amber lamp accents, purple-black pollution. Keep terrain low-noise and readable.
Materials/textures: ancient bark roots, mossy ground, cracked warm stone, polluted viscous water, dry soil, old ecological machinery ruins.
Constraints: This is a preview overview source only, not final production art. Big readable shapes before texture. Show clear navigable paths and gameplay landmarks. Keep World Tree central and huge. Keep island surrounded by polluted water. Leave enough structure for later 3x3 expansion. No close-up camera, no perspective angle, no isometric view, no UI, no text, no labels, no watermark.
Avoid: generic bright fantasy grassland, dense noisy grass texture everywhere, tiny illegible clutter, full-screen tree canopy hiding the map, cropped island, cropped World Tree, symmetrical logo-like composition, photorealism, anime character focus, single object on blank background.
```

## Initial Art Review

Strengths:

- Strong central World Tree anchor.
- Polluted purple water clearly surrounds the island.
- Main regions are readable: polluted left side, purifier/ancient machinery right side, treehouse/safe point lower center, root-cellar feeling at the tree base.
- Color roles are close to the WorldTree direction: bark brown, moss olive, cyan life glow, amber warmth, purple pollution.
- Good candidate as a mood and composition mother image.

Risks:

- The camera reads as angled/isometric-adjacent rather than strict orthographic TileMap.
- The tree canopy and trunk are concept-scale, not yet separated into gameplay layers.
- Details are dense enough that direct slicing would produce inconsistent production assets.
- Built-in output size is preview-sized, not the proposed 3x3 `3840x2112` or `3840x2208` source grid.
- It should not be used directly as runtime map art.

Next recommended step:

Create a 3x3 blockout overlay based on this image, then write nine region prompts with overlap rules. Each region should remain `preview_` until it passes scale, seam, and gameplay landmark review.
