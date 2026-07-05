# WorldTree 工程占位资源清单

这些 PNG 是编程线程生成的临时占位资源，用于验证正式地图骨架、TileMapLayer 尺度、碰撞、交互点摆放和摄像机范围。它们不是最终美术。

## 规格

- 地形 tile：32x32 px，适合 TileMapLayer。
- 玩家占位：32x64 px，脚底中心作为逻辑 pivot。
- 小交互物件：64x64 px，脚底/底边中心作为逻辑 pivot。
- 废墟与入口：96x64 px，底边中心作为逻辑 pivot。
- 世界树根占位：192x128 px，底部中心作为 Y 排序参考。

## 地形

- tiles/terrain_moss_32.png
- tiles/terrain_dirt_32.png
- tiles/terrain_stone_path_32.png
- tiles/terrain_pollution_32.png
- tiles/terrain_water_32.png
- tiles/terrain_revival_32.png

## 角色

- actors/player_placeholder_32x64.png

## 交互物件

- interactables/polluted_pool_placeholder_64x64.png
- interactables/simple_purifier_placeholder_64x64.png
- interactables/world_tree_feed_point_placeholder_64x64.png
- interactables/treehouse_bed_placeholder_64x64.png
- interactables/purification_basin_ruin_placeholder_96x64.png
- interactables/root_cellar_entrance_placeholder_96x64.png

## 大场景件

- set_pieces/world_tree_root_placeholder_192x128.png

## 给资产线程的替换要求

- 保持用途和大致像素尺寸，除非编程线程同步调整碰撞、pivot 和镜头。
- Tile 资源必须保持 32px 基线。
- 大建筑不要做成 tile，应该作为独立 Sprite2D/Node2D 场景接入。
- 透明 PNG 需要检查边缘、脚底 pivot、碰撞体和 Y 排序参考点。