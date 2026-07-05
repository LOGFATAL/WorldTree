# Next Art Pass Brief

Purpose: create one true art pass over `layer_responsibility_map_320x256.png` while preserving the World Tree concept-art mood.

This brief is for the next hand-painted/native-pixel pass. It is not a request for a generic RPG grass tile.

## Canvas

- Output: `320x256 px`
- Grid: `10x8` cells
- Base cell: `32x32 px`
- View: orthographic top-down RPG
- No high-resolution source may be shrunk into the final output

## Core Direction

The image should feel like a playable crop from the approved World Tree concept art:

- ancient giant-root settlement
- damp moss and old stone
- warm lantern amber
- cyan life glow inside roots and water devices
- localized purple corruption
- layered hand-painted pixel clusters

## What Must Carry Detail

High-detail areas:

- root/cliff masses in the upper-left and right side
- stone path edges
- water bank and corruption boundary
- cyan glow anchors
- amber lamp contact zones
- player-adjacent ground

Medium-detail areas:

- stone path interiors
- mud/grass transition patches
- moss around module bases

Quiet areas:

- broad walkable moss base
- unimportant interior ground cells
- spaces that need to keep the player readable

## Production Layer Rules

1. Base moss should stay quiet.
   - Avoid dense yellow-green speckle everywhere.
   - Use larger dark-to-mid clusters and a few deliberate leaf accents.

2. Dual-grid edges should carry terrain identity.
   - Moss teeth, broken silhouettes, wet dark under-edge, and dirt/stone contact belong here.

3. Tall modules should carry the concept-art richness.
   - Roots need bark volume, occlusion, and embedded cyan glows.
   - Cliff/bank pieces should be taller than one tile when needed.
   - Do not compress root walls into a single `32x32` cell.

4. Decals should add local life, not random noise.
   - Use leaf clusters, root threads, pebbles, blue motes, and corruption points sparingly.

5. Light and shadow should restore depth.
   - Cyan and amber should be local composition accents.
   - Contact shadows must sit under tall modules and the player.

## Rejection Gate

Reject the pass if:

- it looks like a flat tilemap with decoration sprinkled on top
- it looks like procedural noise
- it loses the wet, ancient, luminous World Tree identity
- it only looks good as a single painting and cannot be separated into production layers
- the player would be hard to read at runtime scale

## Escalation Rule

If the first real layered art pass still feels too cramped at `32px`, do not keep forcing it.

Move to a `48px` visual-unit test next. Only move to `64px` if `48px` still fails the concept-art quality bar.
