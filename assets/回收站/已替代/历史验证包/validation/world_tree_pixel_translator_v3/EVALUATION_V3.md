# World Tree Pixel Translator V3 Evaluation

Status: **experimental / translated draft / not final art**.

V3 keeps the V2 palette-lock pipeline, but changes the source preparation step.

## New Step

Before any resize or palette translation, V3 now calls `prepare_source_and_mask()`:

1. If the source has useful alpha, use alpha as the foreground mask.
2. Crop the source and mask to the alpha bbox, removing transparent padding first.
3. Only if the source has no transparency, fall back to white-background detection.

This matters because transparent PNG model outputs or manually cleaned sources should not be treated as white-background images. Alpha is stronger evidence than color thresholding.

## Current Door Result

The current door source is still RGB on a white background:

- original source size: `971x1619`
- normalized source size: `971x1619`
- mask source: `white-background`

So the visible door result is expected to match V2 closely.

## Alpha Branch Verification

The alpha branch was verified with a transparent-padded probe made from the existing translated draft:

- probe source size: `140x180`
- normalized alpha-trim size: `84x158`
- mask source: `alpha`
- mask bbox after trimming: `[0, 0, 84, 158]`

The probe is only a technical validation artifact. It is not new art and not a production asset.

## What This Improves

- Transparent-background model sources no longer waste scale budget on empty padding.
- Existing alpha cutouts keep their true subject bounds.
- White-background cleanup remains available for current door sources.
- `translator_stats.json` now records `mask_source`, `original_source_size`, and `normalized_source_size`.

## Remaining Limit

This still does not solve semantic pixel-art decisions. It improves the transfer hygiene before scaling, but final art still needs native redraw or a model/image-to-image pass that understands the object structure.
