# World Tree Treehouse Translator V4b Evaluation

Status: **experimental / translated draft / not final art**.

This experiment processes the treehouse module from:

`assets/vertical_slice/treehouse_slice_v2_art/treehouse_modular_asset_sheet_source_v2.png`

No `image_gen` call was made. No new art was drawn. The script only crops, masks, samples, palette-locks, cleans, and validates.

## Tool

- Script:
  `tools/world_tree_treehouse_translator_experiment.py`
- Output folder:
  `assets/validation/world_tree_pixel_translator_treehouse_v4b/`

## Method

1. Rough crop the bottom treehouse region from the sheet:
   `[120, 560, 1416, 984]`
2. Build a foreground mask from the dark sheet background.
3. Keep large foreground components while filtering top-row sheet residue.
4. Crop to the resulting treehouse cutout.
5. Fit the cutout into three target canvases:
   `512x192`, `640x240`, `768x288`
6. Apply `96`-color OKLab palette locking and small-component cleanup.
7. Generate comparison and `64x96` player / `32x32` grid validation sheets.

## Outputs

- `treehouse_source_rough_crop_no_scaling_reference_only.png`
- `treehouse_large_components_cutout_experimental_not_final.png`
- `treehouse_translator_v4b_comparison_sheet.png`
- `treehouse_translated_draft_v4b_player_grid_scale_validation.png`
- `treehouse_translated_draft_v4b_512x192_palette_96_experimental_not_final.png`
- `treehouse_translated_draft_v4b_640x240_palette_96_experimental_not_final.png`
- `treehouse_translated_draft_v4b_768x288_palette_96_experimental_not_final.png`
- `treehouse_translator_v4b_stats.json`

## Result

V4b successfully isolates the full treehouse silhouette, including both left and right root masses. It also removes the floating residue that appeared in the first V4 attempt.

But as a production art route, **full-treehouse one-pass translation fails**.

What works:

- Overall silhouette is preserved.
- Main house, roof, door, windows, platform, stairs, and left/right root masses remain recognizable.
- `640x240` gives a plausible gameplay-scale footprint for reviewing composition against the `64x96` player.
- The output is much more useful than ordinary full-sheet shrinking as a planning draft.

What fails:

- Root masses collapse into hundreds of thin noisy strokes.
- Platform railings, posts, roof shingles, lamps, and support legs fight for the same pixel budget.
- The dark gaps inside roots are not production collision/occlusion decisions; they are mask artifacts plus compressed source detail.
- The module is too wide and too semantically dense for a single generic translator pass.
- It does not produce clean layer boundaries for Godot: facade, platform, stairs, roots, shadows, lights, and collision all remain fused.

## Target Size Judgment

`512x192`:

- Too compressed.
- House reads, but roots and platform detail become noisy.
- Not enough height for vertical readability.

`640x240`:

- Best current review draft.
- Player scale feels plausible.
- Still too noisy for final art.

`768x288`:

- Better detail retention.
- Very large for a single module and still not clean enough.
- More useful as a reference canvas than as a runtime asset.

## Production Verdict

Use this as:

- a scale/composition validation image
- a silhouette reference
- a source for deciding module cuts
- a guide for targeted native redraw or targeted model regeneration

Do not use it as:

- final treehouse art
- Godot runtime source
- a single packed production module
- proof that full complex buildings can be converted automatically

## Better Next Algorithmic Step

The next useful improvement is not stronger quantization. It is **semantic splitting before translation**:

- house facade / roof
- front platform
- stairs
- left root mass
- right root mass
- posts/railings
- lamps/glow accents
- contact shadow

Each piece should be translated and judged separately, then recomposed in a validation sheet. That is the first route that could plausibly become production-facing.
