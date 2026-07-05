# Assets Index

This directory keeps current production-facing assets visible and moves drafts, failed attempts, and superseded routes into `回收站`.

## Current Production-Facing Assets

| Path | Purpose |
| --- | --- |
| `art/placeholder/` | Current engineering placeholder assets used by the new MVP baseline. |
| `tiles/world_tree_moss_32/` | Historical/current moss technical route; keep until the asset thread decides whether to promote or archive it. |
| `vertical_slice/treehouse_slice_v2_art/` | High-quality treehouse style target; keep until the asset thread decides its final role. |

## Archived Or Recycled Assets

| Path | Status |
| --- | --- |
| `回收站/已替代/旧概念图/concepts/` | Old concept images and prompts; no longer part of the current runtime MVP baseline. |
| `回收站/已替代/旧角色比例资产/player_sapling_v2_map_readable/` | Old player scale experiments and identity references; current player production target is `32x64 px`. |
| `回收站/已替代/历史验证包/validation/` | Historical art validation packages, door tests, translator drafts, root garden drafts, and old 10x8 experiments. |

## Cleanup Policy

- Keep current scene assets and approved source art in normal asset folders.
- Move failed generations, previews, debug overlays, mixed-size crops, and superseded attempts to `回收站`.
- Use Chinese category folders inside `回收站`; filenames may remain English.
- Do not delete archived assets during normal cleanup; move them into `待评审`, `已否决`, or `已替代`.
- New production terrain assets must declare their target cell size before creation.
- Do not downscale large paintings into final `32px` cells.
- Treat `32x32` as the base ground cell, not a universal sprite limit.
- The player standing sprite target is `32x64 px`: one cell wide, two cells tall, bottom-center pivot/y-sort origin.

## Preview Asset Naming

- Every non-final deliverable asset copied into the project should start with `preview_`.
- Use `preview_` for ImageGen drafts, review images, temporary placeholders, source crops, not-final candidates, and generated files awaiting cleanup or validation.
- Final production assets should not use the `preview_` prefix. Promote a file to final only by saving a separate reviewed file with a production name and an accompanying README/manifest entry.
