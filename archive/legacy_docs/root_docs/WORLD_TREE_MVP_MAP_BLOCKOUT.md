# World Tree MVP Map Blockout v0.1

## 1. Purpose

This file turns the current high-quality concept image into a buildable Godot map plan.

Current playable background:

`assets/concepts/world_tree_mvp_opening_area_v2.png`

Previous visual target:

`assets/concepts/world_tree_mvp_high_quality_concept.png`

This is not a final GDD. It is the first playable-area blueprint for the MVP loop:

```text
wake near treehouse
-> collect polluted water
-> purify water
-> feed the World Tree
-> sleep / night absorb
-> next morning: first revival patch + root-cellar entrance appears
```

## 2. Map Scale

- Legacy concept-underlay tile size: `32x32`
- Legacy concept-underlay map grid: `48x32`
- Legacy concept-underlay pixel size: `1536x1024`
- Current production cell size: `32x32`
- Current logical viewport: `2048x1024`
- Coordinate origin: top-left tile is `(0, 0)`
- Camera: free follow for prototype, but first camera framing should show the treehouse, tree base, left pool, and purifier within one short walk.

The current playable background is `1536x1024`, so one `32x32` tile equals one grid cell over the concept. After the 2026-06-08 scale reset, these coordinates are again valid as the first production blockout coordinate basis, though camera framing still needs Godot validation against the `2048x1024` viewport target.

## 3. Primary Landmarks

| Landmark | Grid Rect | Role | Initial State |
| --- | --- | --- | --- |
| World Tree trunk | `(16,0)` to `(31,12)` | main base, visual anchor | visible, blocked |
| World Tree roots | `(10,5)` to `(36,19)` | base footprint, collision and paths | visible, partly blocked |
| Feed point / tree doorway | around `(24,14)` | give purified water to tree | active |
| Hidden root-cellar entrance | around `(24,14)` | unlock after first night absorb | hidden / blocked by roots |
| Player treehouse | `(11,17)` to `(17,21)` | spawn, sleep, early safe point | active |
| Polluted water pool A | `(2,8)` to `(14,16)` | first polluted-water source | active |
| Simple purifier | `(36,14)` to `(41,19)` | converts polluted water to clean water | active |
| Ruined purification basin | `(20,22)` to `(32,29)` | first repair target / future production | inactive ruin |
| Outer corrupted pockets | `(0,0)` to `(47,31)` edges | atmosphere, later threat sources | decorative only in MVP |

## 4. First Five-Minute Route

| Step | Player Goal | Target Tile | Notes |
| --- | --- | --- | --- |
| 1 | Spawn outside treehouse | `(15,22)` | camera starts with treehouse and tree base readable |
| 2 | Inspect World Tree | `(24,14)` | optional prompt, reinforces goal |
| 3 | Collect polluted water | `(8,12)` | left pool is close, visible, and fenced |
| 4 | Use purifier | `(38,17)` | right side route crosses tree roots / stone path |
| 5 | Feed World Tree | `(24,14)` | main ritual interaction point |
| 6 | Sleep | `(14,20)` | return to treehouse |
| 7 | Morning result | around `(24,14)` | green revival expands, cellar entrance appears |

## 5. Layer Plan

Use separate Godot layers instead of baking everything into one texture.

| Layer | Contents | Implementation |
| --- | --- | --- |
| `L0_BaseGround` | dry cracked mud, low-noise moss, corrupted ground | `TileMapLayer` |
| `L1_TerrainEdges` | grass-mud, stone-ground, corruption-ground, water-bank transitions | `TileMapLayer` |
| `L2_StonePaths` | warm stone paths, terraces, stair pads | `TileMapLayer`, needs new atlas |
| `L3_WaterAndCorruption` | purple pools, blue water basin, tiny streams | `TileMapLayer` plus animated overlays later |
| `L4_LargeSetPieces` | World Tree trunk, major roots, treehouse, basin ruin, purifier | `Node2D` / sprites |
| `L5_Props` | fences, lanterns, posts, crates, small roots, moss clusters | `Node2D` or prop TileMap |
| `L6_InteractionAreas` | pool, purifier, feed point, bed, ruin, hidden entrance | `Area2D` |
| `L7_Collision` | trunk, pools, basin walls, cliffs, props | collision polygons / tile collision |
| `L8_LightingFx` | cyan sap glow, purple corruption glow, amber lamps | later; not required for logic prototype |

## 6. Walkable Areas

Keep the first route readable and uncluttered.

Primary walkable corridors:

- Treehouse to tree base: `(15,22)` -> `(24,14)`
- Treehouse to polluted pool: `(15,22)` -> `(8,12)`
- Tree base to purifier: `(24,14)` -> `(38,17)`
- Tree base to ruined basin: `(24,14)` -> `(25,24)`

Blocked or mostly blocked:

- World Tree trunk body.
- Deep root masses except marked path openings.
- Purple polluted pools.
- Ruined basin walls.
- Decorative edge cliffs and dense dead-tree pockets.

## 7. MVP Interaction IDs

| ID | Location | Function |
| --- | --- | --- |
| `polluted_pool_01` | `(8,12)` | gives `polluted_water +1` |
| `simple_purifier_01` | `(38,17)` | converts `polluted_water -1` to `clean_water +1` |
| `world_tree_feed_point` | `(24,14)` | deposits clean water into tree |
| `treehouse_bed` | `(14,20)` | triggers night absorb |
| `old_basin_ruin_01` | `(25,24)` | first repair target, inactive in first loop |
| `root_cellar_entrance_01` | `(24,14)` | hidden until first morning result |

## 8. First Revival Event

Trigger:

- Player has deposited at least `1 clean_water`.
- Player sleeps.
- Night absorb resolves.

Changes next morning:

- Convert a small patch around `(24,14)` to revived moss/grass.
- Add cyan sap glow to roots near the feed point.
- Reveal `root_cellar_entrance_01`.
- Keep the outer world dry and corrupted so the contrast is obvious.

Suggested tile-change area:

```text
Revive tiles inside rough oval:
center: (24,14)
radius x: 6 tiles
radius y: 4 tiles
exclude blocked trunk/root collision cells
```

## 9. Existing Asset Mapping

Current usable / reference assets:

| Need | Current Candidate | Status |
| --- | --- | --- |
| Visual target | `assets/concepts/world_tree_mvp_high_quality_concept.png` | use as art target |
| Main project reference | `ig_0258b17c56fee09e016a180fca3f8881919383299f786eb92b.png` | use as style reference |
| Grass atlas | `assets/world_tree_grass_dual_grid_v1/world_tree_grass_dual_grid_32x32_4x4.png` | usable candidate |
| Character | `assets/characters/world_tree_sapling_harmonized_80x128.png` | usable candidate |
| Cliff sample | `assets/world_tree_cliff_32x64_v2_sample/world_tree_cliff_32x64_v2_sample_4x2.png` | review candidate |

Missing for this map:

- High-quality warm stone path atlas.
- Dry cracked ground atlas.
- Corruption pool / purple ground atlas.
- Blue water / basin atlas.
- World Tree trunk and root set-piece sprites.
- Treehouse sprite.
- Purifier sprite.
- Ruined basin sprite/modules.
- Lantern/fence prop sprites.

## 10. Production Rule For This Map

Do not try to tile the entire concept image.

Use it as a plate for:

- landmark positions
- silhouette language
- palette and lighting roles
- density hierarchy

The playable map should be built from:

```text
quiet base tiles
+ shaped transition tiles
+ large World Tree/root sprites
+ separate props
+ restrained glow overlays
```

## 11. Next Build Step

Create a Godot blockout scene or equivalent map data using the `48x32` / `32px` grid as the first production blockout basis. Camera framing should be revalidated separately against the `2048x1024` viewport target:

1. Place flat terrain zones first.
2. Place collision rectangles for tree, pools, purifier, treehouse, and basin.
3. Place the six interaction areas.
4. Test the first five-minute route with the sapling character.

No NPCs, no weather, no combat, no automation.
