# Style Capacity Decision

Purpose: decide whether the project should stay on a `32px` logic tile route or move to larger visual units.

## Current Professional Judgment

Keep `32px` for now, but do not expect a single `32x32` base tile to match the concept art by itself.

The concept quality can still be feasible if the richness is carried by a layered production stack:

- quiet `32x32` base terrain
- expressive `32x32` transition edges
- tall root/cliff/wood modules
- decals
- local light and shadow

## When 32px Is Still Good

Stay with `32px` if:

- base terrain can stay quiet without looking cheap
- edge tiles carry material identity clearly
- tall modules restore the concept-art density
- the player remains readable
- a `32x18` camera view feels good for exploration
- tile production remains manageable

## When 32px Should Be Rejected

Reject the `32px` visual route if:

- every tile needs dense detail to look acceptable
- moss, roots, stones, and lights collapse into noise
- player and props feel pasted on top of the map
- the art only looks good when zoomed into concept crops, not at gameplay scale
- the layered pass still cannot approach the concept mood

## Larger Visual Unit Options

| Route | Logical viewport | Pros | Risks |
| --- | --- | --- | --- |
| `32px`, `32x18` visible tiles | `1024x576` | Good map scale, strong Stardew-like density, efficient TileMap logic. | Small tiles cannot carry much detail alone. Requires strong module/decal pipeline. |
| `48px`, about `21x12` visible tiles | `1008x576` | More hand-painted room per cell, better material richness, still enough screen context. | Godot/TileSet workflow is less standard; more art per tile. |
| `64px`, `16x9` visible tiles | `1024x576` | Strongest per-cell art quality and object readability. | Smaller visible world, more camera movement, heavier asset cost, less farming/sim overview. |

## Recommended Gate

Do one layered `32px` validation pass first.

If it fails the concept-art mood test, move to a `48px` visual-unit test before jumping to `64px`. `48px` is the best compromise between art quality and screen readability.

## Rule For Future Art

Never decide tile size from a single material tile alone.

Judge tile size from a playable composition containing:

- terrain base
- edge transitions
- one tall module
- one interactive prop
- decals
- local light/shadow
- player at target scale
