# World Tree Layered Style Validation V2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a native-size layered validation package that tests whether the World Tree concept-art quality can be carried by `32px` terrain plus larger modules, decals, and light layers.

**Architecture:** The validation package is a non-runtime art/tech-art workbench. It keeps the `10x8 / 320x256` orthographic layout but separates visual responsibility into terrain base, transition edges, tall modules, decals, and light so the base tile is not forced to carry all detail.

**Tech Stack:** Godot 4 asset conventions, PNG reference/preview files, Markdown specs, Python/Pillow for deterministic mask and preview generation.

---

### Task 1: Create V2 Package

**Files:**
- Create: `assets/validation/world_tree_10x8_layered_style_v2/README.md`
- Create: `assets/validation/world_tree_10x8_layered_style_v2/STYLE_CAPACITY_DECISION.md`
- Create: `tools/create_layered_style_validation_v2.py`

- [ ] **Step 1: Create the package README**

Document the goal, non-negotiable art rules, layer stack, accepted outputs, and rejection gates.

- [ ] **Step 2: Create the style-capacity decision document**

Define when to keep `32px` base tiles and when to switch to `48px` or `64px` production units.

- [ ] **Step 3: Create the deterministic preview generator**

Generate only masks, footprints, neutral layer previews, and scale comparison sheets. Do not generate final hand-painted art.

### Task 2: Generate Validation Files

**Files:**
- Create: `assets/validation/world_tree_10x8_layered_style_v2/*.png`
- Create: `assets/validation/world_tree_10x8_layered_style_v2/masks/*.png`
- Create: `assets/validation/world_tree_10x8_layered_style_v2/modules/*.png`
- Create: `assets/validation/world_tree_10x8_layered_style_v2/manifest.json`

- [ ] **Step 1: Run the generator**

Run: `python tools/create_layered_style_validation_v2.py`

- [ ] **Step 2: Verify dimensions**

Check that `320x256` previews, `32x32` terrain cells, and tall module footprints are exact.

- [ ] **Step 3: Inspect the visual preview**

Reject anything that pretends to be final hand-painted art. The preview should be a production map for where art quality must live.

### Task 3: Record Result

**Files:**
- Modify: `WORLD_TREE_TILE_SCALE_SPEC.md`
- Modify: `assets/validation/world_tree_10x8_layered_style_v2/README.md`

- [ ] **Step 1: Add the v2 validation package to the scale spec**

State that this package is the current art-direction validation route.

- [ ] **Step 2: Record next decision**

If the layered route cannot meet the concept-art bar, switch evaluation to `48px` or `64px` visual units while preserving a practical camera view.
