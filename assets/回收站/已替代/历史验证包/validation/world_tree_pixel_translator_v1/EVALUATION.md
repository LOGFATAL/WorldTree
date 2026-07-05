# World Tree Pixel Translator V1 Evaluation

Status: **experimental / translated draft / not final art**.

This workbench tests whether an AI/image-model source can be translated into a project-scale pixel draft with code-assisted cleanup. It does not generate new art, does not draw a candidate from scratch, and does not accept ordinary downscaling as production art.

## Input

- Source:
  `assets/validation/world_tree_door_asset_workbench_v1/world_tree_treehouse_door_96x160_model_source_v1.png`
- Source size: `971x1619`
- Target test size: `96x160`
- Scale validation player:
  `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_64x96.png`
- Logic grid: `32x32`

## Tool

- Script:
  `tools/world_tree_pixel_translator.py`
- Local runtime:
  bundled Python + Pillow + numpy
- No network install was used.
- No `image_gen` call was made.

Run:

```powershell
& 'C:\Users\LOGFATAL\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' 'C:\Users\LOGFATAL\Documents\New project 2\tools\world_tree_pixel_translator.py'
```

## Outputs

- `ordinary_resize_nearest_96x160_baseline.png`
- `ordinary_resize_lanczos_96x160_baseline.png`
- `foreground_mask_preview_experimental.png`
- `world_tree_door_96x160_translated_draft_experimental_not_final.png`
- `world_tree_door_96x160_translated_draft_on_checker.png`
- `world_tree_door_96x160_translated_draft_4x_nearest_preview.png`
- `translator_comparison_sheet.png`
- `translated_draft_player_grid_scale_validation.png`
- `translator_stats.json`

All translated outputs are experimental drafts only.

## Method

The V1 script uses a narrow, object-specific translation path:

1. Detect the near-white source background and build a foreground mask.
2. Fit the masked subject to a `96x160` transparent canvas.
3. Resize with edge-aware intent: `LANCZOS` sampling followed by a light sharpen.
4. Quantize to `48` colors.
5. Replace a small number of isolated one-pixel color fragments with local dominant neighbor colors.
6. Generate nearest-scale previews and a `64x96` player / `32x32` grid validation sheet.

This is closer to a cleanup/transcoding pass than to final pixel art.

## Baseline Comparison

普通 `nearest` 缩放保留了大图的硬采样块和白底，边缘断裂明显，颜色数量仍有 `5290` 种。它比柔性缩放更像“像素”，但不是干净像素资产。

普通 `lanczos` 缩放保留了更顺的形体，但边缘和木纹变软，颜色数量仍有 `5169` 种。它正好落入本项目禁止的“糊边、脏噪声、大图压小图”问题。

V1 translated draft 压到 `48` 色，并移除了白底，透明 bbox 为 `[6, 1, 90, 159]`。从验证图看，它比两个普通缩放基线更适合当作 native redraw 的初稿参考：形体、门洞、根框和门板关系仍然可读。

## Quality Verdict

结论：**有实质改善，但不能作为最终门资产。**

改善点：

- 白底被基本移除，能放到 checker/grid 上检查。
- 色数降到可管理范围，远好于五千色级别的普通缩放。
- `4x nearest` 预览下，整体门形、根框、门板、门槛仍然可读。
- 和 `64x96` 玩家放在一起时，`96x160` 的比例判断依然成立。

失败点：

- 木纹和根部细节仍然是从大图压缩来的，不是人类选择过的像素簇。
- 门把手、合页、竖向木板线条有粘连和噪点，需要美术重画。
- 轮廓边缘仍有少量碎片，不能直接作为 Godot runtime cutout。
- 源图本身偏正面 icon，需要在 native pass 里继续适配正交俯视 RPG facade。

## Asset-Type Feasibility

门：**可行，限于 translated draft / redraw guide。**  
门这种孤立、轮廓强、目标尺寸较大的物件最适合该路线。它可以省去第一轮裁切、透明背景和比例验证时间，但 final pass 必须由 AI 再生成 native source 或人类像素美术重画。

小物件：**中等可行。**  
简单瓶子、工具、蘑菇、符文石这类轮廓清楚的小物件可能受益更大，因为细节负担少。但到 `16x16` 或 `32x32` 时，算法保留的细节多数会变成噪点，仍需要人工删减。

平台/台阶/可行走模块：**低到中等可行。**  
算法可以帮忙提取主色、边缘 mask、预览比例，但平台资产需要明确可走面、接触阴影、tile adjacency 和碰撞边界。这些不是缩放/量化能自动判断的。

树屋大模块：**不适合作为直接转译目标。**  
大模块的问题不是单张图变小，而是层级、遮挡、入口、y-sort、collision、可读性和模块切分。Pixel Translator 最多用于局部部件裁切或 palette/reference extraction，不能替代树屋 native 模块设计。

## What Still Needs Art Judgment

- 哪些细节应该保留，哪些必须删除。
- 根框、门洞、门板、门槛在 `96x160` 内的最终像素簇组织。
- 门的俯视 RPG facade 角度修正。
- 可用入口宽度、碰撞框、pivot、y-sort origin。
- 与树屋墙体、台阶、地面阴影的接触关系。
- 最终 palette 是否符合 World Tree 已批准素材。

## Recommendation

值得继续小规模投入，但不要把它升级成“自动出最终资产”的 pipeline。

建议定位：

- **Yes:** AI source cleanup assistant, crop/mask/preview tool, native redraw guide generator.
- **No:** production asset generator, final pixel-art converter, Godot import source.

下一步如果继续，只做一个窄改进：加入项目 palette 约束和多档量化对照，例如 `32/48/64` 色并排，而不是扩展到整套资产系统。
