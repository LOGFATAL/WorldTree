# 正式存档 MVP

本文记录 `PROD-SAVE-01` 的第一版实现。当前目标不是完整存档系统，而是让第一正式生产切片的核心状态可以保存、读取和重置。

## 入口

Autoload：`SaveService`

脚本：`autoload/save_service.gd`

默认存档路径：

```text
user://save_slot_1.json
```

当前最小入口：

- `F5`：保存游戏。
- `F9`：读取游戏。
- `F6`：开始新游戏。

这些入口由 `RootSurfaceController` 处理输入，再调用 `SaveService`。

## 保存内容

全局服务：

- `GameClockService`：当前天数。
- `ResourceBankService`：污水、淡水、世界树储水、生命芽。
- `RuntimeInstanceIdService`：动态实例 ID 的下一编号。

根部地表局部状态：

- `WaterLoopState`：水循环自身状态。
- `RestorationState`：首片土地复苏、根下入口显现。
- `BuildingState`：已修复建筑 ID 列表。
- `PurifierRuntimeState`：净化器类型和当前等级。
- `WorldTreeStageState`：当前世界树阶段 ID。

## 运作方式

`RootSurfaceController` 在场景就绪后，把当前地图内可存档的局部状态节点注册到 `SaveService`。

保存时：

1. `SaveService` 主动读取全局服务的 `get_save_data()`。
2. `SaveService` 遍历已注册的局部状态节点，读取它们的 `get_save_data()`。
3. 所有数据写成 JSON，保存到 `user://save_slot_1.json`。

读取时：

1. `SaveService` 读取 JSON。
2. 先恢复全局服务。
3. 再恢复当前地图注册的局部状态节点。
4. 状态节点通过自身 `load_save_data()` 发出信号，HUD 和目标面板随之刷新。

## 当前边界

- 当前只有一个存档槽。
- 当前没有标题界面或存档选择 UI。
- 当前不保存玩家位置；第一切片仍固定从出生点进入。
- 当前不保存动态生成对象列表；运行时实例 ID 计数器已经保存，后续动态建筑或小人系统可扩展列表存档。

## 后续扩展

- 增加存档槽位。
- 增加标题界面入口。
- 保存玩家位置和地图 ID。
- 给存档加版本迁移逻辑。
- 将存档 smoke test 纳入自动化玩法烟测。
