# World Tree Scale System Design

Status: approved scale direction.

## Goal

Preserve a `32x32 px` logical grid for gameplay while allowing the World Tree project to reach the approved concept-art quality through native-size multi-cell visual modules.

## Core Decision

The project uses:

```text
32px logical grid
+ native-size multi-cell art
+ layered terrain/decal/prop/light composition
```

The logical grid controls gameplay. It does not cap the visual bounds of doors, buildings, roots, stairs, cliffs, or other set pieces.

## Scale Contract

| Element | Visual target | Logical footprint / rule |
| --- | --- | --- |
| Base cell | `32x32 px` | Movement, terrain adjacency, placement, and TileMap logic |
| Normal camera | `32x18 cells` | `1024x576 px` logical viewport |
| Optional closer camera | about `28x16 cells` | Review option only; do not change asset scale |
| Player | `64x96 px` | About `20-24x12-18 px` collision footprint |
| Door | `64-96 px` wide, `112-160 px` tall | Usually `2x1` cells for placement; opening about `32-40 px` |
| Small building facade | `320-448 px` wide, `256-384 px` tall | Multi-cell prop with declared footprint and pivot |
| Stairs | `96-160 px` wide, `128-256 px` long | Multi-cell walkable or transition module |
| Root/cliff wall | `96-512+ px` visual bounds | Multi-cell modular set piece |
| Small decal | `4-16 px` | No collision |
| Large ground decal / shrub | `16-32 px` | Separate from base terrain; collision only when intentionally promoted to prop |

## Terrain Detail Budget

Base moss:

- `1-4 px` micro-clusters
- quiet value variation
- no focal objects
- no leaf or root motif larger than the player foot

Small leaves:

- `4-8 px`
- sparse
- may be baked into selected variants, but not uniformly repeated

Leaf-cluster decals:

- `8-16 px`
- separate overlay sprites
- used to break repetition

Large grass clumps and shrubs:

- `16-32 px`
- separate decal or prop layer
- never part of the universal base fill

## Large Module Rules

Every door, building, stair, root wall, cliff, and other tall module must declare:

- native visual dimensions
- logical footprint
- bottom-center or footprint-aligned pivot
- collision bounds
- walkable opening, when applicable
- y-sort origin
- occlusion/foreground behavior

Large modules must be authored at native runtime size. They must not be generated as large concept art and then compressed into one `32px` cell.

## Camera And Map Overview

Normal gameplay remains at native pixel density with a moving camera.

A whole-map overview must use a dedicated simplified representation:

- biome and terrain masses
- paths and landmarks
- restoration state
- major structures

Do not create the overview by continuously shrinking every gameplay sprite and terrain detail until the entire map fits on screen.

## Quality Strategy

Concept-art quality comes from the composition of:

1. quiet base terrain
2. 32px terrain transitions
3. native-size multi-cell structures
4. root and cliff modules
5. decals and props
6. contact shadows and foreground occlusion
7. controlled cyan life light and purple corruption accents

No single `32x32` tile is expected to carry the full visual identity.

## Next Validation Slice

Build one native-scale composition based on the approved concept:

```text
one 64-96 x 112-160 door
+ current 64x96 player
+ 32px logical grid
+ quiet moss base
+ one platform/contact edge
+ one contact-shadow layer
```

The slice should answer:

- Does the player read at the correct size beside a production-scale door?
- Does the 32px grid remain invisible during normal play?
- Can a large visual module preserve concept-level detail without breaking gameplay placement?
- Does the quiet moss base support rather than compete with the focal structure?

Do not build the full treehouse before this composition passes.
