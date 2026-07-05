# WorldTree-资产 进度文档

线程身份：独立美术总监 / 像素美术 / 技术美术  
接管日期：2026-06-07  
项目根目录：`C:/Users/LOGFATAL/Documents/WorldTree`  
旧项目来源：`C:/Users/LOGFATAL/Documents/New project 2`

## 线程职责

本线程负责 WorldTree 的整体视觉风格、资产规格、生成路线、验收标准与美术风险控制。工作重点不是单纯生成图片，而是判断资产是否适合游戏、是否符合 Godot 4.6、32px 逻辑网格、当前角色尺度和 MVP 地图结构。

当前不主动生成图片；只有在用户或总控线程明确要求时，才进入 ImageGen 或资产制作流程。

## 已继承文档

- `MIGRATION_FROM_OLD_PROJECT.md`
- `WORLD_TREE_PROJECT_PROGRESS_SUMMARY.md`
- `WORLD_TREE_PIXEL_ART_SYSTEM_BRIEF.md`
- `WORLD_TREE_TILE_SCALE_SPEC.md`
- `WORLD_TREE_PLAYER_CHARACTER_DIRECTION.md`
- `assets/README.md`
- `docs/buildings/README.md`

## 当前美术状态

- 项目已从旧目录迁移到 `C:/Users/LOGFATAL/Documents/WorldTree`。
- 当前 Godot 原型仍使用 MVP 概念底图 underlay，不是最终 TileMap。
- 美术方向已经从“单张草地瓦片质量”转向“可控分层地图资产系统”。
- 正式玩家站立帧目标已锁定为 `32x64 px`：宽 1 格，高 2 格；现有 `64x96` 和 `96x160` 文件仅作为身份、风格和历史比例参考。
- 当前 MVP 概念底图：`assets/concepts/world_tree_mvp_opening_area_v2.png`。
- 基础地表路线应以基础苔藓、transition edges、tall modules、decals、lighting 的组合验收。
- ImageGen 可作为真实资产来源，但必须保留 prompt、review、source、not-final 标注和后续提炼路线；不能让限流阻塞工程推进。

## 已锁定规则

- `32x32 px` 是基础逻辑格，不是所有美术细节上限。
- 逻辑视野：`2048x1024` 目标下约 `64x32 cells`，镜头 framing 和实际可见范围需要重新验证。
- 逻辑视口：`2048x1024 px`。
- 运行时使用整数缩放与 nearest filtering。
- 玩家站立帧目标：`32x64 px`，bottom-center pivot / y-sort origin，逻辑移动 footprint 默认从脚下 `1x1` cell 起步。
- 门、小建筑和大型模块的具体像素尺寸需要重新按 32px 网格验证。
- 所有多格资产仍必须声明 footprint、pivot、collision 和 y-sort origin。
- 地表细节密度应分层控制：基础地表安静，边缘和物体底部提高密度，焦点区域才允许最高细节。
- 色彩职责必须清楚：泥土为暗支撑，苔藓为低噪声绿色，石路为暖灰稳定结构，树皮比泥土更暖更清晰，青色用于生命能量，琥珀用于灯火，紫色用于腐化。

## ImageGen 资产记录与命名规则

- 所有非正式交付资产的文件名必须以 `preview_` 开头，表示“仅展示 / 预览，不是正式生产资产”。
- `preview_` 适用于：ImageGen 初稿、展示图、评审图、临时占位图、未清理透明边缘的源图、未通过 Godot 导入验收的候选图。
- 正式生产资产不得带 `preview_` 前缀；只有通过尺寸、透明、pivot、footprint、碰撞、Godot 显示和风格验收后，才能另存为无 `preview_` 前缀的 final 文件。
- 非正式文件仍需在同目录 README 或进度记录里标注状态，例如 `preview/source/review/not-final/rejected`，不能只靠文件名判断。
- ImageGen 输出若进入项目目录，必须记录 prompt、生成日期、用途、目标尺寸、输入参考、avoid 列表、评审结论和后续提炼路线。

## ImageGen 小物件生成规则

小物件指按美术总监判断明显小于 `32x64` 玩家角色的资产，例如灯、瓶、果实、花簇、小工具、小装饰、单格交互道具、资源掉落物。

- 小物件 ImageGen 源图必须采用“大画布 + 居中主体 + 大量留白”的形式。
- Prompt 中必须明确：single object only, centered, generous empty white or chroma-key margin, no crop, no touching edges, no scene background, no cast shadow unless explicitly requested.
- 小物件主体建议只占源图画布的约 `20-40%` 面积；宁可留白过多，也不要让模型把小物件画成满屏大物体。
- 源图用于提炼，不直接等于 final；后续应按 bbox 裁剪、清边、透明化，再放入 `32px` cell 或多 cell prop 规格中。
- 若小物件需要透明背景，默认先生成纯色或白底/可抠除背景源图，再本地清理 alpha；不要接受脏边、灰白阴影、背景纹理或接触地面投影作为生产图。
- 参考图形式：主体像素小物件居中，四周大面积空白，便于自动裁剪、bbox 测量和后续 Godot pivot 设置。

## 当前可用资产与验证路线

| 类型 | 路径 | 状态 |
| --- | --- | --- |
| MVP 概念底图 | `assets/concepts/world_tree_mvp_opening_area_v2.png` | 当前 blockout underlay |
| 岛屿总览母版 v3 | `assets/concepts/preview_world_tree_island_overview_v3.png` | 当前推荐结构母版；中心留空、含农田/牧场/地势落差/正交码头；非最终生产图 |
| 岛屿总览母版 v2 | `assets/concepts/preview_world_tree_island_overview_v2.png` | 上一版结构母版；中心留空但缺农田/牧场与地势层次 |
| 岛屿总览母版 v1 | `assets/concepts/preview_world_tree_island_overview_v1.png` | 上一版参考；世界树被烘焙进图中，已降级 |
| 玩家生产规格 | `32x64 px` | 已锁定；宽 1 格、高 2 格，bottom-center pivot / y-sort origin |
| 玩家角色历史占位 | `assets/characters/player_sapling_v2_map_readable/preview_player_sapling_v2_96x160_temp_nearest.png` | 历史比例占位；不作为当前生产尺寸锁定 |
| 玩家角色参考 | `assets/characters/player_sapling_v2_map_readable/player_sapling_v2_64x96.png` | 身份与风格参考；不作为生产尺寸 |
| 玩家角色源文件 | `assets/characters/player_sapling_v2_map_readable/` | 可用于后续动画与清理 |
| 树屋风格目标 | `assets/vertical_slice/treehouse_slice_v2_art/` | 高质量风格参照 |
| 32px 苔藓路径 | `assets/tiles/world_tree_moss_32/` | 当前地表生产技术路线；已有 fill/mask/shader 验证 |
| 已替代 96px 苔藓路线 | `assets/回收站/已替代/苔藓地表/九十六像素路线/苔藓双网格候选/` | 已归档，不再作为生产尺度 |
| 已替代 96px 泥土路线 | `assets/回收站/已替代/泥土地表/九十六像素路线/泥土地表候选/` | 已归档，不再作为生产尺度 |
| 角色/门尺度验证 | `assets/validation/world_tree_door_player_scale_v1/` | 可用验证路线 |
| 门资产工作台 | `assets/validation/world_tree_door_asset_workbench_v1/` | 可用验证路线 |
| 分层风格验证 | `assets/validation/world_tree_10x8_layered_style_v2/` | 当前最重要视觉验证路线 |
| 根墙组合验证 | `assets/validation/world_tree_10x8_layered_style_v2/root_wall_combo_v1/` | 根墙/悬崖方向验证 |

## 禁用路线

- 不把大图缩成 `32px` 生产瓦片。
- 不用代码程序化画草、石、悬崖并称为候选美术。
- 不用单张地表 cell 判断最终项目质量。
- 不切换到 45 度等距 / 菱形网格。
- 不走普通奇幻草地或通用 RPG 地形风格。
- 不使用更大 cell 再缩放回 `32px` 作为常规 gameplay 路线。
- 不再使用 `96px` 作为基础逻辑 cell 继续生产地表资产。
- 不接受 magenta key 残边资产进入生产。
- 不让 ImageGen 限流阻塞玩法、工程和验证推进。

## 近期任务队列

1. 整理分层地图资产验收清单：基础苔藓、泥土/石路边缘、根墙模块、decal、光照层如何组合才算通过。
2. 给 `WorldTree-编程` 输出 Godot 导入规格：nearest、禁 mipmap、pivot、y-sort origin、collision footprint、TileMap/prop 分类和资源清单。
3. 向 `WorldTree-玩法` 索要 MVP 首张地图中场景、建筑、资源点的玩法用途，按玩法职责确定资产优先级。
4. 复查 `assets/tiles/world_tree_moss_32/` 和 `assets/validation/world_tree_10x8_layered_style_v2/`，把可复用的构图、分层、边缘方法整理为 `32px` 规格清单。
5. 建立首个 `32px` MVP 地图美术替换顺序：地表底层、边缘、树根/墙体、交互物、灯光与腐化点。
6. 制作或清理第一版真实 `32x64` 玩家站立帧，并与门、TileMap 和 `2048x1024` 镜头一起验收。
7. 重新定义 32px 泥土 fill 和 dual-grid 边缘路线，不继承已归档的 96px 泥土候选。

## 与总控线程同步点

- 资产线程已接管并维护本文档：`docs/progress/WorldTree-资产.md`。
- 当前不生成图片，只整理规格、队列和验收标准。
- 资产优先级必须跟随总控线程的 MVP 目标，不抢先制作远期空岛、树冠或大型 NPC 聚落资产。
- 若总控推进 Godot 原型从 underlay 转 TileMap，本线程应优先提供 `32px` 最小可用资产包，而不是追求完整美术完成度。
- 若玩法线程改变 MVP 地图区域、建筑或资源点职责，本线程需要同步更新资产优先级。
- 若编程线程开始集成资产，本线程需提供每个资产文件夹的 `README` / manifest：尺寸、分类、pivot、footprint、碰撞建议、导入设置、final/source/test/not-final 状态。

## 下一次建议输出

- `WorldTree MVP 分层地图资产验收清单 v0.1`
- `Godot 4.6 像素资产导入与摆放规格 v0.1`
