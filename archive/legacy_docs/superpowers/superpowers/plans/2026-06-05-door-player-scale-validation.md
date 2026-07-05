# Door Player Scale Validation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Produce a non-production validation package that determines the correct native door size beside the current `64x96` player on a `32px` logical grid.

**Architecture:** Use the existing `1122x1402` treehouse concept only as a no-scaling measurement/reference source. Generate diagnostic crops and comparison sheets with Pillow, then validate file dimensions and required documentation with a small Python checker. No concept crop becomes a runtime asset.

**Tech Stack:** Python, Pillow, Markdown, existing PNG references.

---

### Task 1: Validation Contract

**Files:**
- Create: `tools/validate_door_player_scale.py`
- Test: `tools/validate_door_player_scale.py`

- [ ] **Step 1: Write the failing checker**

The checker must require:

- `assets/validation/world_tree_door_player_scale_v1/door_reference_native_crop.png`
- `assets/validation/world_tree_door_player_scale_v1/door_player_scale_comparison.png`
- `assets/validation/world_tree_door_player_scale_v1/door_player_scale_ingame_preview.png`
- `assets/validation/world_tree_door_player_scale_v1/README.md`

It must verify the player source remains `64x96`, the comparison image is `1024x576`, and the README declares that all extracted concept imagery is reference-only.

- [ ] **Step 2: Run the checker**

Run:

```powershell
& 'C:\Users\LOGFATAL\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' 'C:\Users\LOGFATAL\Documents\New project 2\tools\validate_door_player_scale.py'
```

Expected: fail because the validation package does not exist.

### Task 2: Native Reference Extraction

**Files:**
- Create: `assets/validation/world_tree_door_player_scale_v1/door_reference_native_crop.png`
- Create: `assets/validation/world_tree_door_player_scale_v1/door_context_native_crop.png`

- [ ] **Step 1: Measure the concept door**

Use:

`assets/vertical_slice/treehouse_slice_v2_art/treehouse_vertical_slice_art_target_v2.png`

Record:

- door leaf bounds
- complete door/frame bounds
- threshold/floor contact line
- nearby platform depth

- [ ] **Step 2: Extract crops without scaling**

The door crop and context crop must be pixel-for-pixel crops from the source. Do not resize them or treat them as production assets.

### Task 3: Scale Comparison

**Files:**
- Create: `assets/validation/world_tree_door_player_scale_v1/door_player_scale_comparison.png`
- Create: `assets/validation/world_tree_door_player_scale_v1/door_player_scale_ingame_preview.png`

- [ ] **Step 1: Build a `1024x576` comparison**

Show:

- current `64x96` player
- measured native concept door
- candidate envelopes `64x128`, `80x144`, and `96x160`
- `32px` logical grid
- footprint, doorway opening, and contact line labels

- [ ] **Step 2: Build an in-game scale preview**

Place the current player beside the native no-scaling door/context crop on a `32px` grid. Mark the crop as reference-only.

### Task 4: Review And Verification

**Files:**
- Create: `assets/validation/world_tree_door_player_scale_v1/README.md`
- Modify: `WORLD_TREE_THREAD_HANDOFF.md`

- [ ] **Step 1: Write the scale verdict**

Record:

- measured door dimensions
- recommended production door envelope
- player-to-door ratio
- logical footprint
- why the concept crop cannot be used as production art

- [ ] **Step 2: Run verification**

Run the checker and Python syntax compilation. Expected:

```text
door/player scale validation checks passed
```

- [ ] **Step 3: Update handoff**

Set the next task to producing one native door asset at the chosen dimensions, after user review of the scale sheet.
