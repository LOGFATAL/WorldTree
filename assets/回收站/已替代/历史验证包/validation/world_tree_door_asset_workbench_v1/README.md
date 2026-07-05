# World Tree Door Asset Workbench V1

Status: production-scale workbench, not final art.

## Purpose

Prepare the first World Tree treehouse door asset at a native `96x160` production target while built-in `image_gen` is temporarily blocked by `TooManyRequests`.

This folder exists to keep scale, reference, and prompt work moving without pretending that reference crops are final art.

## Scale Decision

- Target production canvas: `96x160`
- Current player: `64x96`
- Base logic cell: `32x32`
- Logical footprint: `2x1` cells
- Usable opening target: about `32-40px`
- Pivot: bottom center at the threshold/contact line

## Files

- `door_reference_target_96x160_native_crop.png`
  - no-scaling crop from the approved treehouse concept
  - reference-only
  - not a production asset
- `door_reference_target_80x144_native_crop.png`
  - no-scaling smaller reference crop for comparison
  - reference-only
  - not a production asset
- `door_target_96x160_template_guides.png`
  - transparent production canvas guide
  - template only
  - not art
- `door_asset_workbench_96x160_player_preview.png`
  - scale preview with the current `64x96` player on a `32x32` grid
- `world_tree_treehouse_door_96x160_model_source_v1_PROMPT_PENDING.md`
  - pending built-in `image_gen` prompt

## Production Rule

Do not use the concept crops as runtime art. They are reference-only.

The accepted production door must be either:

1. model-generated as a dedicated isolated door source and then manually/native-size refined, or
2. hand-redrawn at `96x160` from the reference crop and template.

Do not downscale a large full-scene image into this asset.

## Current Recommendation

Use `96x160` for the first door attempt. It gives enough budget for:

- rounded bark arch
- heavy vertical bark frame
- plank door
- small hinges/handle
- moss on the threshold
- warm interior/light accent

If the first native pass feels oversized in the scene, crop or redraw down toward `80x144`, but do not change the `64x96` player yet.
