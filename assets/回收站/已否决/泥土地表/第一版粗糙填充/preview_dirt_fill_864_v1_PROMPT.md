# preview_dirt_fill_864_v1

Status: `preview`, `not-final`, `fill texture source`
Generated: 2026-06-07
Mode: built-in ImageGen

## Files

| File | Role |
| --- | --- |
| `preview_dirt_fill_source_v1.png` | Selected generated source, `1254x1254 RGBA` |
| `preview_dirt_fill_864_v1.png` | Center crop, `864x864 RGBA` |
| `preview_dirt_fill_864_v1_tilecheck_2x2.png` | Raw crop repeat check, `1728x1728 RGBA` |
| `preview_dirt_fill_864_v1_seamfixed.png` | Local seam-reduced fill, `864x864 RGBA` |
| `preview_dirt_fill_864_v1_seamfixed_tilecheck_2x2.png` | Seamfixed repeat check, `1728x1728 RGBA` |

## Reference

Primary style reference:

`assets/concepts/world_tree_mvp_opening_area_v2.png`

The reference controls palette, atmosphere, and pixel-art character only. Its scene composition and objects were not requested in the generated material.

## Prompt

```text
Use case: stylized-concept
Asset type: WorldTree dirt fill texture source, non-final preview material for a 96px dual-grid terrain shader
Reference image: the visible WorldTree MVP opening-area concept image is the primary style and palette reference only. Match its dark handcrafted pixel-art atmosphere and earthy ground palette, but do not reproduce its scene, buildings, roots, paths, water, lights, or objects.
Primary request: Create a square, seamless-looking pixel-art dirt ground material for the WorldTree ecological restoration RPG. This is a quiet base fill texture behind dual-grid edge masks, not a complete tile and not a scene.
View: strict orthographic top-down ground material, flat surface only, no horizon, no perspective, no directional lighting.
Subject: compact moist forest soil with fine granular variation, subtle packed-earth mottling, tiny restrained pores and very sparse hairline micro-cracks.
Style: handcrafted game pixel art matching the WorldTree concept; crisp pixel clusters, readable material structure, restrained detail density, no painterly blur, no photorealism.
Palette: low-saturation dark brown-gray, bark brown, muted umber and subtle olive-brown undertones. Avoid bright orange, yellow farm soil, red clay, beige sand, and dirty yellow-green speckling.
Composition: material fills the entire square evenly; no focal point, no border, no vignette, no large patches, no obvious central feature. Broad value changes must be very weak so repetition is not obvious.
Lighting: soft neutral ambient light only, no cast shadows, no highlights, no dramatic contrast.
Allowed detail: fine soil grains, tiny irregular dark pores, sparse very thin micro-cracks no longer than a small pixel cluster.
Do not include: stones, pebbles, rocks, roots, wood, branches, leaves, grass, moss clumps, flowers, mushrooms, footprints, paths, furrows, farm rows, puddles, water, props, tile borders, text, symbols, watermark, checkerboard transparency.
Critical production constraints: clean and quiet base material; no large objects; no large cracks; no strong repeated motifs; no diagonal hatching; no directional brush strokes; no edge treatment. Designed for later center-cropping into an 864x864 fill texture and local seamless correction.
```

## Review

Verdict: usable as the first dirt-fill review candidate, not final.

- The palette is compatible with the WorldTree MVP concept.
- Object exclusions were respected.
- Local seam correction removed the strongest repeat boundary.
- Grain and micro-crack density are slightly higher than the ideal quiet base fill.
- Wait for art-direction approval before building the 16-tile dirt edge atlas.
