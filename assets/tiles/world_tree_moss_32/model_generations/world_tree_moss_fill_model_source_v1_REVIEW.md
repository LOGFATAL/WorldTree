# World Tree Moss Fill Model Source V1 Review

Reviewed: 2026-06-05

## Technical Facts

- File: `world_tree_moss_fill_model_source_v1.png`
- Actual size: `1254x1254`
- Mode: `RGB`
- Exact unique colors: `50855`
- Generation mode: built-in Codex `image_gen`
- Status: model source/reference, not final runtime fill, not a final `32x32` tile source

## What Worked

- The overall material direction is much closer to the approved World Tree root-wall source than the rough PixelLab result.
- The image stays in orthographic top-down terrain language.
- It avoids the major forbidden elements: no large root wall, no stone path, no cyan light source, no full scene.
- The moss is subdued and dark enough for the project mood.
- Small leaves, root threads, stones, and purple corruption flecks are present at a usable conceptual scale.
- The image has a better quiet/base-material read than the earlier dense procedural-looking moss attempts.

## Problems

- The built-in tool did not produce an exact `512x512` output.
- The color count is far too high for production pixel art; this confirms it is not native final pixel art.
- Some base texture reads as a regular checker/noise pattern instead of fully hand-placed moss clusters.
- Several leaf motifs repeat with similar shapes, which may become visible in world-space repetition.
- The bottom edge has visible generation artifacts and should not be used as-is.
- The image still needs a production decision before being treated as a runtime fill.

## Art Direction Verdict

Keep as a useful source/reference candidate. Do not reject the route yet.

This result is not final, but it supports the core hypothesis: general `image_gen` can produce a higher-quality World Tree moss material direction than the tested dedicated tileset output, as long as it is treated as source art and subjected to strict validation.

## Recommended Next Step

Do not slice this into `32x32` tiles.

Next useful validation is a controlled review sheet:

1. Compare this source against the approved root-wall source and the rejected PixelLab example.
2. Crop several native-size `512x512` windows only if the crop is taken without scaling.
3. Test one crop behind the existing `32px` dual-grid mask shader.
4. Judge whether the pixel density and edge layer can visually coexist.

If the checker/noise base reads too artificial in the shader preview, generate V2 with stricter instructions:

- less repeating checker texture
- fewer leaf-ring motifs
- lower purple fleck frequency
- more irregular moss massing
- keep edges clean but avoid bottom artifact bands
