# World Tree Moss Fill V1 Mask Coherence Review

Reviewed: 2026-06-05

## Validation Files

- Native crop, no scaling: `world_tree_moss_fill_model_source_v1_crop512_center_clean.png`
- Existing 4x4 mask fill preview: `world_tree_moss_fill_model_source_v1_mask_fill_preview_128.png`
- Existing 4x4 mask edge diagnostic: `world_tree_moss_fill_model_source_v1_mask_fill_edge_diagnostic_128.png`
- 4x review sheet: `world_tree_moss_fill_model_source_v1_mask_coexistence_sheet.png`
- 16x16 map-area mask preview: `world_tree_moss_fill_model_source_v1_512_map_mask_preview.png`
- 16x16 map-area edge diagnostic: `world_tree_moss_fill_model_source_v1_512_map_edge_diagnostic.png`
- 16x16 review sheet: `world_tree_moss_fill_model_source_v1_512_map_coexistence_sheet.png`

## Question Tested

Can a larger `512x512` moss fill material coexist visually with `32px` terrain masks and edges without creating a high-detail/low-detail split?

## Result

Structurally yes.

The test shows that a `512x512` world-space fill does not inherently clash with `32px` mask logic when:

- the fill is sampled at native pixel density,
- the mask only controls shape,
- a small internal dark edge or contact layer is added,
- the terrain grid is not forcing the fill to restart per tile.

## V1 Problems

The current V1 source should not be accepted as final fill art.

- The base moss contains a visible checker/noise texture.
- Several leaf-ring motifs repeat too clearly.
- Some props are too large or too focal for a quiet walking-surface fill.
- The bottom of the original generated image has artifact bands.
- The color count and softness confirm this is not native final pixel art.

These are source-art problems, not proof that the `512 fill + 32px mask` production route is invalid.

## Art Direction Verdict

Keep the route. Reject V1 as final runtime art.

The next generation should preserve the dark World Tree mood but enforce:

- no checkerboard texture,
- fewer and smaller repeated leaf-ring motifs,
- quieter walking-surface density,
- fewer purple flecks,
- fewer long sticks/root threads,
- no edge artifact band,
- more irregular moss massing,
- crisp pixel clusters without noisy micro-patterns.

## Next Step

Generate V2 using the same route with stricter negative constraints. Then repeat the same mask-coherence preview before any Godot integration.
