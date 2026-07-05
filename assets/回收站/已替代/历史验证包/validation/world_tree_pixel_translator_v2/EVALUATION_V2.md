# World Tree Pixel Translator V2 Evaluation

Status: **experimental / translated draft / not final art**.

This is a second local-only experiment. It does not call `image_gen`, does not draw new art, and does not produce final runtime assets.

## What Changed From V1

V1 was mostly:

- white-background mask
- fit to `96x160`
- Lanczos resize
- sharpen
- RGB quantization
- simple singleton cleanup

V2 adds:

- pale edge-fringe cleanup before palette locking
- OKLab perceptual palette locking instead of relying only on RGB median-cut output
- alpha connected-component cleanup for tiny detached fragments
- three palette budgets: `32`, `48`, `64`
- a palette comparison sheet for art-direction judgment

## Outputs

- `translator_v2_palette_comparison_sheet.png`
- `translator_comparison_sheet.png`
- `translated_draft_player_grid_scale_validation.png`
- `world_tree_door_96x160_translated_draft_v2_palette_32_experimental_not_final.png`
- `world_tree_door_96x160_translated_draft_v2_palette_48_experimental_not_final.png`
- `world_tree_door_96x160_translated_draft_v2_palette_64_experimental_not_final.png`
- `world_tree_door_96x160_translated_draft_v2_palette_32_4x_nearest_preview.png`
- `world_tree_door_96x160_translated_draft_v2_palette_48_4x_nearest_preview.png`
- `world_tree_door_96x160_translated_draft_v2_palette_64_4x_nearest_preview.png`
- `translator_stats.json`

## V2 Result

V2 is better than ordinary resize and slightly more controlled than V1, but it is still not production art.

The improvement is real but bounded:

- The palette is now explicitly locked to `32/48/64` opaque colors.
- The output has fewer arbitrary color ramps and less RGB quantization weirdness.
- The door stays readable against the `32x32` grid and `64x96` player.
- The object alpha is still stable at bbox `[6, 1, 90, 159]`.

The remaining problems are still structural:

- The door wood grain is still inherited from a downsampled large source.
- Hinges and handle are not intentionally simplified for `96x160`.
- Some root-frame highlights read as busy texture instead of chosen pixel clusters.
- The image is still too front-facing/icon-like for final orthographic RPG facade use.

## Palette Variant Judgment

`32` colors:

- Cleanest large-value grouping.
- Loses too much metal/wood nuance.
- Best if a human pixel artist wants a very reduced underpaint.

`48` colors:

- Best current compromise.
- Keeps the door/frame relationship and most useful value steps.
- Still has busy wood texture that needs manual redrawing.

`64` colors:

- Keeps more source nuance.
- Also keeps more source noise.
- Useful as reference, weaker as a cleanup draft.

## Answer To The Core Question

Yes, a more advanced algorithm can translate AI pixel-like source art into a cleaner pixel draft. V2 proves that `mask + perceptual palette locking + component cleanup + nearest preview` is meaningfully better than ordinary resize.

But the hard part is not "pixel to pixel." The hard part is choosing which information should survive at game scale. Portrait pixelizers work well because models or algorithms can lean on familiar face semantics. A treehouse door needs game-specific decisions: readable opening, usable threshold, collision clarity, y-sort silhouette, and World Tree material language.

## Recommendation

Continue only as a **draft assistant**:

- Use V2 for isolated props, doors, and medium objects.
- Use the `48`-color V2 output as the default review draft.
- Do not use V2 as final runtime art.
- For final production, either regenerate a more native-size source with image model constraints or use a human/native pixel redraw guided by this draft.

The next genuinely more powerful step would not be more Pillow filters. It would be a semantic image-to-image model pass or a project-specific pixel-art model. That would be a generation workflow again, not pure local translation.
