# Root Wall Combo V1 Art Target Brief

Status: workbench brief. The images in this folder are not final art.

## Goal

Create the first native-size layered art target that proves the World Tree concept style can survive production constraints.

This combo should test:

- a tall root/cliff module
- quiet moss base
- moss-to-root contact edge
- embedded cyan life glow
- a few leaf/stone decals
- contact shadow and footprint clarity

## Canvas And Native Sizes

| Asset | Size | Purpose |
| --- | --- | --- |
| Combo canvas | `192x128 px` | `6x4` tile validation block. |
| Root wall module | `96x128 px` | Tall visual module with `96x32` footprint. |
| Moss contact edge | `192x32 px` | Terrain edge where root wall meets walkable ground. |
| Cyan glow decal | `32x32 px` | Local life glow, embedded in root or wet stone. |
| Leaf decal | `16x16 px` | Small vegetation accent. |

No final asset may be generated large and resized down to these sizes.

## Source Files

Use these as structure constraints:

- `root_wall_combo_layout_192x128.png`
- `masks/`
- `modules/root_wall_96x128_native_template.png`
- `modules/moss_contact_edge_strip_192x32_template.png`

Use these as visual quality references:

- `reference/root_wall_combo_reference_contact.png`
- `reference/root_bark_glow_96x64.png`
- `reference/stone_moss_transition_96x64.png`
- `reference/moss_quiet_64.png`
- `reference/cyan_device_water_96x64.png`

The references are not production tiles. Do not cut them directly into the final asset.

## Art Direction

The final combo must feel like the approved concept art:

- ancient root surfaces with bark volume and undercuts
- damp moss caught in crevices, not uniform grass noise
- cyan glow embedded inside root cavities or wet devices
- dark contact shadows where vertical terrain meets ground
- old stone/moss material integration on the right side
- sparse decals that feel placed by hand

## Layer Responsibilities

Root wall:

- carries most of the richness
- uses dark root shadows, warm bark highlights, and cyan cavities
- keeps the bottom `96x32` footprint readable for Godot collision/y-sort

Moss base:

- stays quiet enough for player readability
- should not become a dense yellow-green speckle field

Contact edge:

- carries moss teeth, wet occlusion, little roots, and debris
- must make the wall/ground transition feel painted, not pasted

Cyan glow:

- local and embedded
- should light nearby bark or water slightly, not flood the whole tile

Decals:

- small and deliberate
- should break repetition, not cover weak base art

## Rejection Gate

Reject the art pass if:

- it looks like the flat workbench with colors filled in
- it becomes generic fantasy grass/wood
- it loses the ancient wet World Tree mood
- root detail collapses into mush at `1x`
- moss detail becomes noisy instead of clustered
- cyan glow looks pasted on top instead of embedded
- the `96x32` footprint is unclear
- the pass cannot be separated into module, edge, decals, and light

## Decision After This Pass

If this combo reaches the concept mood, continue building the `32px` layered route.

If it still feels too cramped despite correct layering, the next experiment should be a `48px` visual-unit version of this same combo, not another `32px` grass attempt.
