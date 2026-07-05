# World Tree Moss Fill Model Source V2 Prompt Pending

Status: pending generation. Built-in Codex `image_gen` returned `TooManyRequests` twice on 2026-06-05 before producing V2.

Purpose:

Generate a second World Tree moss fill material source image that preserves the useful mood of V1 while fixing V1's checker/noise base, repeated leaf-ring motifs, oversized focal details, and edge artifact risks.

## Prompt

```text
Create one game-production source image for a dark fantasy World Tree restoration RPG.

Asset type: moss ground fill material source for a Godot top-down RPG map.
Intended runtime meaning: the image represents a broad 512x512 pixel area of game-world ground, covering 16 by 16 logical 32px map cells. It is NOT a high-resolution illustration to be downscaled. Keep the visual pixel density appropriate for native game pixels: crisp, deliberate 2-4 pixel clusters, no painterly blur, no antialiasing look.

Primary request: a quiet, high-quality hand-painted pixel-art moss ground material for the World Tree opening area. Damp ancient subdued olive moss, dark ecological fantasy mood, readable walking surface, restrained detail density.

Composition: square texture-like ground material filling the frame, orthographic top-down RPG view, no horizon, no camera perspective, no isometric angle, no grid lines, no character, no scene props.

Material language: irregular layered moss massing, soft dark olive base, muted yellow-green accents used sparingly, tiny moss leaves in small broken clusters, occasional tiny pebbles, very rare muted purple corruption specks, a few tiny buried root threads.

Important fixes compared with the previous version:
- no checkerboard base texture
- no regular grid-like micro-pattern
- no repeated ring-shaped leaf motifs
- no obvious tiled or stamped motifs
- no long sticks or large root threads
- no oversized focal leaf clusters
- no bright neon yellow patches
- no bottom-edge artifact band
- keep the walking surface calmer and less busy

Pixel-art requirements: crisp hand-placed pixel clusters, limited dark olive / moss green / muted yellow-green / earthy brown palette, mostly 2-4px clusters, readable calm base, no uniform procedural noise, no blurry brush strokes, no photoreal texture, no vector art.

Avoid: cyan glow, cyan crystals, large roots, root wall, stone path, big rocks, flowers, full scene objects, visible grid, isometric view, diagonal diamond-grid view, generic grass, high-frequency noise, checkerboard texture, text, labels, UI, watermark.

Seam behavior: make the image plausible as a large repeating world-space fill; keep border details quiet and avoid cut-off objects or artifact bands on every edge.

Output should be a single square image, no labels, no UI, no watermark, no text.
```

## Required Post-Generation Steps

1. Copy the generated image into this folder as `world_tree_moss_fill_model_source_v2.png`.
2. Record the actual generated source path.
3. Measure actual image size, mode, and approximate color count.
4. Create a no-scaling native `512x512` crop that avoids any edge artifacts.
5. Repeat the existing `512 fill + 32px mask` coexistence preview.
6. Review V2 against V1 before any Godot integration.
