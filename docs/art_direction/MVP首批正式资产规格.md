# MVP 第一批正式资源规格

本文是给 `WorldTree-资产` 线程和编程接入使用的第一批正式资源规格。目标不是一次性完成全部美术，而是先替换当前 MVP 场景里的关键占位图，验证 Godot 4.7、32px tile、脚底 pivot、Y 排序、相机缩放和导入设置是否稳定。

## 当前工程基线

- 引擎版本：Godot 4.7。
- 地图 tile 基线：`32x32 px`。
- 玩家站立占位尺寸：`32x64 px`。
- 默认窗口：`1280x720`。
- 显示策略：`window/stretch/mode = disabled`，世界画面由 `Camera2D.zoom` 做整数缩放。
- 当前相机缩放：`pixel_zoom = 2`。
- 窗口越大，显示越多地图内容；角色和 tile 的屏幕像素倍率保持整数。
- 世界对象节点原点表示脚底点 / 接地点 / Y 排序点。
- 大型建筑、世界树根、床、净化器等不做成 tile，作为独立 Sprite2D / Node2D 场景接入。

## 通用交付规则

- 文件格式：透明背景 PNG。
- 像素风格：禁止抗锯齿、禁止模糊边、禁止半透明脏边。
- 画布尺寸必须是整数像素，建议优先使用本文列出的尺寸。
- 对象底边中点应作为 Godot 节点原点对齐点。
- 资源周围可以保留少量透明像素，但不要让主体脚底离画布底边太远。
- 同一组资源需要统一光源方向、色彩饱和度、轮廓粗细和阴影习惯。
- 文件名使用小写英文、数字和下划线，不使用空格和中文。

## 第一批必须资源

| 资源 ID | 用途 | 建议尺寸 | 目标路径 | Pivot / 接地点 | 当前占位图 |
|---|---:|---:|---|---|---|
| `terrain_moss_32` | 苔藓地表 tile | `32x32` | `assets/art/tiles/root_surface/terrain_moss_32.png` | tile 左上角 | `assets/art/placeholder/tiles/terrain_moss_32.png` |
| `terrain_dirt_32` | 泥土地表 tile | `32x32` | `assets/art/tiles/root_surface/terrain_dirt_32.png` | tile 左上角 | `assets/art/placeholder/tiles/terrain_dirt_32.png` |
| `terrain_stone_path_32` | 石路 tile | `32x32` | `assets/art/tiles/root_surface/terrain_stone_path_32.png` | tile 左上角 | `assets/art/placeholder/tiles/terrain_stone_path_32.png` |
| `terrain_pollution_32` | 污染地表 tile | `32x32` | `assets/art/tiles/root_surface/terrain_pollution_32.png` | tile 左上角 | `assets/art/placeholder/tiles/terrain_pollution_32.png` |
| `terrain_water_32` | 污水 / 水面 tile | `32x32` | `assets/art/tiles/root_surface/terrain_water_32.png` | tile 左上角 | `assets/art/placeholder/tiles/terrain_water_32.png` |
| `terrain_revival_32` | 复苏地表 tile | `32x32` | `assets/art/tiles/root_surface/terrain_revival_32.png` | tile 左上角 | `assets/art/placeholder/tiles/terrain_revival_32.png` |
| `player_idle_down_32x64` | 玩家站立占位替换 | `32x64` | `assets/art/characters/player/player_idle_down_32x64.png` | 底边中点 | `assets/art/placeholder/actors/player_placeholder_32x64.png` |
| `polluted_pool_64x64` | 污水池交互物 | `64x64` | `assets/art/interactables/root_surface/polluted_pool_64x64.png` | 底边中点 | `assets/art/placeholder/interactables/polluted_pool_placeholder_64x64.png` |
| `simple_purifier_64x64` | 简易净化器 | `64x64` | `assets/art/interactables/root_surface/simple_purifier_64x64.png` | 底边中点 | `assets/art/placeholder/interactables/simple_purifier_placeholder_64x64.png` |
| `world_tree_feed_point_64x64` | 世界树供水点 | `64x64` | `assets/art/interactables/root_surface/world_tree_feed_point_64x64.png` | 底边中点 | `assets/art/placeholder/interactables/world_tree_feed_point_placeholder_64x64.png` |
| `treehouse_bed_64x64` | 树屋床铺 | `64x64` | `assets/art/interactables/root_surface/treehouse_bed_64x64.png` | 底边中点 | `assets/art/placeholder/interactables/treehouse_bed_placeholder_64x64.png` |
| `purification_basin_ruin_96x64` | 净化池废墟 | `96x64` | `assets/art/interactables/root_surface/purification_basin_ruin_96x64.png` | 底边中点 | `assets/art/placeholder/interactables/purification_basin_ruin_placeholder_96x64.png` |
| `world_tree_root_192x128` | 世界树根大型场景件 | `192x128` | `assets/art/set_pieces/world_tree/world_tree_root_192x128.png` | 底边中点 | `assets/art/placeholder/set_pieces/world_tree_root_placeholder_192x128.png` |

## 第一批可延后资源

这些资源会很快用到，但不阻塞当前 MVP 美术替换验证。

| 资源 ID | 用途 | 建议尺寸 | 目标路径 | 延后原因 |
|---|---:|---:|---|---|
| `root_cellar_entrance_96x64` | 根下遗迹入口 | `96x64` | `assets/art/interactables/root_surface/root_cellar_entrance_96x64.png` | 当前入口逻辑尚未做正式显隐表现 |
| `player_walk_4dir_sheet` | 玩家四方向行走动画 | 待定，建议单帧 `32x64` | `assets/art/characters/player/player_walk_4dir_sheet.png` | 当前还没有动画状态机 |
| `terrain_transition_tiles` | 地形过渡 tile | `32x32` 多张或图集 | `assets/art/tiles/root_surface/terrain_transitions_32.png` | 当前 TileMapLayer 还在运行时生成，不做正式 TileSet 编辑 |
| `revival_patch_fx` | 复苏反馈特效 | 待定 | `assets/art/fx/revival_patch_fx.png` | 当前视觉反馈阶段暂缓 |

## 接入时的 Sprite 偏移

当前场景里按以下规则摆放 Sprite：

- `32x64` 玩家：`Sprite2D.position = Vector2(0, -32)`。
- `64x64` 交互物：`Sprite2D.position = Vector2(0, -32)`。
- `96x64` 建筑 / 废墟：`Sprite2D.position = Vector2(0, -32)`。
- `192x128` 世界树根：`Sprite2D.position = Vector2(0, -64)`。

如果正式资源尺寸变化，需要同步修改场景 Sprite 偏移，并重新验证 Y 排序和相机画面。

## 不在本批次处理

- 精细碰撞体。
- 完整角色动画状态机。
- 地形自动过渡规则。
- 正式 TileSet `.tres` 资产。
- 夜晚 / 清晨结算 UI。
- 第一位嫩枝小人。
- 建筑升级链扩展。