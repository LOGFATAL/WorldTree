# World Tree 10x8 Block v1 Layout Spec

## Coordinate System

- Grid: `10 columns x 8 rows`
- Tile size: `32x32 px`
- Origin: top-left tile is `(0, 0)`
- Native canvas: `320x256 px`

## Layer Order

1. `L0_ground`: moss, mud, water, corruption base zones
2. `L1_edges`: moss-stone, moss-water, moss-corruption, cliff top edge
3. `L2_stone_path`: old warm stone slabs and path pieces
4. `L3_vertical`: root/cliff wall and raised bank visuals
5. `L4_props`: amber lamp / small life device with 32px footprint
6. `L5_decals`: moss clusters, leaves, cyan motes, purple crystal flecks
7. `L6_lighting`: cyan glow, amber glow, local shadow overlays
8. `L7_player_check`: current player sprite for scale only

## Tile Roles

Legend:

| Code | Meaning |
| --- | --- |
| `M` | quiet moss ground |
| `D` | mud-softened moss transition |
| `S` | old stone path |
| `E` | stone/moss edge or broken slab edge |
| `W` | lower-left life-water / polluted water edge |
| `C` | lower-right corruption edge |
| `R` | root/cliff vertical terrain footprint |
| `L` | amber lamp footprint, visual may extend upward |
| `G` | cyan life glow decal focus |
| `P` | player scale-check standing tile |

## 10x8 Map

```text
y\x  0 1 2 3 4 5 6 7 8 9
0    R R R M M M M M M M
1    R R R D E S S E M M
2    R R D E S S S E L M
3    M D E S S M E S S E
4    W W E S P S E M C C
5    W W W E S E M C C C
6    W W M D S D M M C C
7    M M M D S E M M C C
```

## Footprints And Tall Visuals

| Element | Footprint | Visual Bounds | Pivot |
| --- | --- | --- | --- |
| Root/cliff wall | `(0,0)` to `(2,2)` | may extend through rows `0-3` | bottom edge of occupied cliff cells |
| Amber lamp | tile `(8,2)` | `32x96`, extends to y row `0` visually | bottom center of `(8,2)` |
| Cyan life glows | decals near `(1,1)`, `(4,3)`, `(6,2)` | free decal sprites | center point |
| Water edge | tiles `(0,4)` to `(2,6)` | ground layer plus edge decals | tile center |
| Corruption edge | tiles `(8,4)` to `(9,7)` | ground layer plus crystal/fleck decals | tile center |
| Player check | tile `(4,4)` | `64x96` current player sprite | feet at tile center/bottom |

## Asset Masters Required For This Block

### `ground_tiles_32.png`

Minimum cells:

- quiet moss ground
- soft mud-moss transition fill
- life-water base
- corruption ground base

### `edge_tiles_32.png`

Minimum cells:

- moss to stone edge
- moss to water bank
- moss to corruption edge
- cliff/root top edge

### `props_32_width.png`

Minimum cells/sprites:

- `32x64` or `32x96` root/cliff wall segment
- `32x96` amber lamp or small life device
- optional small root/stump post, `32x64`

### `decals.png`

Minimum sprites:

- moss clump
- yellow-green leaf flecks
- cyan life mote
- purple corruption crystal/fleck
- local shadow patch

## Acceptance Criteria

- Native files are authored for final pixel size.
- The layout remains square-grid RPG, not 45-degree isometric or diamond-grid.
- The block reads as part of the World Tree recovery world, not generic fantasy ground.
- The palette stays in dark moss, warm wood/stone, cyan life glow, amber warmth, and localized purple corruption.
- Every formal asset has refined hand-painted pixel quality.
- The assembled preview uses the asset masters; it is not the source for the assets.
