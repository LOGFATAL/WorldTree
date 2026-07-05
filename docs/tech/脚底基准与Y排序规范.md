# 脚底基线与 Y 排序规范

本文记录 WorldTree MVP 当前采用的 2D 像素场景基线规则。目标是让玩家、交互物、建筑和大型场景件在替换正式美术时，不出现脚底漂移或遮挡顺序混乱。

## 核心规则

- 世界对象的节点原点表示“脚底点 / 接地点 / 排序点”。
- 玩家、建筑、道具、大型树根等需要参与前后遮挡的对象，都应作为 `WorldObjects` 的直接子节点。
- `WorldObjects.y_sort_enabled = true`，同一父节点下的对象会按节点原点的 y 坐标排序。
- 地表 TileMapLayer 不参与 Y 排序，保持在低 z_index 的地面层。
- UI 不参与世界 Y 排序，继续放在 `CanvasLayer` 下。

## 当前场景规则

- `RootSurface/Ground`：地面层，负责 TileMapLayer。
- `RootSurface/WorldObjects`：所有需要按 y 坐标遮挡排序的世界对象。
- `RootSurface/WorldObjects/Player`：玩家，节点原点是脚底。
- `RootSurface/WorldObjects/*`：污水池、净化器、床、废墟、世界树根等交互物和场景件。

## 贴图摆放规则

- `32x64` 玩家站立图：`Sprite2D.position = Vector2(0, -32)`，让贴图底部落在节点原点。
- `64x64` 小型交互物：`Sprite2D.position = Vector2(0, -32)`，让贴图底部落在节点原点。
- `96x64` 横向建筑废墟：`Sprite2D.position = Vector2(0, -32)`，让贴图底部落在节点原点。
- `192x128` 大型树根：`Sprite2D.position = Vector2(0, -64)`，让贴图底部落在节点原点。

## 注意事项

- 不要把需要互相遮挡的对象放进不同分类容器再指望它们跨容器排序；Godot 的 Y 排序以同一个父节点下的直接子节点为主。
- 如果将来必须使用分类容器，应改用更明确的渲染层方案，或让真正需要排序的可见根节点仍然挂在同一个排序父节点下。
- 碰撞体不一定要覆盖整张贴图，通常只覆盖角色脚边或建筑底部可碰撞区域。
- 相机跟随玩家节点原点，因此玩家原点也应保持为脚底点。