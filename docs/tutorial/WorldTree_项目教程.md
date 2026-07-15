# WorldTree 项目教程

更新日期：2026-07-14

这份教程把当前 WorldTree 当作一个真实 Godot 4.7 项目来讲解。目标不是只告诉你“某个函数做了什么”，而是解释功能如何从配置、场景、组件、服务和 UI 连接成完整链路。

## 0. 先建立项目地图

当前项目可以先理解成六层：

```text
Excel 配置
-> ConfigDb
-> 场景组件
-> 领域事务
-> 全局服务编排
-> UI 显示
```

一次交互不会直接在玩家脚本里写死结果。玩家只负责提出请求，配置决定动作，Handler 找到对应领域逻辑，UI 最后显示结果。

## 1. Godot 中最重要的四种东西

### 1.1 场景

`.tscn` 是可以复用的节点树。例如：

- `player.tscn`：玩家。
- `simple_purifier.tscn`：净水器。
- `world_tree_root.tscn`：世界树。
- `facility_panel.tscn`：通用设施面板。

独立对象优先做成独立场景，地图只实例化它并设置位置。

### 1.2 节点

节点是运行时对象。常见类型：

- `Node2D`：二维对象的逻辑根。
- `Area2D`：范围检测和交互区域。
- `CharacterBody2D`：玩家移动与碰撞。
- `Control`：UI 基类。
- `VBoxContainer`、`GridContainer`：自动排列 UI 子节点。
- `CanvasLayer`：让 UI 独立于世界摄像机。

### 1.3 脚本与 class_name

脚本挂到节点后，信号、变量和函数就成为该节点对象的成员。

```gdscript
extends Node
class_name FacilityComp
```

`class_name` 把类型注册到 Godot 全局类型系统，可以在添加节点和类型标注中直接使用。

项目命名约定统一使用 `Ctrl` 作为控制器缩写，例如 `PlayerCtrl`、`WorldTreeCtrl` 和 `FacilityPanelCtrl`。

### 1.4 Autoload

Autoload 是跨场景唯一存在的全局节点。例如：

```gdscript
GameClockService.get_day()
ConfigDb.facility.get_storage_slots(...)
NightService.resolve_night()
```

Autoload 适合全局服务，不适合把每个地图对象都塞进去。

## 2. 游戏如何启动

```text
project.godot
-> boot.tscn
-> main.tscn
-> root_surface_formal.tscn
```

### Boot

Boot 是最小入口，只负责加载正式 Main。它不保存资源、世界树等级或玩家背包。

### Main

Main 分成世界和 UI：

```text
Main
├── WorldRoot
│   └── RootSurfaceFormal
├── UiRoot
│   ├── Hud
│   ├── InteractionPrompt
│   ├── FacilityPanel
│   ├── PlayerPanel
│   ├── ItemUiSession
│   └── InteractionUiCtrl
└── GameInputCtrl
```

### RootSurfaceFormal

正式地图只组装地图层、世界树、三个交互对象、玩家和摄像机。地图根节点不再拥有包揽所有系统的脚本。

## 3. 配置怎样进入游戏

策划编辑：

```text
config/tables/facility.xlsx
config/tables/item.xlsx
config/tables/recipe.xlsx
```

运行 `config/gen.bat` 后，Luban 生成：

```text
scripts/config/config.gd
data/json/*.json
```

`ConfigDb` 启动时加载生成表，并建立三个 Repository：

```gdscript
ConfigDb.facility
ConfigDb.item
ConfigDb.recipe
```

业务代码不直接理解 Excel 行列，也不直接遍历 JSON，而是调用语义化查询函数。

## 4. 玩家按 E 后发生了什么

完整链路：

```text
InputMap
-> GameInputCtrl
-> PlayerInteractor
-> InteractableComp
-> InteractionCtx
-> InteractionService
-> InteractionDispatcher
-> InteractionHandler
-> SystemResult
```

### 4.1 PlayerInteractor

它维护附近 `Area2D` 候选，选择最近且可用的交互区域。它不读取键盘；`GameInputCtrl` 调用 `try_interact()` 后，它才调用目标的 `interact()`。

### 4.2 InteractableComp

它知道：

- 自己属于哪个 `FacilityComp`。
- 当前 slot，例如 `main`。
- 默认指令是 `PRIMARY`。
- 可选 `action_target`。

它创建 `InteractionCtx`，但不决定最终动作。

### 4.3 InteractionService

服务使用以下组合查询配置：

```text
facility_id + slot + cmd
```

例如：

```text
1004 + main + PRIMARY -> COLLECT
1001 + main + PRIMARY -> OPEN
1006 + main + PRIMARY -> SLEEP
```

### 4.4 Dispatcher 和 Handler

Dispatcher 是动作到处理器的注册表。Handler 才执行真正行为：

- `CollectHandler`：把采集产出加入玩家背包。
- `OpenHandler`：请求打开设施面板。
- `SleepHandler`：请求夜晚结算。

## 5. 为什么有 can_、try_ 和执行函数

`can_xxx()` 是无副作用预检，供 UI 或 AI 查询。

`try_xxx()` 是权威事务入口，即使调用者刚预检过，它仍然必须自己校验，因为两次调用之间状态可能变化。

```gdscript
if inventory.can_remove_items(costs):
	var removed := inventory.try_remove_items(costs)
```

执行函数内部再次检查不是天然浪费。只要检查成本很低，它可以保护公开领域接口和失败原子性。

## 6. 物品、槽位和容器

```text
ItemStack
-> ItemSlot
-> ItemContainerComp
```

### ItemStack

保存一个物品 ID 和数量，是轻量值对象。

### ItemSlot

保存稳定 `slot_id`、容量规则和当前 ItemStack。玩家移动物品时，slot ID 不随 UI 顺序变化。

### ItemContainerComp

统一用于玩家和设施，提供：

- 单个与批量加入。
- 单个与批量扣除。
- 指定槽位操作。
- 跨容器转移预检和提交。
- 槽位保存数据。
- 保留物品的配置重建。

批量操作通常先在副本上模拟，全部成功后再提交，避免多产出只写入一半。

## 7. 玩家背包与设施存储为什么能共用

玩家槽容量主要来自 Item 表的 `max_stack`。

设施槽容量来自 `facility.storage`：

```text
facility_id
-> level
-> storage key
-> Array[StorageSlotInfo]
```

净水器可以拥有固定 input/output 槽；世界树拥有只允许淡水的 water 槽。两者都使用同一个 `ItemContainerComp`，差别来自配置和 UI 权限。

## 8. 加工系统

加工由两类配置协作：

- Recipe 表定义输入、输出和基础时间。
- Facility processing 定义某设施当前等级允许的配方和倍率。

`ProcessingComp` 保存当前选择、进度和容器引用。加工提交必须同时满足：

1. 输入材料完整。
2. 输出空间完整。
3. 当前配方属于设施允许列表。

失败时输入和输出容器都不变化。

## 9. 玩家面板与通用设施面板

当前有两个模态物品面板：

```text
FacilityPanel
├── DetailHost
└── PlayerInventoryView

PlayerPanel
└── PlayerInventoryView
```

具体设施通过 `FacilityUiComp.detail_scene` 决定详情视图：

- 净水器加载 `ProcessingView`。
- 世界树加载 `WorldTreeView`。

两个面板共用唯一的 `ItemUiSessionCtrl`。它保存鼠标物品、来源槽、容器权限和玩家冻结状态，并执行普通拿放、交换、Ctrl 转移、Shift+Ctrl 转移和关闭归还。

`FacilityPanelCtrl` 只保留设施详情和设施目标生命周期；`PlayerPanelCtrl` 显示玩家背包，并在设施失效时接管无法立即归还的鼠标物品。详情视图通过 `ItemContainerBinding` 声明容器权限，不复制鼠标规则。

`GameInputCtrl` 统一处理：

- 世界状态 E：执行交互。
- 世界状态 B：打开 PlayerPanel。
- PlayerPanel 中 B/Esc：安全关闭，E 无动作。
- FacilityPanel 中 E/Esc：安全关闭，B 无动作。

## 10. 世界树升级

世界树使用：

```text
FacilityComp
WaterContainer
FacilityStorageBinder
WorldTreeCtrl
FacilityUiComp
InteractableComp
```

升级提交顺序：

```text
查询目标等级 UpgradeInfo
-> 汇总材料
-> 预检玩家背包和世界树淡水
-> 同步扣除全部资源
-> pending_upgrade_level = 目标等级
```

提交后等级不会立即变化，也不能取消或退款。

## 11. 夜晚为什么要先预检

正式夜晚：

```text
NightService 验证唯一世界树
-> WorldTreeCtrl.can_complete_pending_upgrade
-> night_started
-> complete_pending_upgrade
-> GameClockService.advance_day
-> FeedbackService.set_message
-> night_completed
```

预检失败时必须保持：

- 日期不变。
- 反馈不变。
- 世界树等级不变。
- pending 不变。
- 淡水不丢失。
- 不发夜晚信号。

夜晚完成升级不会再次扣除资源，因为资源已经在提交升级时扣过。

## 12. HUD 和交互提示

### HudCtrl

HUD 只显示当前天数和最新反馈，直接监听两个服务：

```text
GameClockService.day_changed -> DayLabel
FeedbackService.feedback_message_changed -> FeedbackLabel
```

### InteractionUiCtrl

它监听 `PlayerInteractor.active_interactable_changed` 和模态 UI 状态：

```text
没有模态面板且有目标 -> InteractionPrompt.show_interactable
没有目标或模态面板打开 -> InteractionPrompt.clear_prompt
```

它不会调用 `interact()`，因此 UI 路由不会意外触发采集、打开或睡眠。

## 13. 信号什么时候使用

信号适合“状态已经变化，感兴趣的对象可以观察”：

- `day_changed`。
- `feedback_message_changed`。
- `item_changed`。
- `upgrade_submitted`。
- `upgrade_completed`。

领域命令不应只靠广播完成。扣除物品、提交升级和加工仍使用明确函数调用与 `SystemResult`。

## 14. 如何新增一个设施

1. 在 facility catalog 中分配稳定 ID。
2. 配置 interaction。
3. 根据能力配置 storage、processing、collection 或 upgrade。
4. 运行 Luban 生成。
5. 创建独立场景并添加 `FacilityComp`。
6. 添加 `InteractableComp` 和碰撞范围。
7. 添加必要功能组件。
8. 编写专项集成测试。
9. 最后实例化到正式地图。

没有 UI 的设施不需要 `FacilityUiComp`。例如床直接执行 SLEEP；物理门未来可以通过专属 Handler 和动作目标执行。

## 15. 项目目录怎么读

```text
autoload/                     全局服务
config/luban/                 Luban Schema 与枚举
config/tables/                策划 Excel 配置源
data/json/                    Luban 数据生成物
scripts/components/           运行时组件
scripts/config/repository/    配置查询
scripts/systems/              领域系统与 Handler
scripts/ui/                   UI Ctrl 和视图
scenes/app/                   Boot 与 Main
scenes/world/                 正式地图和世界物件
scenes/interactables/         独立交互设施场景
scenes/ui/                    UI 场景
tests/integration/            可直接运行的集成测试场景
docs/design/features/         冻结设计
docs/tech/                    当前技术基线
```

## 16. 测试与调试

### Godot 全工程扫描

```powershell
D:\Godot\Godot_v4.7-stable_win64_console.exe --headless --editor --path . --quit
```

### 主场景 smoke check

```powershell
powershell -ExecutionPolicy Bypass -File tools/debug/run_headless_smoke_check.ps1
```

### 集成测试

每个 `tests/integration/*_test.tscn` 都是可独立运行的最小测试入口。测试应覆盖成功、正常失败和失败原子性。

遇到问题时按顺序判断：

1. Luban 是否生成成功。
2. Godot 是否能解析脚本和场景。
3. 配置查询是否返回预期 Bean。
4. 组件引用是否正确装配。
5. 预检与执行是否使用同一领域规则。
6. UI 是否只观察真实状态。

## 17. 当前明确边界

当前没有正式存档、复苏里程碑、区域解锁和嫩枝小人运行逻辑。通用 Level 0 修复系统已经实现，但尚未接入第一座正式修复设施。

这些功能不是“旧代码暂时没接上”，而是需要重新设计的新需求。不要恢复已删除的旧服务或旧数据定义作为快捷实现。

## 18. 一句话总结

WorldTree 当前架构是：Luban 提供静态数据，组件保存实例状态，领域事务保证原子性，Autoload 编排跨场景流程，UI Ctrl 只监听并展示真实状态。
