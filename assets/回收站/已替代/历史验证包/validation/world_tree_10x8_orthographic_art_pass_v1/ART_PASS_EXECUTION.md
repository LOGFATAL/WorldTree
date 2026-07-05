# Art Pass Execution Plan

Objective: create one native `320x256` orthographic hand-painted pixel-art validation block that can visually approach the approved World Tree concept art while preserving the `10x8` square-tile layout.

This is the next production target. The palette, masks, reference crops, and layout in this folder are preparation for that target.

## Output Target

Create:

| File | Requirement |
| --- | --- |
| `art_pass_target_320x256.png` | Native final-size art target, no resizing from a larger image. |
| `art_pass_target_4x.png` | Nearest-neighbor preview only. |
| `art_pass_layer_notes.md` | Notes on what changed by layer and what remains rough. |

Do not create a high-resolution scene and shrink it into the target.

If a target is rejected, move it out of this folder and leave only the layout, masks, references, and review notes here.

## View And Scale Lock

- View: orthographic top-down RPG map.
- Grid: square `32x32` tiles, `10x8`.
- Canvas: `320x256 px`.
- No 45-degree isometric, no diamond tiles.
- Tall objects may exceed 32px height, but their footprint must stay declared.

## Required Layer Order

1. **Ground Base**
   - Replace the flat green with dark olive moss.
   - Keep broad quiet zones so the map does not become noisy.
   - Use clustered detail from `moss_olive`, not random sprinkles.

2. **Stone And Mud**
   - Paint old stone slabs with uneven shape, chips, cracks, and moss in joints.
   - Mud patches should soften the path edge, not become large brown blocks.

3. **Vertical Terrain**
   - Top-left root/cliff mass gets volume first: dark undercuts, root thickness, bark highlights.
   - Right bank/cliff face should read as a raised edge, not stacked rectangles.

4. **Props And Lighting**
   - Lantern keeps one 32px footprint and taller visual height.
   - Amber light should be localized, mostly affecting nearby stone/moss.
   - Cyan life glows are embedded points, not generic neon blobs.

5. **Corruption And Final Density**
   - Purple corruption stays localized in the lower-right.
   - Add final moss/leaf/stone accents only where they support composition.
   - Stop before the surface becomes noisy.

## Mandatory Self-Checks

Before accepting any pass, answer these directly:

- Is the image still exactly `320x256`?
- Was any large image downscaled into it?
- Is the view still orthographic square-grid, not isometric?
- Does it look closer to `reference_crops/` than to the flat layout?
- Are details organized into intentional clusters?
- Are there quiet areas, or is every tile equally busy?
- Does each tall object still have a clear footprint and pivot?
- Would this still work as a playable map crop, not just a wallpaper?

If any answer fails, reject the pass immediately.

## Palette Source

Use:

- `palette_and_material_refs/world_tree_art_pass_palette.png`
- `palette_and_material_refs/world_tree_art_pass_palette.json`

Palette categories:

- `shadow`
- `moss_olive`
- `old_stone_neutral`
- `wood_stone_warm`
- `cyan_life`
- `amber_light`
- `purple_corruption`
- `support_neutrals`

Do not import random saturated greens, generic bright grass, or unrelated fantasy colors.

## Material References

Use `palette_and_material_refs/material_reference_samples_contact.png` to judge pixel-cluster language.

Important observations:

- Moss is not uniform noise. It uses dark base, small leaf clusters, and occasional warm yellow-green highlights.
- Stone has readable individual slabs and dark joints.
- Roots have dark undercuts and warm bark highlights.
- Cyan glows sit inside roots/devices/water and are composition accents.
- Purple corruption should have dark violet base plus sharp localized high points.

## Rejection Examples

Reject any pass that resembles:

- flat colored boxes with tiny dots scattered on top
- a procedural texture field
- a generic pixel-art grassland
- an isometric scene
- a beautiful large concept image squeezed into `320x256`
- a scene where tile borders dominate over material forms

## Current Next Step

Produce `art_pass_target_320x256.png` by painting over `paintover_base_layout_320x256.png`, using masks and references only as guides.

The first acceptable art pass does not need to be final production art, but it must prove that the 32px orthographic route can recover the mood and material quality of the approved World Tree concepts.

The soft/paint-sampled first attempt failed this bar and is documented in `art_pass_rejection_review_20260605.md`.
