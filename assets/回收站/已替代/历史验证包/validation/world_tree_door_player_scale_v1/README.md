# Door Player Scale Validation V1

Status: scale validation only. All concept-image crops in this folder are reference-only and must not be used as production art.

## Source

- Concept source: `assets/vertical_slice/treehouse_slice_v2_art/treehouse_vertical_slice_art_target_v2.png`
- Player source: `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_64x96.png`
- Moss diagnostic fill: `assets/tiles/world_tree_moss_32/model_generations/world_tree_moss_fill_model_source_v1_crop512_center_clean.png`

## Measurements

- Source concept size: `1122x1402`
- Door leaf bounds: `(326, 283, 391, 413)` -> `65x130`
- Door/frame reference crop: `(304, 248, 424, 424)` -> `120x176`
- Current player: `64x96`
- Base logical grid: `32x32`

## Verdict

The concept door reads larger than the current player, which is correct. A production door should not be squeezed into one `32x32` cell.

Recommended production door target:

- visual bounds: `80x144` as the first practical target
- upper allowance: `96x160` if the arch, lantern trim, or bark frame need more detail
- logical footprint: `2x1` cells for placement
- opening: about `32-40px` wide
- pivot: bottom center of the threshold/contact line

The current `64x96` player remains valid. Enlarging the player is not required for this scale relationship.

## Files

- `door_reference_native_crop.png`: no-scaling measured concept door crop, reference-only
- `door_context_native_crop.png`: no-scaling concept context crop, reference-only
- `door_player_scale_comparison.png`: size candidate comparison on a `32x32` grid
- `door_player_scale_ingame_preview.png`: in-game proportion preview using current player

## Next Step

After user review, produce one native production door asset at `80x144` or `96x160`. Do not build the whole treehouse before this door scale is accepted.
