# WorldTree Dirt Dual Grid 96

Status: `preview`, `not-final`, `current fill rejected`
Created: 2026-06-07

This folder contains the `96x96` dual-grid dirt terrain path.

## Current Files

| File | Role | Status |
| --- | --- | --- |
The rejected v1 files were archived under:

`assets/回收站/已否决/泥土地表/第一版粗糙填充`

## Scale Contract

- Base cell: `96x96 px`
- Future dual-grid atlas: `4x4` tiles, each `96x96`, total `384x384`
- Fill texture: `864x864`, equal to `tile_size * 9`
- Future edge atlas must preserve the existing 16-tile red-mask topology.

## Style Reference

Primary style reference:

`assets/concepts/world_tree_mvp_opening_area_v2.png`

The dirt should inherit its dark, damp, low-saturation forest-earth palette. It must not become bright farm soil, orange clay, beige sand, or a generic cheerful farming-game texture.

## Fill Rules

Allowed:

- fine soil grains
- subtle compacted-earth mottling
- tiny dark pores
- very sparse hairline micro-cracks

Excluded from the fill:

- stones and pebbles
- roots and wood
- leaves and grass
- footprints
- farm rows and furrows
- large cracks
- puddles
- strong directional strokes

These excluded details belong in edge art, decals, props, or gameplay-specific overlays.

## v1 Review

Strengths:

- Palette is close to the WorldTree concept direction.
- No stones, roots, grass, leaves, or props.
- The seamfixed 2x2 check has no strong hard seam.
- It can be used for the first dirt shader test.

Risks:

- Fine grains and micro-cracks are slightly denser than ideal.
- The material can read as rough compacted soil rather than very soft earth.
- Exact source motifs remain visible when repeated over a very large uninterrupted area.

Art direction update, 2026-06-08:

Rejected. The texture is too rough beside the moss fill. It reads like a noisy processed dirt bitmap rather than high-quality hand-painted pixel art. The main failures are chunky grain, harsh dark cracks, insufficiently designed pixel clusters, and a lower perceived art quality than `preview_moss_fill_864_v1_seamfixed.png`.

Current recommendation:

Do not begin the 16-tile dirt edge atlas from this fill. The next dirt attempt must be judged against the moss fill's refinement level before it becomes a candidate.

New route:

Use the accepted moss fill source as an edit/style-density mother image. Preserve its fine handcrafted pixel scale and calm distribution while changing the material language from moss to damp brown soil. New ImageGen previews enter `assets/回收站/待评审/泥土地表` first.
