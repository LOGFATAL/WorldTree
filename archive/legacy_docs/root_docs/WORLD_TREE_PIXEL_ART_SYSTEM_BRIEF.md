# World Tree Pixel Art System Brief

This document summarizes the art-direction conclusions from the current thread so a new thread can continue from a clean start.

## Core Goal

Build a controllable pixel-art map system that can recreate the original World Tree village concept scene through game assets: tiles, edge tiles, props, large scene pieces, and restrained lighting accents.

The target is not "more detailed tiles." The target is a unified pixel-art language where characters, terrain, props, lighting, and large structures all obey the same rules of scale, palette, density, and visual hierarchy.

Scale update, 2026-06-08:

- Current production cell: `32x32 px`.
- Current logical viewport: `2048x1024 px`, pending camera/framing revalidation.
- Current player standing sprite target: `32x64 px`; one cell wide and two cells tall.
- Older `96px` notes in this brief are now historical design context unless explicitly updated.

Primary reference image:

`C:\Users\LOGFATAL\Desktop\新建文件夹\ig_0258b17c56fee09e016a180fca3f8881919383299f786eb92b.png`

Current project root:

`C:\Users\LOGFATAL\Documents\WorldTree`

Useful existing references:

- `assets/grass_dual_grid_v5_edge_refined/grass_texture_512.png`
- `assets/mud_dual_grid_v1_under_grass/mud_texture_512.png`
- `assets/characters/world_tree_sapling_harmonized_80x128.png`
- `assets/concepts/sapling_spirit_world_tree_fusion_small_lantern_candidate.png`

## Key Diagnosis

The current grass and mud tiles are too detailed and too material-like. They look attractive as standalone textures, but they create a noisy full-screen surface that fights the character and future props.

The main problem is not just the character. The whole scene currently lacks a unified game-art grammar:

- Terrain has too much high-frequency detail.
- Grass, mud, and character occupy similar dark brown/olive color ranges.
- The character and terrain have different detail density and rendering language.
- Edges between terrain types are fuzzy/noisy instead of shaped and readable.
- The scene is built from textures first, not from large readable shapes first.

## Why The Original Concept Works

The original World Tree concept image does have a unified pixel-art grammar.

It works because:

- Large shapes come first: World Tree trunk, roots, platforms, stone paths, water channels, cliffs, stairs, bridges.
- Terrain is subordinate. Ground texture supports the scene but does not become the focal point.
- Details appear in clusters, not evenly across the whole image.
- Color has function:
  - warm gray/yellow stone for paths and order
  - deep brown for tree, roots, and earth
  - olive green for moss and overgrowth
  - cyan/blue for life energy and water
  - amber for lamps and warmth
  - purple for corruption
- The strongest visual accents are limited to focal elements: cyan life glow, amber lanterns, purple corruption.
- Large custom scene pieces carry the identity. The scene cannot be recreated with only grass and mud tiles.

## Pixel-Art Grammar To Follow

### 1. Big Shapes Before Texture

Always design the map as large readable areas before adding small details.

Block out:

- stone path
- platform levels
- grass/moss zones
- mud/earth zones
- water/life-stream zones
- corrupted purple zones
- cliff/platform edges
- World Tree trunk and root footprint

Do not add grass blades, pebbles, flowers, roots, or glow particles during blockout.

### 2. Visual Hierarchy

Recommended hierarchy:

1. Major structures: World Tree, roots, platforms, paths, water channels.
2. Character and interactable props.
3. Edge details: moss along stone, grass on borders, roots near cliffs.
4. Ground texture.

Ground texture should never be the noisiest or most contrast-heavy part of the screen.

### 3. Controlled Detail Density

Use density rules:

- Base terrain: 15-25% detail density.
- Edges, corners, and object bases: 45-65% detail density.
- Focal points: 70-85% detail density.
- Walkable player area: cleaner than surrounding decorative areas.

Current grass/mud are closer to 70-80% everywhere, which is why the scene feels busy and stiff.

### 4. Clustered Detail, Not Uniform Noise

Grass tufts, flowers, pebbles, moss, leaf litter, and roots should be clustered around:

- path edges
- cliff edges
- tree roots
- fence posts
- props
- water borders
- building bases

Avoid evenly distributing tiny detail across the whole tile.

### 5. Palette Roles

Assign clear jobs to colors:

- Mud/earth: dark support layer, low contrast.
- Grass/moss: muted olive/yellow-green, not neon and not overly speckled.
- Stone path: warm gray/yellow, visually stabilizing.
- Tree bark/root: warmer and slightly clearer than mud so roots read separately.
- Cyan: life energy only, small and controlled.
- Amber: lamps only, small warm accents.
- Purple: corruption only, localized and high identity.

Avoid letting grass, mud, tree bark, and character all collapse into the same dark olive-brown range.

### 6. Pixel Cluster Scale

All assets should use compatible cluster sizes.

Avoid mixing:

- high-resolution concept-art texture clusters
- tiny material noise
- large readable game-sprite blocks

The style should feel like game pixel art, not a downscaled illustration or photo-like texture.

### 7. Edges Matter More Than Fill Textures

Terrain boundaries should be designed with dedicated edge tiles.

Grass-mud, grass-stone, stone-mud, water-ground, corruption-ground, cliff-platform edges all need shaped transition tiles.

Do not rely on random noisy texture to create transitions.

## Controllable Map Art System

The correct system is:

Low-noise base tiles + shaped edge tiles + decorative props + large custom scene pieces + restrained light accents.

## ImageGen Asset Control Rules

All non-final deliverable assets stored in the project must use the `preview_` filename prefix. This includes generated drafts, review images, temporary placeholders, source crops, and candidates that have not passed final art and Godot integration review. Final production assets are saved separately without the `preview_` prefix only after approval.

For small props, use a large clean source canvas with the object centered and surrounded by generous empty margin. A small prop means any asset visibly smaller than the approved player sprite, such as lanterns, bottles, seeds, flowers, tools, small resource drops, and single-cell interactables.

Small prop prompts should include:

```text
Single small object only, centered on a large clean canvas, generous empty white or chroma-key margin around it, no crop, no touching canvas edges, no scene background, no ground plane, no cast shadow unless explicitly requested.
```

The generated source should be treated as extraction material, not final art. Trim by bbox, clean alpha, define pivot and footprint, then review at native scale in Godot.

### Required Asset Categories

#### Base Terrain Tiles

- dark mud
- mossy grass
- warm stone path
- life-water / blue stream
- corrupted purple ground

These should be quiet and repeatable.

#### Edge / Transition Tiles

- grass to mud
- grass to stone path
- mud to stone path
- grass to water
- stone to water
- corruption to normal ground
- platform top to cliff side
- cliff side to water/mud

These define the map readability.

#### Decoration Props

- small grass clumps
- moss patches
- flower clusters
- leaf litter
- roots
- pebbles
- cyan life motes
- amber lanterns
- fences
- posts
- benches
- wells / fountains
- crates / shrine objects

These should be placed manually or procedurally with density rules.

Do not bake all of this into base terrain.

#### Large Scene Pieces

These are mandatory for recreating the original concept:

- World Tree trunk: large custom set piece, not tile-only.
- Large root modules: several curved/root bridge pieces.
- Root-wall/platform modules.
- Stairs.
- Bridges.
- Fence segments.
- Tree houses / pavilions.
- Doorways embedded in roots.
- Waterfall/stream pieces.
- Purple corruption clusters.

The identity of the concept comes mostly from these large pieces, not from grass texture.

## Recommended Production Order

1. Create a blockout map using flat colors only.
2. Establish a master palette and value hierarchy.
3. Make quiet base terrain tiles.
4. Make transition/edge tiles.
5. Build a small test map with paths, grass, mud, and one water area.
6. Add props as separate objects, not baked into base tiles.
7. Add large root/platform/tree modules.
8. Add cyan/amber/purple accents last.
9. Test with character in Godot at native scale.
10. Iterate by reducing noise before adding more detail.

## Specific Changes To Current Grass/Mud Direction

Grass:

- Reduce tiny flower/speckle density by 50-70%.
- Make base grass a larger dark olive-green field.
- Move most tall grass and flowers into separate prop/decal tiles.
- Keep only a few low-contrast texture marks in the base tile.
- Use brighter yellow-green only in small clusters.

Mud:

- Reduce pebble/root density by 50-70%.
- Lower contrast of small stones and roots.
- Make mud a quieter dark support texture.
- Keep occasional larger cracks or roots as separate decoration.

Grass-Mud Edge:

- Rebuild as shaped edge tiles.
- Use clear silhouette first, then a few grass tips.
- Avoid fuzzy noise-mask borders.

## Character Integration Notes

The sapling character should be treated as a game sprite, not a concept illustration.

Rules:

- Transparent background.
- No baked contact shadow; shadow can be implemented later in code.
- Use native game size, not a scaled-down concept image.
- Reduce internal bark line detail.
- Keep cyan glow small and controlled.
- Keep amber lantern very small.
- Use deep brown/green-brown outline, not pure black.
- Use tree bark colors that are slightly warmer/clearer than mud.
- Make the character readable through silhouette and accent placement, not high-frequency texture.

Current identity reference:

`assets/characters/player_sapling_v2_map_readable/player_sapling_v2_64x96.png`

Current temporary native-size prototype placeholder:

`assets/characters/player_sapling_v2_map_readable/preview_player_sapling_v2_96x160_temp_nearest.png`

Current production player target:

`32x64 px`

The final player sprite should be hand-authored or properly generated as a true `32x64` game sprite. Do not promote a downscaled `64x96` or `96x160` file as final art. Use those older files only for identity, silhouette, and palette reference.

Player baseline:

- Frame canvas: `32x64 px`.
- Visual height: two `32px` cells.
- Pivot / y-sort origin: bottom-center, around `(16,64)`.
- Movement collision: small foot-area shape inside the bottom `32x32` cell, tuned in Godot.

## Godot Import / Display Rules

For pixel art consistency:

- Texture filtering: Nearest.
- Disable mipmaps unless there is a specific reason.
- Use integer scaling where possible.
- Keep tile and character assets at intentional native sizes.
- Do not rely on arbitrary scaling in scene to fix art mismatch.
- Keep shadows, outlines, and glow as consistent systems, not one-off baked artifacts.

## What The New Thread Should Do First

The next thread should not start by generating another high-detail grass texture.

It should start by creating a small controlled test scene:

- 32px cell grid.
- Flat blockout first.
- Low-noise grass tile.
- Low-noise mud tile.
- One stone path tile set.
- Grass-mud and grass-stone edge tiles.
- A few separate grass/moss prop clusters.
- The `32x64` sapling character placed on top for scale.

The success criterion is not standalone tile beauty. The success criterion is that the map reads clearly and the character feels naturally embedded.

## New Thread Starter Prompt

Use this prompt to start the next thread:

```text
We are building a dark fantasy World Tree pixel RPG in Godot. The goal is to recreate the mood of this original concept image:

C:\Users\LOGFATAL\Desktop\新建文件夹\ig_0258b17c56fee09e016a180fca3f8881919383299f786eb92b.png

Important art-direction conclusion from the previous thread:
The current grass and mud tiles are too detailed and material-like. They look good alone but create noisy, stiff, inconsistent maps. We need a unified pixel-art grammar and a controllable map art system.

Core rules:
- Big shapes before texture.
- Low-noise base terrain.
- Details in clusters, not uniform noise.
- Dedicated edge/transition tiles are more important than fancy fill textures.
- Props should be separate from base tiles.
- Large custom scene pieces are required: World Tree trunk, root modules, platforms, stairs, bridges, fences, water pieces, corruption clusters.
- Palette roles must be clear: mud dark support, grass muted olive, stone warm stabilizer, tree bark warmer than mud, cyan for life glow, amber for lamps, purple for corruption.
- Character sprites should be transparent, native-size, low-detail, no baked contact shadow.

Please continue by building the first controlled test map art system, not by making another detailed texture. Start with:
1. A blockout plan.
2. A master palette/value hierarchy.
3. Low-noise base grass and mud tile specs.
4. Grass-mud and grass-stone edge tile specs.
5. A minimal asset list for the first Godot test scene.
6. Then create or modify the actual assets in the workspace.

Project root:
C:\Users\LOGFATAL\Documents\WorldTree

Existing references:
assets/grass_dual_grid_v5_edge_refined/grass_texture_512.png
assets/mud_dual_grid_v1_under_grass/mud_texture_512.png
assets/characters/player_sapling_v2_map_readable/player_sapling_v2_64x96.png

Note: the player production target is now `32x64 px`. `player_sapling_v2_64x96.png` is only an identity/style reference, and the temporary `96x160` file is only a historical comparison.
```
