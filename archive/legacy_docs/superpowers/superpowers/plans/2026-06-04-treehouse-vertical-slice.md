# Treehouse Vertical Slice Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a small Godot playable treehouse-door slice that validates TileMap-based scenery, player scale, collision, camera framing, and reduced terrain noise.

**Architecture:** Keep the existing concept-map prototype intact. Add a separate `treehouse_slice` scene using a generated low-noise 32 px tile atlas, runtime-created `TileMapLayer` nodes, simple prop/set-piece sprites, and explicit collision rectangles. Reuse the current player controller and v2 sapling sprite.

**Tech Stack:** Godot 4.6, GDScript, TileMapLayer, Sprite2D, StaticBody2D collision, Python/Pillow for temporary atlas and preview generation.

---

### Task 1: Slice Assets

**Files:**
- Create: `assets/vertical_slice/treehouse_slice_v1/treehouse_slice_tiles_32.png`
- Create: `assets/vertical_slice/treehouse_slice_v1/treehouse_slice_props.png`
- Create: `assets/vertical_slice/treehouse_slice_v1/treehouse_slice_preview.png`
- Create: `assets/vertical_slice/treehouse_slice_v1/README.md`

- [ ] Generate a quiet 32 px atlas with moss, mud, stone path, edge accents, water glow, and low-density decoration tiles.
- [ ] Generate a small prop sheet with a treehouse module, short fence pieces, lantern, stump, and root/decal pieces.
- [ ] Generate a static preview image of the intended 12x10 slice composition.
- [ ] Document tile coordinates and prop roles.

### Task 2: Godot Scene

**Files:**
- Create: `scenes/treehouse_slice.tscn`
- Create: `scripts/treehouse_slice.gd`
- Modify: `scripts/player_controller.gd`

- [ ] Create a new scene root with script `treehouse_slice.gd`.
- [ ] Runtime-create base, path, decoration, and prop layers using `TileMapLayer` where available.
- [ ] Spawn the current `Player` node with the v2 sapling sprite.
- [ ] Add explicit collision bodies for treehouse, fence, roots, and water/edge blockers.
- [ ] Add a `Camera2D` following the player so the screen shows only part of the map.
- [ ] Adjust player shadow/visual offset so the feet sit on the origin.

### Task 3: Verification

**Files:**
- Read: `scenes/treehouse_slice.tscn`
- Read: `scripts/treehouse_slice.gd`
- Read: `scripts/player_controller.gd`

- [ ] Verify the atlas and sprite files exist and have expected dimensions.
- [ ] Verify scene references point to project-local assets.
- [ ] Verify the old `mvp_blockout.tscn` still exists and remains usable.
- [ ] If Godot CLI is unavailable, document that runtime verification must be done by opening `res://scenes/treehouse_slice.tscn`.
