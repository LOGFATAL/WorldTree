# World Tree 10x8 Art Validation Block Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build one native `320x256` World Tree art validation block that tests whether the current 32px-grid RPG scene direction can approach the approved concept art quality.

**Architecture:** Keep the validation block as a contained art package under `assets/validation/world_tree_10x8_orthographic_art_pass_v1/`. Produce native-size PNGs from explicit 32px-grid layer decisions, with no large-image downscale and no direct image-generation scene output. Treat the result as an art-quality validation crop, not as production TileSet content. Code may assist with validation, nearest previews, masks, and player compositing, but code-generated placeholder art is not acceptable as a formal candidate.

**Tech Stack:** PNG assets, Python/Pillow for deterministic native-canvas construction and verification, Markdown notes for layer and acceptance decisions.

---

## File Structure

- Modify or create under `assets/validation/world_tree_10x8_orthographic_art_pass_v1/` only.
- Create `art_pass_target_320x256_v2.png` as the new native art validation block.
- Create `art_pass_target_4x_v2.png` as nearest-neighbor preview.
- Create `art_pass_target_with_player_320x256_v2.png` and `art_pass_target_with_player_4x_v2.png` for scale review.
- Create `art_pass_layer_notes_v2.md` to record layer decisions, rough areas, and rejection checks.
- Create helper scripts only for validation, preview scaling, and player compositing. Do not use deterministic code primitives as the primary art-production method for a formal candidate.
- Do not overwrite existing `art_pass_target_320x256.png` until the v2 pass is reviewed.
- Do not move existing failed target yet; mark it as failed reference in notes first.

## Task 1: Lock Acceptance And Existing Inputs

**Files:**
- Read: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/ART_PASS_EXECUTION.md`
- Read: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/paintover_base_layout_320x256.png`
- Read: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/palette_and_material_refs/world_tree_art_pass_palette.json`
- Read: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/reference_crops/`

- [ ] **Step 1: Confirm scope**

Record that the only target is `10x8 tile = 320x256 px`, not a full map, not a full TileSet, and not a generated concept image.

- [ ] **Step 2: Confirm disallowed paths**

Reject direct image generation of a complete scene, high-resolution scene downscaling, random procedural noise fields, and full-TileSet-first work.

- [ ] **Step 3: Confirm visual ingredients**

The validation block must include quiet moss/grass ground, stone/mud transition, one vertical root/cliff wall, one 32px-footprint light/device, cyan life glows, localized purple corruption, and player scale check.

## Task 2: Build Native High-Quality Art Pass

**Files:**
- Create: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_target_320x256_v3.png`
- Create: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_target_4x_v3.png`

- [ ] **Step 1: Establish canvas**

Use a native `320x256` RGBA canvas and draw directly at that size. Never draw larger and resize down.

- [ ] **Step 2: Draw large zones first as native pixel painting**

Paint broad dark olive moss ground, old stone path, mud transition patches, bottom-left water, bottom-right purple corruption, left/top root-cliff mass, and right raised bank.

- [ ] **Step 3: Add controlled hand-painted material clusters**

Add hand-placed pixel clusters only where they support composition: stone cracks and chips on path, moss at joints and edges, bark highlights and undercuts on root/cliff wall, cyan glow points, amber lamp light, and purple corruption highlights.

- [ ] **Step 4: Preserve quiet readable walk space**

Keep the central player route lower-density than the borders and set pieces.

- [ ] **Step 5: Export nearest preview**

Generate `art_pass_target_4x_v3.png` using nearest-neighbor scaling only.

- [ ] **Step 6: Quality gate**

Reject the pass if it reads as technical blockout, code-composed placeholder art, flat colored boxes, random procedural texture, or low-detail tiles. Size correctness is insufficient.

## Task 3: Add Player Scale Review

**Files:**
- Read: `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_64x96.png`
- Create: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_target_with_player_320x256_v3.png`
- Create: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_target_with_player_4x_v3.png`

- [ ] **Step 1: Composite current player sprite**

Place the `64x96` player sprite with its feet on a valid square-grid walkable position near the center/lower stone route.

- [ ] **Step 2: Check scale**

Verify that the player reads as a character standing on square-grid RPG terrain, not as an isometric unit and not as an oversized concept illustration.

- [ ] **Step 3: Export nearest preview**

Generate the 4x preview with nearest-neighbor scaling only.

## Task 4: Write Layer Notes And Self-Check

**Files:**
- Create: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_layer_notes_v3.md`

- [ ] **Step 1: Record layer decisions**

Write what changed in ground, stone/mud, vertical terrain, props/lights, water, corruption, and player scale.

- [ ] **Step 2: Record non-negotiable checks**

Answer: exact `320x256`, no large-image downscale, orthographic square-grid view, closer to concept crops than flat layout, clustered detail, quiet areas retained, footprint/pivot readable, playable crop rather than wallpaper.

- [ ] **Step 3: Record rough areas**

Name what remains rough so the pass is treated as a validation block rather than final production art.

## Task 5: Verify Outputs

**Files:**
- Verify: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_target_320x256_v3.png`
- Verify: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_target_4x_v3.png`
- Verify: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_target_with_player_320x256_v3.png`
- Verify: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_target_with_player_4x_v3.png`
- Verify: `assets/validation/world_tree_10x8_orthographic_art_pass_v1/art_pass_layer_notes_v3.md`

- [ ] **Step 1: Run dimension verification**

Run:

```powershell
& 'C:\Users\LOGFATAL\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' -c "from PIL import Image; from pathlib import Path; base=Path('assets/validation/world_tree_10x8_orthographic_art_pass_v1'); files=['art_pass_target_320x256_v3.png','art_pass_target_4x_v3.png','art_pass_target_with_player_320x256_v3.png','art_pass_target_with_player_4x_v3.png']; [print(f, Image.open(base/f).size) for f in files]"
```

Expected:

```text
art_pass_target_320x256_v3.png (320, 256)
art_pass_target_4x_v3.png (1280, 1024)
art_pass_target_with_player_320x256_v3.png (320, 256)
art_pass_target_with_player_4x_v3.png (1280, 1024)
```

- [ ] **Step 2: Visually inspect previews**

Open or view `art_pass_target_4x_v3.png` and `art_pass_target_with_player_4x_v3.png`. Reject the pass if it reads as a flat blockout, random procedural noise, isometric/diamond view, compressed concept image, or low-quality non-hand-painted placeholder.

- [ ] **Step 3: Report next target**

If accepted for this iteration, the next target is a user review of the validation block. If rejected, the next target is a narrowed repaint pass on the failed layer only.

---

## Self-Review

- Spec coverage: The plan covers canvas size, view, disallowed methods, visual ingredients, player scale, notes, and verification.
- Placeholder scan: No TBD/TODO placeholders.
- Type consistency: Paths and filenames use `_v2` consistently and keep the existing failed target untouched.
