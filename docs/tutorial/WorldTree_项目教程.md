# WorldTree 项目教程

本文是一份给当前项目使用者的“带路式教程”。它不是只列文件清单，而是按学习顺序解释：这个 Godot 4.7 项目怎么启动，玩家操作怎样变成玩法结果，数据为什么放在 `.tres` 里，系统之间为什么这样拆，以及后续你该怎样和我围绕代码继续问答。

如果你暂时不熟悉我写过的代码，建议先按本文顺序读。读完后，你不需要记住每一行代码，但应该能知道“一个需求应该从哪里改”“一个报错大概属于哪一层”“为什么不把所有东西写进一个脚本”。

## 0. 先建立一张地图

当前项目已经进入正式生产基线，但仍然是第一正式生产切片。它的目标不是一次做完整游戏，而是先把根部地表的第一段可玩循环做稳。

当前玩家循环是：

1. 玩家进入根部地表。
2. 靠近污水池，按 `E` 或 `Space` 采集污水。
3. 靠近简易净化器，把污水转成淡水。
4. 靠近世界树根心，供水或推进世界树阶段。
5. 靠近树屋床，睡觉进入次日结算。
6. 世界树吸收储水，触发首片土地复苏并获得生命芽。
7. 用生命芽修复净化池废墟。
8. 修复后净化器等级提升，净化效率变化。
9. 世界树满足条件后进入下一阶段。

这条循环背后的核心思想是：玩家只负责输入，交互物只负责“我被触发了”，玩法结果由系统按数据执行。

## 1. 新手先理解 Godot 项目里的几种东西

### 场景 Scene

`.tscn` 是 Godot 的场景文件。你可以把它理解成“节点树的保存文件”。

当前最重要的场景有：

- `scenes/app/boot.tscn`：启动过渡场景。
- `scenes/app/main.tscn`：运行时总容器。
- `scenes/world/root_surface/root_surface_formal.tscn`：当前正式根部地表入口。
- `scenes/interactables/*.tscn`：污水池、净化器、床、世界树供水点、废墟等可交互物。
- `scenes/actors/player/player.tscn`：玩家。
- `scenes/ui/hud.tscn`：HUD。

### 节点 Node

场景内部由节点组成。比如玩家场景里会有移动控制、碰撞体、交互检测范围。地图场景里会有地图层、玩家、交互物、系统节点和摄像机。

节点适合保存“场景中真实存在的对象”，比如玩家、污水池、HUD、某个系统入口。

### 脚本 Script

`.gd` 是 GDScript 脚本。它决定节点或 Resource 的行为。

例子：

- `scripts/actors/player/player_interactor.gd`：玩家怎样找附近交互物。
- `scripts/interactables/interaction_area.gd`：交互物怎样发出“我被触发”的信号。
- `scripts/systems/facilities/purifier_action_executor.gd`：净化器 action 怎样把污水转成淡水。

### Resource 和 `.tres`

`.tres` 是 Godot 文本 Resource 文件。它适合保存可编辑的数据，例如净化器每一级的输入输出、世界树阶段消耗、交互提示文本。

本项目的规则是：

- `.gd` 定义“这种配置长什么样”。
- `.tres` 保存“这一条具体配置是什么值”。
- 场景和存档优先保存稳定 ID。
- 运行时通过 `DefinitionDb` 用 ID 找到对应 `.tres`。

举例：

- `scripts/definitions/purifier_def.gd`：定义净化器配置结构。
- `data/definitions/purifiers/simple_purifier.tres`：保存简易净化器的具体数值。

这套方式的好处是：以后改数值可以少改代码，甚至可以从 CSV 或 Excel 生成 `.tres`。

### Autoload

Autoload 是 Godot 的全局单例。项目启动后它们会一直存在，不会因为切换地图而销毁。

当前 Autoload 在 `project.godot` 里注册：

- `EventBus`
- `DefinitionDb`
- `GameClockService`
- `ResourceBankService`
- `FeedbackService`
- `RuntimeInstanceIdService`
- `InteractionRegistryService`

判断一个系统是否适合 Autoload，可以问：它的状态是否应该跨地图长期存在？

资源数量、当前天数、全局定义库适合 Autoload。某张地图里的净化池废墟是否修复，当前还放在地图局部系统里，因为它暂时只服务根部地表。

## 2. 启动链：游戏是怎么跑起来的

当前启动顺序是：

```text
project.godot
-> scenes/app/boot.tscn
-> scripts/core/boot.gd
-> scenes/app/main.tscn
-> scenes/world/root_surface/root_surface_formal.tscn
```

### project.godot

`project.godot` 做项目级配置：

- 项目名称是 `World Tree`。
- 主场景是 `res://scenes/app/boot.tscn`。
- 注册 Autoload。
- 设置窗口大小和像素渲染规则。

### boot.tscn 和 boot.gd

`boot.tscn` 很薄，只负责进入 `main.tscn`。

`boot.gd` 使用延迟切换场景，是为了避免 Godot 刚启动时父节点仍在增删子节点，直接切场景会出现 busy parent 类错误。

设计思维：启动场景不要知道具体地图。它只进入主容器。这样以后做标题画面、存档选择、加载画面时，入口不会乱。

### main.tscn

`main.tscn` 是运行时总容器。它大致分三块：

- `ServicesRoot`：预留场景级服务。
- `WorldRoot`：挂当前世界场景。
- `UiRoot`：挂 HUD 和交互提示。

当前 `WorldRoot` 实例化的是 `RootSurfaceFormal`，也就是 `root_surface_formal.tscn`。

### root_surface_formal.tscn

这是当前正式生产入口。它包含：

- `MapLayers`：地图层。
- `SetPieces`：大型场景件。
- `Interactables`：交互物。
- `Actors`：玩家和后续 NPC、小人。
- `Systems`：地图局部系统。
- `CameraRig`：像素相机跟随。
- `Debug`：调试预留。

设计思维：正式地图不是把所有东西堆在根节点，而是先按职责分层。分层清楚后，查问题和加内容都会轻松很多。

## 3. 玩家交互从按键到结果的完整链路

项目当前处于交互架构迁移期，因此暂时存在新旧两条链路。新功能只允许接入新链路；旧链路只为尚未迁移的净化器、世界树供水、床和修复点继续运行。

已迁移的污水池使用：

```text
玩家按 E / Space
-> PlayerInteractor 找到最近的 InteractableComp
-> InteractableComp 创建 InteractionCtx
-> InteractionService 从 ConfigDb 解析 action
-> InteractionDispatcher 找到对应 InteractionHandler
-> CollectHandler 执行采集
-> ItemContainerComp 原子写入玩家格子背包
-> InteractionService 统一记录结果并发出信号
```

尚未迁移的旧交互物暂时使用：

```text
玩家按 E / Space
-> PlayerInteractor 找到 InteractionArea
-> InteractionArea 创建 InteractionContext
-> WaterLoopState 接收上下文
-> InteractionRouter 解析旧 action_id
-> InteractionActionDispatcher 找到旧 ActionExecutor
-> ResourceBank 或旧状态节点改变
```

### 第一步：PlayerInteractor 找目标

脚本：`scripts/actors/player/player_interactor.gd`

它挂在玩家的交互检测 Area2D 上。它做三件事：

- 记录进入检测范围的可交互 Area2D。
- 从候选对象中选最近的一个。
- 玩家按 `E` 或 `Space` 时，调用目标的 `interact()`。

它不关心污水池、净化器、床分别会发生什么。它只关心“附近哪个东西能交互”。

这就是分工的第一步：输入层只处理输入和目标选择。

### 第二步：新交互物创建 InteractionCtx

脚本：`scripts/components/interactable_comp.gd`

`InteractableComp` 从同一设施的 `FacilityComp` 读取：

- `facility_id`：设施配置 ID。
- `level`：当前设施等级。
- `instance_id`：世界中的唯一实例 ID。
- `slot`：当前交互位置，例如 `main`、`input` 或 `output`。
- `cmd`：玩家发出的交互指令，例如 `PRIMARY`。

这些运行时信息会组成 `InteractionCtx`。上下文只携带本次请求，不保存长期游戏状态。

### 第三步：InteractionService 解析配置

脚本：`autoload/interaction_service.gd`

`InteractionService` 把上下文交给 `ConfigDb.facility`，按设施 ID、slot 和 cmd 查询 Luban 配置，从而得到 `InteractAct`。因此不再需要把 `polluted_pool_01` 手工翻译成字符串 action。

解析完成后，`InteractionService` 把上下文交给新的 `InteractionDispatcher`。

### 第四步：InteractionDispatcher 找 Handler

脚本：`scripts/systems/interactions/interaction_dispatcher.gd`

新的分发器保存 `InteractAct -> InteractionHandler` 映射。例如：

```text
COLLECT -> CollectHandler
```

`InteractionHandler` 统一提供：

- `can_execute(ctx)`：无副作用预检。
- `execute(ctx)`：正式执行并返回 `SystemResult`。

Handler 不直接负责日志；最终结果由 `InteractionService` 统一记录。

### 第五步：旧链路只负责尚未迁移内容

以下旧文件暂时继续服务净化器、世界树、床和修复点：

- `interaction_area.gd`
- `interaction_context.gd`
- `interaction_router.gd`
- `interaction_action_dispatcher.gd`
- `interaction_action_executor.gd`
- 各旧 `ActionExecutor`

它们不是新功能的扩展入口。对应玩法迁移完成并通过测试后，将按 `FLOW-06` 和 `FLOW-07` 的清理门槛删除。

## 4. 当前五个主要玩法系统

### 4.1 污水采集

处理器：`scripts/systems/interactions/handlers/collect_handler.gd`

数据：

- `config/luban/tables/building.xlsx` 中的 collection 与 interaction 配置。
- `data/json/` 中的 Luban 生成数据。
- `ConfigDb.facility` 提供的运行时查询接口。

流程：

```text
玩家按 E
-> InteractableComp 创建 InteractionCtx
-> InteractionService 解析 COLLECT
-> InteractionDispatcher 找到 CollectHandler
-> CollectHandler 查询设施当前等级的 collection 配置
-> ItemContainerComp 预检全部产出
-> 全部产出原子写入玩家背包
```

当前测试配置是：设施 `1004` 每次采集产生物品 `1000 x 10`。

重点：产出、物品 ID 和数量来自 Luban；Handler 只执行通用规则。玩家背包已使用固定格子和 `max_stack`，放不下全部产出时不会产生部分写入。

### 4.2 净化器

执行器：`scripts/systems/facilities/purifier_action_executor.gd`

运行时状态：

- `scripts/systems/facilities/purifier_runtime_state.gd`

数据：

- `scripts/definitions/purifier_def.gd`
- `scripts/definitions/purifier_level_def.gd`
- `scripts/definitions/purifier_effect_def.gd`
- `data/definitions/purifiers/simple_purifier.tres`

流程：

```text
use_simple_purifier
-> PurifierActionExecutor
-> 查询当前净化器等级
-> 从 simple_purifier.tres 读取该等级输入输出
-> 检查污水是否足够
-> 扣污水，加淡水
-> 反馈到 HUD
```

当前规则：

- 1 级：污水 x1 -> 淡水 x1
- 2 级：污水 x1 -> 淡水 x2

为什么等级数据要放数组里？

因为净化器可能有 20 级，每一级都可能独特。代码不应该写“第 5 级特殊、第 10 级特殊”，而应该通用读取当前等级的配置。

### 4.3 世界树供水和阶段推进

执行器：`scripts/systems/world_tree/world_tree_action_executor.gd`

阶段状态：

- `scripts/systems/world_tree/world_tree_stage_state.gd`

数据：

- `scripts/definitions/world_tree_feed_def.gd`
- `data/definitions/world_tree/root_surface_feed.tres`
- `scripts/definitions/world_tree_stage_def.gd`
- `data/definitions/world_tree/root_surface_stage_01_dormant.tres`
- `data/definitions/world_tree/root_surface_stage_02_awakened.tres`

当前世界树交互点使用的是综合 action：

```text
interact_world_tree
```

执行逻辑是：

1. 先判断能不能推进世界树阶段。
2. 如果能推进，消耗阶段升级资源，切到下一阶段。
3. 如果不能推进，就把淡水转成世界树储水。

为什么这样做？

因为当前没有额外美术物件来区分“供水按钮”和“升阶段按钮”，同一个世界树根心交互点可以承担两个动作。代码上仍然把规则拆开：供水读供水 `.tres`，阶段读阶段 `.tres`。

当前阶段：

- `root_surface_stage_01_dormant`：根须沉睡，起始阶段。
- `root_surface_stage_02_awakened`：根须苏醒，需要首片土地已复苏，并消耗淡水 x2。

### 4.4 睡觉和复苏

执行位置：`scripts/world/water_loop_state.gd`

复苏状态：

- `scripts/systems/restoration/restoration_state.gd`

数据：

- `scripts/definitions/restoration_rule_def.gd`
- `data/definitions/restoration/root_surface_first_revival.tres`

流程：

```text
sleep_and_resolve_night
-> WaterLoopState
-> GameClockService 天数 +1
-> ResourceBankService 清空 tree_water
-> 读取 root_surface_first_revival.tres
-> 判断吸收量是否足够
-> RestorationState 标记复苏和根下入口
-> 发放生命芽奖励
-> HUD 显示反馈
```

当前这一块还不是最终形态。以后夜晚结算会继续拆成更正式的 `DayNightSettlement` 系统。

### 4.5 建筑修复

执行器：`scripts/systems/buildings/building_repair_action_executor.gd`

建筑状态：

- `scripts/systems/buildings/building_state.gd`

数据：

- `scripts/definitions/building_def.gd`
- `data/definitions/buildings/purification_basin_ruin_01.tres`

流程：

```text
repair_purification_basin
-> BuildingRepairActionExecutor
-> 检查首片土地是否复苏
-> 检查生命芽是否足够
-> 扣除修复消耗
-> BuildingState 标记建筑已修复
-> PurifierRuntimeState 解锁净化器等级
-> HUD 更新净化器规则
```

当前修复净化池废墟会解锁净化器 2 级。

设计思维：建筑修复不直接写“以后净化器输出 +1”，而是读取建筑定义里的 `unlocks_purifier_level`，再让净化器系统按等级配置工作。

## 5. 资源系统：为什么 ResourceBank 很重要

资源数量保存在 `ResourceBankService`，它来自 `autoload/resource_bank_service.gd`，继承当前资源银行逻辑。

核心资源：

- `polluted_water`
- `clean_water`
- `tree_water`
- `life_sprouts`

`ResourceBank` 提供：

- `get_amount()`
- `add_resource()`
- `can_spend()`
- `spend_resource()`
- `clear_resource()`
- `get_save_data()`
- `load_save_data()`

为什么资源银行做成全局服务？

因为资源不应该因为地图节点销毁而丢失。未来从根部地表进入室内、地下或其他区域时，玩家资源仍然应该存在。

为什么还有 `ResourceTransactionHelper`？

因为很多系统都要做“检查资源是否足够”“批量扣除”“批量发放”“格式化成中文文本”。如果每个执行器都自己写一遍，会很快出现重复和不一致。

`ResourceTransactionHelper` 不保存状态，只处理传进来的 `ResourceBank` 和 `ResourceStackDef`。

## 6. 数据定义系统：DefinitionDb 是怎么工作的

`DefinitionDb` 是 Autoload，路径是 `autoload/definition_db.gd`。

它启动时会加载当前项目已经登记的 `.tres`：

- 资源定义
- 交互定义
- 采集规则
- 复苏规则
- 建筑定义
- 净化器定义
- 世界树供水定义
- 世界树阶段定义
- 交互路由表

当前加载方式还是手写路径列表，例如：

```gdscript
const WORLD_TREE_STAGE_DEF_PATHS: Array[String] = [
    "res://data/definitions/world_tree/root_surface_stage_01_dormant.tres",
    "res://data/definitions/world_tree/root_surface_stage_02_awakened.tres",
]
```

这在早期是合理的，因为数据量还小，路径显式更容易发现问题。等数据量变大后，可以改成清单文件、目录扫描，或者由表格生成 manifest。

### 稳定 ID 的意义

项目里很多地方使用 `StringName` ID，例如：

- `simple_purifier`
- `polluted_pool_basic`
- `root_surface_stage_02_awakened`

稳定 ID 的意义是：代码、场景、数据、存档之间用同一个名字对齐。

不要把运行时状态保存成 Resource 或 Node 引用。存档里应该保存：

- 资源 ID 和数量。
- 当前等级。
- 当前阶段 ID。
- 建筑是否修复。
- 复苏是否完成。

这样以后文件路径调整时，存档更容易兼容。

### `.gd` 初始值有什么用

Resource 脚本里的导出变量通常会有默认值。它们的作用是：

- 新建 Resource 时有安全默认值。
- 配置缺字段时不至于完全崩。
- 作为编辑器里创建资源的初始模板。

正式数值应该以 `.tres` 为准。比如净化器等级、阶段消耗、修复费用，后续都优先改 `.tres`。

## 7. UI 是怎么更新的

主要脚本：

- `scripts/world/root_surface_controller.gd`
- `scripts/ui/hud_controller.gd`
- `scripts/ui/rule_text_formatter.gd`
- `scripts/systems/rules/rule_state_provider.gd`

### RootSurfaceController 是胶水层

`RootSurfaceController` 挂在地图根节点上。它负责把地图系统和 UI 接起来：

- 玩家当前交互目标变化，刷新交互提示。
- 资源变化，刷新 HUD 资源行。
- 复苏状态变化，刷新 HUD 复苏行。
- 建筑状态变化，刷新 HUD 建筑行。
- 世界树阶段变化，刷新 HUD 阶段行。
- 反馈变化，刷新 HUD 反馈行。

它不是玩法系统。它的职责是“连接和转发”。

### RuleStateProvider 提供 HUD 规则快照

HUD 不应该自己读一堆 `.tres`。所以我们做了 `RuleStateProvider`。

它把当前规则整理成字典：

- 当前采集产出。
- 当前净化器等级、输入、输出、升级消耗。
- 当前世界树供水输入输出。
- 当前世界树阶段、下一阶段消耗。

HUD 只负责显示。

设计思维：UI 不直接执行玩法，也不直接决定规则。UI 是观察者和呈现层。

## 8. EventBus、信号和直接引用怎么选

你之前问过：为什么不把交互行为都写进 signal bus？

当前项目的答案是：

- EventBus 只广播已经发生的领域事件。
- 交互执行不放进 EventBus。
- 具体玩法交给 ActionExecutor。

### 适合 EventBus 的事

- `resources_changed`
- `day_changed`
- `feedback_message_changed`
- `world_tree_stage_changed`

这些都是“已经发生了，别人想听就听”。

### 不适合 EventBus 的事

- “玩家按了 E，该执行哪个玩法？”
- “净化器应该扣多少污水？”
- “建筑修复前置条件是什么？”

这些是需要返回成功或失败、需要检查条件、需要消耗资源的玩法命令。它们应该走明确的执行器，而不是丢到总线上让谁都可能处理。

简单说：

- EventBus 适合广播结果。
- Dispatcher + Executor 适合执行命令。

## 9. Autoload 和地图局部系统的边界

### 当前适合 Autoload 的系统

- `DefinitionDb`：静态定义库，全项目都要查。
- `ResourceBankService`：资源跨地图保存。
- `GameClockService`：天数跨地图保存。
- `FeedbackService`：最新反馈全局可见。
- `RuntimeInstanceIdService`：动态实例 ID 不应重复。
- `InteractionRegistryService`：交互物动态注册入口。
- `EventBus`：全局事件广播。

### 当前适合地图局部节点的系统

- `BuildingState`：当前只管根部地表的净化池废墟。
- `RestorationState`：当前只管根部地表首片复苏。
- `WorldTreeStageState`：当前挂在根部地表正式场景中，后续是否提升为全局要看多地图阶段设计。
- 各种 ActionExecutor：当前服务当前地图交互流程。

设计思维：不要因为 Autoload 方便，就把所有东西做成全局。全局服务越多，未来越难重置、读档和测试。

## 10. 当前项目目录怎么读

推荐你按这个顺序看：

```text
project.godot
docs/README.md
docs/tutorial/WorldTree_项目教程.md
docs/tech/启动链说明.md
docs/tech/当前运行时架构.md
scenes/app/main.tscn
scenes/world/root_surface/root_surface_formal.tscn
scripts/world/root_surface_controller.gd
scripts/actors/player/player_interactor.gd
scripts/components/interactable_comp.gd
scripts/components/facility_comp.gd
autoload/config_db.gd
autoload/interaction_service.gd
scripts/systems/interactions/interaction_dispatcher.gd
scripts/systems/interactions/handlers/collect_handler.gd
scripts/components/item_container_comp.gd
scripts/interactables/interaction_area.gd（旧链路，迁移期间参考）
scripts/world/water_loop_state.gd
scripts/systems/interactions/interaction_router.gd（旧链路）
scripts/systems/interactions/interaction_action_dispatcher.gd（旧链路）
scripts/systems/*/*_action_executor.gd（旧链路）
autoload/definition_db.gd
data/definitions/**/*.tres
```

文件夹职责：

- `autoload/`：全局服务。
- `data/definitions/`：静态数据配置。
- `docs/`：设计、技术、资产、教程、进度。
- `scenes/`：Godot 节点树。
- `scripts/core/`：通用基础类型和 ID。
- `scripts/definitions/`：Resource 数据结构。
- `scripts/systems/`：玩法系统和执行器。
- `scripts/world/`：地图控制和地图局部逻辑。
- `scripts/ui/`：UI 控制。
- `assets/`：美术资源和 TileSet。
- `tools/`：验证、生成、导入等开发工具。

## 11. 如果要新增内容，应该从哪里下手

### 新增一种资源

通常要改：

1. `scripts/core/game_ids.gd` 增加资源 ID。
2. `scripts/definitions/resource_def.gd` 一般不用改，除非字段不够。
3. `data/definitions/resources/` 新增 `.tres`。
4. `autoload/definition_db.gd` 加入路径。
5. `ResourceBank` 是否要保存这种资源，需要单独判断。

注意：不是所有资源都必须进 HUD，也不是所有资源都必须在 `ResourceBank` 里写固定字段。等资源种类变多时，`ResourceBank` 可能要从固定字段改成 Dictionary。

### 新增一个交互物

通常要改：

1. 在 Luban facility catalog 中建立设施或世界对象 ID。
2. 在 interaction 配置中填写 slot、cmd、action 和 prompt。
3. `scenes/interactables/` 新增场景，组合 `FacilityComp` 与 `InteractableComp`。
4. 已有 action 直接复用 Handler；新 action 才扩展 `InteractAct` 并新增 Handler。
5. 在 `InteractionService` 注册新 Handler。
6. 在地图场景里实例化交互物并配置稳定实例 ID。
7. 增加预检和正式执行集成测试。

### 新增净化器等级

通常只改：

1. `data/definitions/purifiers/simple_purifier.tres`

如果新等级只是不同输入输出和特殊效果配置，不应该改 `PurifierActionExecutor`。

只有当出现新的效果类型，而且执行器需要真的执行它时，才扩展代码。

### 新增世界树阶段

通常要改：

1. `data/definitions/world_tree/` 新增阶段 `.tres`。
2. 前一阶段的 `next_stage_id` 指向新阶段。
3. `autoload/definition_db.gd` 的世界树阶段路径列表加入新文件。
4. 如果阶段解锁了新系统，再让对应系统读取阶段状态。

### 新增 HUD 显示

先问这个信息属于哪种：

- 是资源数量：从 `ResourceBankService` 或状态快照来。
- 是规则说明：从 `RuleStateProvider` 来。
- 是一次性交互反馈：从 `FeedbackService` 来。
- 是目标引导：后续应进入正式目标面板系统。

不要让 HUD 自己执行玩法，也不要让 HUD 自己改资源。

## 12. 当前代码里的设计思维

### 先完成可玩闭环，再逐步拆系统

早期项目最怕一开始就抽象过度。WorldTree 当前做法是：

1. 先让污水、淡水、供水、睡觉、复苏、修复能玩。
2. 再把库存、净化器、建筑、复苏、世界树阶段逐步拆成独立系统。
3. 每拆一块都保持原闭环不坏。

这就是从原型推进到正式项目的常见方式。

### 数据和逻辑分离

代码负责“怎么读规则、怎么执行通用流程”。
`.tres` 负责“这一条规则具体是多少”。

好处：

- 改数值不需要翻执行器。
- 后续可以用表格生成 `.tres`。
- 同一个执行器能服务多种配置。

### 稳定 ID 比节点引用更适合长期维护

场景节点会移动，Resource 路径可能改，节点名也可能调整。稳定 ID 更适合跨系统沟通和存档。

例如：

```text
simple_purifier
root_surface_stage_02_awakened
purification_basin_ruin_01
```

### 运行时状态和静态定义分开

静态定义：

- 净化器有哪些等级。
- 世界树阶段要消耗什么。
- 建筑修复成本是什么。

运行时状态：

- 当前净化器等级是多少。
- 当前世界树阶段是哪一个。
- 某座建筑是否已修复。
- 玩家现在有多少资源。

这两者不能混在一起。混在一起会导致改数值、读档、生成多个实例都变麻烦。

### 执行器返回 ActionResult

交互执行不是简单发信号就结束。它可能成功，也可能失败，失败时还要告诉玩家原因。

所以执行器使用 `ActionResult` 返回结果。未来做自动化测试、目标系统、音效反馈时，这会比散乱的 `print()` 更可靠。

## 13. 当前还不够正式的地方

这些不是错误，而是下一阶段自然会推进的部分：

- 还没有正式存档落盘。
- 夜晚结算还留在 `WaterLoopState`，未来应拆出正式结算系统。
- 目标引导还不是正式目标面板。
- `ResourceBank` 目前仍是固定四种资源，资源种类变多后可能要字典化。
- `DefinitionDb` 当前手写路径列表，数据量变大后可改为清单或表格生成。
- 正式美术资源不足，地图和交互物仍有大量工程占位。
- 自动化玩法测试还没建立。

理解这些边界很重要：不要把“当前还没做完”误解成“架构方向错了”。

## 14. 后续问答建议

为了方便你和我继续围绕项目问答，可以按下面这些方式提问。

### 想理解代码时

可以问：

- “从玩家按 E 到资源变化，逐行带我看一遍。”
- “`InteractionRouter` 和 `InteractionActionDispatcher` 的区别是什么？”
- “为什么这个状态放 Autoload，那个状态放场景节点？”
- “这个 `.tres` 是哪个系统读取的？”

### 想改功能时

可以问：

- “我要新增一个露水收集器，要改哪些文件？”
- “我要让世界树第三阶段解锁根下入口，怎么设计？”
- “我要把净化器升级到 5 级，应该只改数据还是改代码？”
- “我要做目标面板，应该接哪些状态？”

### 看到报错时

可以问：

- “这个报错属于启动链、场景引用、Resource 还是脚本类型问题？”
- “为什么 Godot 说 class hides an autoload singleton？”
- “为什么 `.tres` 有 UID fallback warning，严重吗？”
- “为什么单独打开地图场景会找不到 HUD？”

### 做代码审查时

可以问：

- “这次改动有没有把玩法写死？”
- “这个系统有没有不该持有的状态？”
- “这个 Resource 设计后续能不能从 Excel 生成？”
- “这个节点路径未来会不会太脆？”

## 15. 一句话总结当前架构

当前 WorldTree 的正式生产基线可以这样理解：

玩家和交互物负责产生交互上下文，路由系统把交互翻译成 action，执行器按 `.tres` 数据修改全局资源和局部状态，控制器把状态变化推给 HUD，Autoload 保存跨场景服务，地图场景保存当前区域的局部系统。

这就是目前项目的骨架。后续我们加存档、目标面板、更多建筑、更多世界树阶段和正式资产时，都应该尽量顺着这条骨架扩展，而不是回到一个巨型脚本里堆逻辑。
