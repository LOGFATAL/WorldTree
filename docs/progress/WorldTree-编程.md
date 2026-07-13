# WorldTree-编程 进度文档

线程名：WorldTree-编程
角色：Godot 4.7 游戏工程师 / GDScript 架构师 / Gameplay Systems Engineer / 交互系统设计 / 工具与资源管线工程师
最后更新：2026-07-13

## 当前角色与决策边界

- 编程线程负责把已确认的玩家体验目标补全为无歧义的状态机、事务规则、异常边界、工程架构和自动测试。
- 鼠标物品转移、容器权限、设施 UI 操作、输入映射等与运行时实现高度耦合的交互系统，由编程线程直接完成设计与实现。
- 玩法线程负责世界观语义、玩法目标、成长节奏、数值平衡和跨系统体验取舍；相关决策发生变化时，由编程线程同步技术实现。
- 不要求每一个交互细节都先转交玩法线程；只有影响核心玩法取舍或需要策划确认的分歧点再进行跨线程复核。

## 尺度重置提示

2026-06-08 起，生产基础逻辑格从 `96x96` 改回 `32x32`。玩家站立帧目标已锁定为 `32x64 px`。本文档中较早出现的 `96px` cell 和 `96x160` 角色记录均视为历史记录；正式 TileMapLayer、碰撞、导入规格应以 `WORLD_TREE_TILE_SCALE_SPEC.md` 的 32px 基线为准。

## 当前工程状态

- 项目根目录：`C:/Users/LOGFATAL/Documents/WorldTree`
- 旧项目来源：`C:/Users/LOGFATAL/Documents/New project 2`
- 当前 Godot 版本目标：Godot 4.6，PC Windows / Linux，中文优先。
- 主场景：`res://scenes/mvp_blockout.tscn`
- 当前可玩原型仍是 MVP blockout：概念图 underlay + 绘制型地图反馈 + 简单 Node2D 玩家控制。
- 已有第一闭环：移动、交互、采污水、净化为淡水、世界树供水、树屋睡觉推进昼夜、清晨复苏反馈、根下遗迹入口提示、F1 debug overlay、F2 HUD。
- 当前尚未进入正式 TileMapLayer 地图阶段；新生产基线已改回 `32x32` cell，`2048x1024` 视窗目标下的镜头 framing 需要重新验证。

## 本线程已读取 / 继承文件

- `MIGRATION_FROM_OLD_PROJECT.md`
- `WORLD_TREE_PROJECT_PROGRESS_SUMMARY.md`
- `WORLD_TREE_MVP_MAP_BLOCKOUT.md`
- `project.godot`
- `scenes/mvp_blockout.tscn`
- `scripts/world_tree_mvp_blockout.gd`
- `scripts/player_controller.gd`
- `docs/systems/资源经济系统.md`
- `docs/systems/昼夜与夜晚结算系统.md`
- `docs/systems/世界树复苏阶段.md`

## 已验证内容

- 文件级验证：
  - `project.godot` 指向 `res://scenes/mvp_blockout.tscn`。
  - `scenes/mvp_blockout.tscn` 存在。
  - `scripts/world_tree_mvp_blockout.gd` 存在。
  - `scripts/player_controller.gd` 存在。
  - `assets/concepts/world_tree_mvp_opening_area_v2.png` 存在。
  - `assets/characters/player_sapling_v2_map_readable/preview_player_sapling_v2_96x160_temp_nearest.png` 存在，但只是历史比例占位；正式玩家站立帧目标已改为 `32x64 px`，需要替换或重做资源后再验证场景 offset。
- `project.godot` 已设置：
  - `config/features=PackedStringArray("4.6", "Forward Plus")`
  - 视口尺寸 `2048x1024`
  - `window/stretch/mode="viewport"`
  - 默认纹理过滤 nearest
  - 2D pixel snap 开启。
- 当前 shell 未找到 `godot` 或 `godot4` 命令，因此 Godot 编辑器级启动、运行和脚本解析验证尚未完成。

## 现有脚本风险

`scripts/world_tree_mvp_blockout.gd` 当前承担了过多职责：

- MVP 玩法状态：天数、污水、淡水、世界树储水、复苏状态、入口状态。
- 交互点数据：污水池、净化器、供水点、床铺、废弃净水池。
- 交互行为：采集、净化、供水、睡觉、遗迹反馈。
- 碰撞逻辑：硬编码 `_blocking_rects()`。
- 地图绘制：地表、复苏区、石路、水体、树、根、树屋、净化器、废墟、HUD。
- 引导文本和调试显示。

主要风险：

- 后续接入资源、建筑、小人、区域复苏、天气时会继续膨胀成巨型脚本。
- 交互点、资源转换和复苏事件都是硬编码，不利于玩法线程输出规则后落成数据接口。
- 碰撞矩形和视觉绘制耦合在世界脚本中，迁移到 TileMapLayer / Area2D / CollisionShape2D 时需要小心保留可玩路线。
- 当前 `player_controller.gd` 直接询问 world 的 `get_walk_position()` 和 `try_interact()`，适合原型，但正式化时需要稳定交互接口。
- 场景中 `Player/Visual` 位置存在异常大偏移，后续进入编辑器验证时需要确认视觉是否按预期显示。

## 推荐架构

短期目标不是大重构，而是用小步抽出可扩展系统骨架，保持现有 MVP 行为不变。

建议拆分顺序：

1. 资源与库存
   - 新建轻量 `Inventory` / `ResourceWallet` 逻辑，先只覆盖 `polluted_water`、`clean_water`、`tree_water`。
   - 资源 ID 使用文档中的主题资源名，避免后续再从通用金币/木石体系返工。
2. 交互点数据
   - 把 `_interaction_points` 从巨型脚本抽为可数据化结构。
   - 第一阶段可用脚本常量或 Resource，后续再转成场景中的 `Area2D` + Resource 配置。
3. 水处理与世界树供水
   - 净化器只处理“输入资源 -> 输出资源”的转换。
   - 世界树供水只接收淡水并记录今日/累计吸收，不直接决定全部复苏结果。
4. 昼夜与夜晚结算
   - 保留“睡觉触发”。
   - 建立稳定结算入口：世界树吸收 -> 阶段/复苏判断 -> 清晨反馈。
5. 复苏状态
   - 把 `revived` / `root_cellar_revealed` 归入世界树进度或区域复苏状态。
   - 后续可驱动 TileMapLayer 替换、入口显隐、资源点变化。

推荐保留的原型边界：

- 先不做完整实时钟。
- 先不做复杂背包 UI。
- 先不做天气、NPC、小人 AI。
- 先不拆美术 underlay，除非要验证 TileMapLayer 路线。

## 近期任务队列

优先级 P0：

- 做一次 Godot 编辑器级启动验证：确认主场景能打开、脚本无 Godot 4.6 解析错误、玩家视觉位置正确。
- 在不改变玩法表现的前提下，为 MVP 水循环建立第一层系统边界：资源库存、交互点数据、水处理、供树、夜晚结算。

优先级 P1：

- 给当前闭环补最小自动化测试或可运行验证脚本：模拟采水 -> 净化 -> 供树 -> 睡觉后，断言天数、资源、复苏状态和入口状态。
- 把硬编码交互点整理成稳定 ID 表，和 `WORLD_TREE_MVP_MAP_BLOCKOUT.md` 中的 MVP Interaction IDs 对齐。
- 明确 `Player` 场景结构和 `32x64` sprite pivot / offset，避免资源线程替换角色图时位置漂移。

优先级 P2：

- 规划从绘制型 blockout 迁移到 TileMapLayer 的最小路线。
- 为第一处建筑修复目标 `old_basin_ruin_01` 预留接口。
- 为阶段 2 的枝管家 / 第一个嫩枝小人预留系统入口，但不提前实现 AI。

## 测试 / 验收方式

文件级验收：

- `project.godot` 主场景路径存在。
- 场景中所有 `res://` 外部资源存在。
- 核心脚本路径存在。

Godot 级验收：

- Godot 4.6 能打开项目。
- 主场景能运行。
- 无脚本解析错误。
- 玩家显示位置、缩放和碰撞需要按 `32px` cell 与 `32x64` 角色目标重新验收；临时 `96x160` 占位角色只能作为历史比例对照。

玩法闭环验收：

- WASD / 方向键移动有效。
- E / Space 采集污水。
- 净化器能把污水转成淡水。
- 世界树供水点能接收淡水。
- 树屋床铺能进入夜晚结算并推进天数。
- 供水后睡觉会触发复苏反馈和根下遗迹入口提示。
- 未供水睡觉不会错误触发复苏。
- F1 / F2 切换仍可用。

架构验收：

- 拆分后原有 MVP 行为不退化。
- 数据规则不继续散落在绘制函数里。
- 玩法线程输出的新规则能落到 Resource / 数据表 / 场景接口，而不是继续写进巨型脚本。

## 与总控线程同步点

- 本线程负责 Godot 代码、脚本架构、交互接口、资源管线接入判断和验证方法。
- 资产线程输出资源后，本线程需要检查导入设置、尺寸、pivot、碰撞/遮挡和 TileMapLayer 使用方式。
- 玩法线程输出资源、建筑、小人、昼夜、区域复苏规则后，本线程优先转成数据/Resource/场景接口。
- 当前最需要总控确认的工程推进点：是否先做 Godot 启动验证，再开始水循环系统骨架拆分。


## 2026-07-03 更新：从零重建新入口

用户明确决定：旧 `scenes/mvp_blockout.tscn` 不再作为新工程基础，只保留为参考资料。

本次已完成：

- 落盘最终目录结构蓝图：`docs/tech/项目目录结构蓝图.md`。
- 创建 MVP 最小目录骨架：
  - `autoload/`
  - `data/definitions/resources/`
  - `data/definitions/interactions/`
  - `data/balance/`
  - `scenes/app/`
  - `scenes/world/root_surface/`
  - `scenes/actors/player/`
  - `scenes/interactables/`
  - `scenes/ui/`
  - `scripts/core/`
  - `scripts/definitions/`
  - `scripts/actors/player/`
  - `scripts/interactables/`
  - `scripts/world/`
  - `scripts/ui/`
- 新建启动入口：
  - `scenes/app/boot.tscn`
  - `scripts/core/boot.gd`
  - `scenes/app/main.tscn`
- `project.godot` 的 `run/main_scene` 已从旧 blockout 改为 `res://scenes/app/boot.tscn`。

验证状态：

- 文件级验证通过：新文档、新目录、新场景和新脚本都存在。
- `project.godot` 已确认指向 `res://scenes/app/boot.tscn`。
- `boot.tscn` 已确认引用 `res://scripts/core/boot.gd`。
- `boot.gd` 已确认指向 `res://scenes/app/main.tscn`。
- 当前 shell 仍未找到 `godot` / `godot4` 命令，因此尚未做 Godot 编辑器级启动验证。

下一步建议：

- 第 3 步：新建 `scenes/world/root_surface/root_surface_mvp.tscn`。
- 第一版只做干净地图容器：`RootSurfaceMvp`、`Ground`、`Interactables`、`Actors`、`Debug`。
- 暂不接旧 underlay，暂不做正式 TileMap，先让 `main.tscn` 可以挂载根部地表 MVP 场景。
## 2026-07-03 更新：第 3 步根部地表场景容器

本次已完成：

- 新建 `scenes/world/root_surface/root_surface_mvp.tscn`。
- 场景根节点为 `RootSurfaceMvp`。
- 第一版节点结构：
  - `Ground`
  - `Interactables`
  - `Actors`
  - `CameraRig/Camera2D`
  - `Debug`
- 更新 `scenes/app/main.tscn`，在 `WorldRoot` 下实例化 `RootSurfaceMvp`。

验证状态：

- 文件级验证通过：`root_surface_mvp.tscn` 存在。
- `main.tscn` 已确认引用 `res://scenes/world/root_surface/root_surface_mvp.tscn`。
- `main.tscn` 中已确认存在 `WorldRoot/RootSurfaceMvp` 实例。
- 当前 shell 仍未找到 `godot` / `godot4` 命令，因此尚未做 Godot 编辑器级启动验证。

下一步建议：

- 第 4 步：创建新的玩家场景 `scenes/actors/player/player.tscn`。
- 先用 `CharacterBody2D`、`CollisionShape2D`、占位 `ColorRect` 或 `Sprite2D` 建立最小可移动玩家。
- 再把玩家实例挂到 `RootSurfaceMvp/Actors` 下。
## 2026-07-04 更新：第 4 步最小玩家场景

本次已完成：

- 新建 `scripts/actors/player/player_controller.gd`。
- 新建 `scenes/actors/player/player.tscn`。
- 玩家根节点为 `CharacterBody2D`。
- 玩家场景包含：
  - `Visual`：临时 `Polygon2D` 占位视觉。
  - `CollisionShape2D`：临时 `CapsuleShape2D` 碰撞。
- `player_controller.gd` 已实现最小移动：
  - `WASD`
  - 方向键
  - `speed` 导出变量
  - `facing_direction` 记录最后移动方向
- `scenes/world/root_surface/root_surface_mvp.tscn` 已在 `Actors` 下实例化玩家，出生位置暂为 `Vector2(512, 512)`。

验证状态：

- 红灯检查通过：实现前玩家场景、脚本和地图引用均不存在。
- 文件级绿灯验证通过：
  - `player.tscn` 引用 `res://scripts/actors/player/player_controller.gd`。
  - `player.tscn` 根节点为 `CharacterBody2D`。
  - `player.tscn` 含 `Visual` 与 `CollisionShape2D`。
  - `root_surface_mvp.tscn` 引用 `res://scenes/actors/player/player.tscn`。
  - `root_surface_mvp.tscn` 在 `Actors` 下实例化 `Player`。
- 当前 shell 仍未找到 `godot` / `godot4` 命令，因此尚未做 Godot 编辑器级移动验证。

下一步建议：

- 第 5 步：建立最小交互区域 `scenes/interactables/interaction_area.tscn` 和 `scripts/interactables/interaction_area.gd`。
- 玩家脚本下一步再拆出 `player_interactor.gd`，让玩家能检测附近交互点并按 `E / Space` 触发。
## 2026-07-04 更新：第 5 步最小交互区域

本次已完成：

- 新建 `scripts/interactables/interaction_area.gd`。
- 新建 `scenes/interactables/interaction_area.tscn`。
- 新建 `scripts/actors/player/player_interactor.gd`。
- 更新 `scenes/actors/player/player.tscn`：
  - 新增 `InteractionDetector`，类型为 `Area2D`。
  - `InteractionDetector` 使用 `CircleShape2D` 作为临时交互检测范围。
- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`：
  - 在 `Interactables` 下实例化 `TestInteraction`。
  - 测试交互点使用 `debug_test_interaction` 作为 `interaction_id`。

实现边界：

- `InteractionArea` 只负责通用交互入口：`interaction_id`、显示名、提示文本、是否可用、触发信号。
- `PlayerInteractor` 只负责检测附近交互点、选择最近目标，并在 `E / Space` 按下时调用目标的 `interact()`。
- 本步不写死污水池、净化器、供树、睡觉等玩法逻辑。
- 代码中已加入中文注释，注释只解释当前阶段的设计意图和职责边界。

验证状态：

- 红灯检查通过：实现前交互场景、交互脚本、玩家交互检测器和地图测试点均不存在。
- 文件级绿灯验证通过：
  - `interaction_area.tscn` 引用 `res://scripts/interactables/interaction_area.gd`。
  - `player.tscn` 引用 `res://scripts/actors/player/player_interactor.gd`。
  - `player.tscn` 存在 `InteractionDetector`。
  - `root_surface_mvp.tscn` 引用 `res://scenes/interactables/interaction_area.tscn`。
  - `root_surface_mvp.tscn` 存在 `Interactables/TestInteraction`。
- 当前 shell 仍未找到 `godot` / `godot4` 命令，因此尚未做 Godot 编辑器级交互验证。

下一步建议：

- 第 6 步：加入最小 HUD 或 DebugLabel，用来显示当前附近交互点提示。
- 或者先做 Godot 编辑器级启动验证，确认玩家能移动、能走到测试点、按 `E / Space` 能在输出面板看到 `[交互] debug_test_interaction triggered by Player`。
## 2026-07-04 更新：交互初版审查修正

根据用户审查反馈，本次修正：

- `player.tscn` 中玩家本体碰撞节点从 `CollisionShape2D` 改名为 `BodyCollisionShape`。
- `player.tscn` 中交互检测碰撞节点从 `CollisionShape2D` 改名为 `InteractionDetectionShape`。
- `player_controller.gd`、`player_interactor.gd`、`interaction_area.gd` 补充中文职责注释。

当前取舍说明：

- 交互触发入口暂时放在 `PlayerInteractor`，不直接塞进全局 `signal_bus`。
- 后续可以加入 `EventBus`，但建议只广播“已经发生的领域事件”，不要让它接管玩家附近目标检测这种局部行为。
## 2026-07-04 更新：函数级中文注释补全

根据用户要求，本次补充：

- `player_controller.gd`：每个函数增加中文职责说明和形参说明。
- `player_interactor.gd`：每个函数增加中文职责说明和形参说明。
- `interaction_area.gd`：每个函数增加中文职责说明和形参说明。

验证状态：

- 已通过文件级检查确认所有 `func` 前方都有中文说明。
- 已通过文件级检查确认所有函数注释包含 `形参` 说明。
- 本次只修改注释，不改变运行逻辑。
## 2026-07-04 更新：信号与变量中文注释补全

根据用户要求，本次补充：

- `player_controller.gd`：补充 `speed` 与 `facing_direction` 的中文说明。
- `player_interactor.gd`：补充所有信号和成员变量的中文说明。
- `interaction_area.gd`：补充信号、导出变量和交互参数含义的中文说明。

验证状态：

- 已通过文件级检查确认所有 `signal`、`@export`、`@export_multiline`、`var` 前方都有中文说明。
- 本次只修改注释，不改变运行逻辑。
## 2026-07-04 更新：第 6 步最小交互提示 UI

本次已完成：

- 新建 `scripts/ui/interaction_prompt_controller.gd`。
- 新建 `scenes/ui/interaction_prompt.tscn`。
- 新建 `scripts/world/root_surface_controller.gd`。
- 更新 `scenes/app/main.tscn`：
  - 在 `UiRoot` 下实例化 `InteractionPrompt`。
- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`：
  - 为 `RootSurfaceMvp` 挂载 `root_surface_controller.gd`。

实现边界：

- `InteractionPrompt` 只负责显示或隐藏当前交互提示文本。
- `RootSurfaceController` 只负责连接 `Player/InteractionDetector` 的 `active_interactable_changed` 信号到 `InteractionPrompt`。
- 本步不接资源、水循环、任务或正式 HUD。

验证状态：

- 红灯检查通过：实现前提示 UI 和地图控制脚本均不存在。
- 文件级绿灯验证通过：
  - `interaction_prompt.tscn` 引用 `interaction_prompt_controller.gd`。
  - `main.tscn` 在 `UiRoot` 下实例化 `InteractionPrompt`。
  - `root_surface_mvp.tscn` 引用并挂载 `root_surface_controller.gd`。
  - `root_surface_controller.gd` 默认连接 `Actors/Player/InteractionDetector` 与 `../../UiRoot/InteractionPrompt`。
- 当前 shell 仍未找到 `godot` / `godot4` 命令，因此尚未做 Godot 编辑器级提示显示验证。

下一步建议：

- 优先做 Godot 编辑器级启动验证：确认新入口、地图、玩家、交互点和提示 UI 都能正常运行。
- 若暂时无法运行 Godot，则下一步可继续做最小资源库存和测试交互逻辑，但风险会高于先验证场景。
## 2026-07-04 更新：RootSurfaceController 作用域报错修复

问题：

- Godot 报错：`Identifier "active_interactable" not declared in the current scope.`
- 根因是 `active_interactable` 在 `if _player_interactor.has_method("get_active_interactable"):` 内声明，但调用 `_on_active_interactable_changed(active_interactable)` 的缩进落在 `if` 外，变量离开块作用域后不可见。

修复：

- 调整 `scripts/world/root_surface_controller.gd` 第 36 行缩进，让 `_on_active_interactable_changed(active_interactable)` 与变量声明处于同一个 `if` 块内。

验证状态：

- 文件级检查通过：第 35 行变量声明和第 36 行调用现在同属 `if` 块。
- 当前 shell 仍未找到 `godot` / `godot4` 命令，因此需在 Godot 编辑器中重新运行确认解析错误消失。
## 2026-07-04 更新：第 7 步 MVP 交互点布置

本次已完成：

- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`。
- 移除临时 `TestInteraction` / `debug_test_interaction`。
- 在 `Interactables` 下布置四个 MVP 交互点：
  - `PollutedPool01`：`polluted_pool_01`，提示“按 E / Space 采集污水”。
  - `SimplePurifier01`：`simple_purifier_01`，提示“按 E / Space 净化污水”。
  - `WorldTreeFeedPoint`：`world_tree_feed_point`，提示“按 E / Space 交付淡水”。
  - `TreehouseBed`：`treehouse_bed`，提示“按 E / Space 睡觉”。

实现边界：

- 本步只替换交互点数据和场景实例。
- 暂不实现污水、淡水、供树、睡觉结算的资源逻辑。
- 四个交互点仍复用 `interaction_area.tscn` 和 `interaction_area.gd`。

验证状态：

- 红灯检查通过：实现前只有 `TestInteraction`，四个 MVP 交互点不存在。
- 文件级绿灯验证通过：四个交互点 ID、显示名和提示文本均已写入场景。
- 文件级检查确认旧 `TestInteraction` / `debug_test_interaction` 已移除。
- 当前 shell 仍未找到 `godot` / `godot4` 命令，因此尚未做 Godot 编辑器级交互点切换验证。

下一步建议：

- 第 8 步：新增最小 MVP 状态控制器，监听四个交互点的 `interacted` 信号，实现采污水、净化、供树、睡觉推进天数的本地状态。
## 2026-07-04 更新：第 8 步 MVP 水循环本地状态

本次已完成：

- 新建 `scripts/world/mvp_water_loop_state.gd`。
- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`：
  - 新增 `MvpWaterLoopState` 节点。
  - `MvpWaterLoopState` 挂载 `res://scripts/world/mvp_water_loop_state.gd`。
- `MvpWaterLoopState` 会扫描 `Interactables` 子节点，并连接它们的 `interacted` 信号。
- 已实现四个 MVP 交互 ID 的本地状态逻辑：
  - `polluted_pool_01`：污水 +1。
  - `simple_purifier_01`：污水 -1，淡水 +1；污水不足时输出提示。
  - `world_tree_feed_point`：淡水 -1，世界树储水 +1；淡水不足时输出提示。
  - `treehouse_bed`：天数 +1；若世界树储水大于 0，则触发复苏和根下入口显现。

实现边界：

- 当前状态只保存在 `MvpWaterLoopState` 节点内，尚未进入全局资源服务或存档。
- 当前反馈通过 `print()` 和 `feedback_message_changed` 信号输出，尚未接入正式 HUD。
- 所有信号、变量、函数均已按当前注释规范补充中文说明和形参说明。

验证状态：

- 红灯检查通过：实现前 `mvp_water_loop_state.gd` 和 `MvpWaterLoopState` 节点均不存在。
- 文件级绿灯验证通过：脚本、节点、四个交互 ID 分发逻辑、信号和注释均存在。
- 发现正在运行的 Godot 可执行文件：`D:/Godot/Godot_v4.7-stable_win64.exe`。
- 已用 Godot 4.7 headless 执行：`--headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`，退出码为 0。
- 注意：项目目标仍是 Godot 4.6；本次 4.7 headless 只能证明当前脚本和场景在 4.7 下可加载运行到启动阶段，不等同于 4.6 兼容验证。

下一步建议：

- 第 9 步：把 `MvpWaterLoopState.feedback_message_changed` 和 `inventory_changed` 接到一个简单 HUD，让玩家在画面上看到天数、污水、淡水、世界树储水和交互反馈。
## 2026-07-04 更新：第 9 步 MVP HUD

本次已完成：

- 新建 `scripts/ui/mvp_hud_controller.gd`。
- 新建 `scenes/ui/mvp_hud.tscn`。
- 更新 `scripts/world/root_surface_controller.gd`：
  - 新增 `water_loop_state_path`。
  - 新增 `mvp_hud_path`。
  - 连接 `MvpWaterLoopState.inventory_changed` 到 `MvpHud.update_inventory()`。
  - 连接 `MvpWaterLoopState.revival_state_changed` 到 `MvpHud.update_revival_state()`。
  - 连接 `MvpWaterLoopState.feedback_message_changed` 到 `MvpHud.update_feedback_message()`。
- 更新 `scenes/app/main.tscn`：
  - 在 `UiRoot` 下实例化 `MvpHud`。
  - 保留 `InteractionPrompt`。

HUD 当前显示：

- 当前天数。
- 污水数量。
- 淡水数量。
- 世界树储水数量。
- 复苏状态。
- 根下入口状态。
- 最新中文反馈。

实现边界：

- 本步只做 MVP HUD，不做正式 UI 框架。
- HUD 直接监听 MVP 本地状态，后续正式化时可改接资源服务和世界树进度服务。
- 所有新增脚本的变量、函数、形参均已补中文注释。

验证状态：

- 红灯检查通过：实现前 `mvp_hud.tscn`、`mvp_hud_controller.gd` 和 HUD 连接均不存在。
- 文件级绿灯验证通过：HUD 场景、脚本、Main 挂载和 RootSurfaceController 信号连接均存在。
- 已用 Godot 4.7 headless 执行：`--headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`，退出码为 0。
- 注意：项目目标仍是 Godot 4.6；本次 4.7 headless 只能证明当前脚本和场景在 4.7 下可加载运行到启动阶段，不等同于 4.6 兼容验证。

下一步建议：

- 做一次人工编辑器运行验证：移动到四个交互点，确认提示文本、HUD 数值和水循环反馈是否按预期变化。
- 如果人工验证通过，再做第 10 步：为复苏状态添加最小视觉反馈，例如显示/隐藏一个 `RevivalPatch` 占位节点和 `RootCellarEntrance` 占位节点。
## 2026-07-04 更新：建筑修复 MVP 与最小资源银行

本次已完成：

- 新建 `scripts/systems/resources/mvp_resource_bank.gd`。
- `MvpResourceBank` 统一管理 MVP 当前资源：
  - `polluted_water`：污水。
  - `clean_water`：淡水。
  - `tree_water`：世界树今日储水。
  - `life_sprouts`：生命芽。
- 更新 `scripts/world/mvp_water_loop_state.gd`：
  - 水循环规则继续留在 `MvpWaterLoopState`。
  - 资源数量改由 `MvpResourceBank` 读写。
  - 第一次世界树吸收淡水并复苏后，奖励 `life_sprouts +1`。
  - 新增交互 ID：`purification_basin_ruin_01`。
  - 净化池废墟修复需要 `life_sprouts 1`。
  - 修复后净化器效果从 `1 污水 -> 1 淡水` 提升为 `1 污水 -> 2 淡水`。
- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`：
  - 新增 `MvpResourceBank` 节点。
  - 新增 `PurificationBasinRuin01` 交互点。
- 更新 `scripts/world/root_surface_controller.gd`：
  - 接入新的 5 参数 `inventory_changed`。
  - 接入 `building_state_changed`。
  - 初始 UI 状态改为通过 `get_inventory_state()`、`get_revival_state()`、`get_building_state()` 获取。
- 更新 `scripts/ui/mvp_hud_controller.gd` 与 `scenes/ui/mvp_hud.tscn`：
  - HUD 显示生命芽数量。
  - HUD 显示净化池修复状态和当前净化效率。

当前可玩闭环：

1. 污水池采集污水。
2. 简易净化器把污水净化成淡水。
3. 世界树供水点接收淡水。
4. 树屋睡觉推进夜晚结算。
5. 第一次成功供水后复苏并获得生命芽。
6. 到净化池废墟交互，消耗生命芽修复。
7. 修复后净化器产出提升为每次 2 淡水。

验证状态：

- 文件级检查通过：
  - `root_surface_mvp.tscn` 已引用 `res://scripts/systems/resources/mvp_resource_bank.gd`。
  - `root_surface_mvp.tscn` 已存在 `MvpResourceBank` 节点。
  - `root_surface_mvp.tscn` 已存在 `PurificationBasinRuin01`，交互 ID 为 `purification_basin_ruin_01`。
  - HUD 场景已存在 `BuildingLabel`。
  - 新增和修改的 GDScript 中，信号、导出变量、成员变量、函数均有中文注释；函数注释包含形参说明。
- Godot 级加载验证：
  - 使用 `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5` 运行，退出码为 0。
  - 注意：项目目标仍是 Godot 4.6；本次 4.7 headless 只能证明当前脚本和场景在 4.7 下可加载启动，不等同于 4.6 兼容验证。

下一步建议：

- 做一次人工编辑器运行验证：移动到五个交互点，确认提示、HUD 和修复后净化效率是否符合预期。
- 验证通过后，下一步可以把交互点从“只靠 interaction_id 分发”推进到“InteractionArea 挂 Resource 定义”，让玩法规则逐步数据化。
## 2026-07-04 更新：建筑配置 Resource、建筑状态骨架与存档接口占位

本次已完成：

- 新建 `scripts/definitions/building_def.gd`：
  - 用 Resource 描述 MVP 建筑定义。
  - 当前字段包括建筑 ID、显示名、修复消耗资源 ID、修复消耗数量、净化器淡水产出加成。
- 新建 `data/definitions/buildings/purification_basin_ruin_01.tres`：
  - `building_id = purification_basin_ruin_01`。
  - 修复消耗为 `life_sprouts 1`。
  - 修复后 `purifier_clean_water_bonus = 1`，即净化器从 `1 污水 -> 1 淡水` 变为 `1 污水 -> 2 淡水`。
- 新建 `scripts/systems/buildings/mvp_building_state.gd`：
  - 保存 MVP 建筑运行时状态。
  - 当前只管理净化池废墟是否修复。
  - 提供净化器淡水加成查询接口。
  - 提供 `get_save_data()` / `load_save_data(data)` 存档接口占位，不写硬盘。
- 更新 `scripts/systems/resources/mvp_resource_bank.gd`：
  - 新增 `get_save_data()` / `load_save_data(data)`。
  - 资源存档只保存稳定资源 ID 和整数数量。
- 更新 `scripts/world/mvp_water_loop_state.gd`：
  - 新增 `building_state_path`。
  - 不再自己保存净化池修复布尔值。
  - 净化器产出通过 `MvpBuildingState.get_purifier_clean_water_bonus()` 计算。
  - 净化池修复消耗通过 `MvpBuildingState` 和 `BuildingDef` 读取。
  - 新增水循环自身 `get_save_data()` / `load_save_data(data)`，只保存天数、复苏状态和根下入口状态。
- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`：
  - 新增 `MvpBuildingState` 节点。
  - `MvpBuildingState.purification_basin_def` 指向 `res://data/definitions/buildings/purification_basin_ruin_01.tres`。

实现边界：

- 本次没有做正式 `BuildingBase` 节点基类；当前只有一个建筑，先用状态节点和 Resource 配置承接。
- 本次没有做真实硬盘存档；只预留各状态节点的序列化接口，等待后续 SaveService 统一调用。
- 玩法表现应保持不变：第一次复苏获得生命芽，修复净化池后净化器每次产出 2 淡水。

验证状态：

- 文件级检查通过：
  - `root_surface_mvp.tscn` 已引用 `mvp_building_state.gd` 与 `purification_basin_ruin_01.tres`。
  - `root_surface_mvp.tscn` 已存在 `MvpBuildingState` 节点。
  - `mvp_water_loop_state.gd` 已通过 `building_state_path` 读取建筑状态。
  - `MvpResourceBank`、`MvpBuildingState`、`MvpWaterLoopState` 均提供存档接口占位。
- Godot 级加载验证：
  - 使用 `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5` 运行，退出码为 0。
  - 注意：项目目标仍是 Godot 4.6；本次 4.7 headless 只能证明当前脚本和场景在 4.7 下可加载启动，不等同于 4.6 兼容验证。

下一步建议：

- 人工运行验证完整闭环，确认修复后净化器实际产出 2 淡水。
- 下一步可以把 `InteractionArea` 也改成挂交互定义 Resource，逐步减少 `match interaction_id` 的硬编码。
## 2026-07-04 更新：工程占位像素资源包

本次已完成：

- 新建工程占位资源目录：`assets/art/placeholder/`。
- 生成 14 张临时 PNG 占位资源和 1 张联系表：
  - 地形 tile：6 张，均为 `32x32 px`。
  - 玩家占位：1 张，`32x64 px`。
  - 交互物件占位：6 张，包含污水池、净化器、供水点、床、净化池废墟、根下入口。
  - 世界树根占位：1 张，`192x128 px`。
  - 联系表：`previews/placeholder_contact_sheet.png`。
- 新建资源清单：`assets/art/placeholder/PLACEHOLDER_ASSET_MANIFEST.md`。

当前资源定位：

- 这些资源是编程线程生成的工程占位图，不是最终美术。
- 第三步正式地图骨架可以直接使用这些资源验证 TileMapLayer、地图尺度、碰撞、交互点摆放、摄像机边界和 Y 排序。
- 最终美术、AI 概念图、风格统一和正式像素绘制建议交给 `WorldTree-资产` 线程；资产线程替换时应保持用途、尺寸基线、pivot 和碰撞需求。

验证状态：

- 使用 PIL 检查 PNG 尺寸和格式：
  - `tiles/terrain_moss_32.png` 为 `32x32 RGBA`。
  - `actors/player_placeholder_32x64.png` 为 `32x64 RGBA`。
  - `interactables/purification_basin_ruin_placeholder_96x64.png` 为 `96x64 RGBA`。
  - `set_pieces/world_tree_root_placeholder_192x128.png` 为 `192x128 RGBA`。
- 资源清单已按 UTF-8 写入，中文显示正常。

下一步建议：

- 使用这些占位资源开始搭建正式根部地表地图骨架。
- 优先建立 `scenes/world/root_surface/root_surface_layers.tscn` 或直接扩展 `root_surface_mvp.tscn` 的地图层结构。
- 地形使用 32px TileMapLayer；大型建筑和世界树根保持独立 Sprite2D/Node2D 场景。
## 2026-07-04 更新：正式根部地表地图骨架第一版

本次已完成：

- 新建 `scripts/world/root_surface_layers.gd`。
- 新建 `scenes/world/root_surface/root_surface_layers.tscn`。
- `RootSurfaceLayers` 运行时创建：
  - `TileSet`：使用 `assets/art/placeholder/tiles/` 下的 32px 占位地形 PNG。
  - `TerrainBase`：基础地形 `TileMapLayer`。
  - `TerrainOverlay`：石路、水体、污染、复苏预览等覆盖地形 `TileMapLayer`。
  - `MapBoundsGuide`：地图边界参考节点，后续可接摄像机边界或调试绘制。
- 地图第一版尺寸为 `64 x 32` 个 tile，即 `2048 x 1024 px`，匹配当前设计视口。
- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`：
  - `Ground` 改为实例化 `root_surface_layers.tscn`。
  - 新增 `SetPieces/WorldTreeRoot`，使用世界树根占位图。
  - 给污水池、净化器、世界树供水点、床、净化池废墟接入占位 Sprite2D。

实现边界：

- 本次是正式地图骨架第一版，不是最终地图。
- TileSet 当前由 `root_surface_layers.gd` 运行时创建，优点是简单稳定、便于快速迭代；等地形布局稳定后，再改为编辑器内 `.tres` TileSet 和可手工编辑的 TileMapLayer。
- 大型物件继续保持独立 Sprite2D/Node2D，不进入 tile。
- 本次只接视觉层，不改变水循环、建筑修复、资源库存等玩法逻辑。

验证状态：

- 文件级检查通过：
  - `root_surface_mvp.tscn` 已引用 `root_surface_layers.tscn`。
  - `root_surface_layers.gd` 中所有常量、导出变量、成员变量和函数均有中文注释，函数注释包含形参说明。
  - 五个交互点和世界树根已挂载占位 Sprite2D。
- Godot 级加载验证：
  - 使用 `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5` 运行，退出码为 0。
  - 注意：项目目标仍是 Godot 4.6；本次 4.7 headless 只能证明当前脚本和场景在 4.7 下可加载启动，不等同于 4.6 兼容验证。

下一步建议：

- 人工编辑器运行验证：确认地图地表、占位物件、玩家、HUD 和交互提示在画面中相对位置合理。
- 下一步可做玩家占位 Sprite 替换与摄像机边界/地图边界限制。
- 再下一步可开始把交互点视觉和碰撞拆成独立场景，逐步替代通用黄色 debug 交互菱形。
## 2026-07-04 更新：像素整数视口与相机跟随 MVP

本次完成内容：

- `project.godot` 内部设计视口从 `2048x1024` 调整为 `1024x576`。
- 显示拉伸继续使用 `viewport`，并新增：
  - `window/stretch/aspect="keep"`
  - `window/stretch/scale_mode="integer"`
- `RootSurfaceLayers` 地图尺寸从 `64 x 32` 个 32px tile 扩大为 `96 x 48`，即 `3072 x 1536 px`。
- `RootSurfaceLayers` 新增 `get_map_size_pixels()`，供相机或调试系统读取地图像素尺寸。
- 新增 `scripts/world/pixel_camera_follow.gd`：
  - 挂在 `RootSurfaceMvp/CameraRig`。
  - 默认跟随 `../Actors/Player`。
  - 默认读取 `../Ground.get_map_size_pixels()` 作为地图边界。
  - `Camera2D` 保持在 `CameraRig` 原点，由 `CameraRig` 移动。
  - 相机中心按整数像素取整，避免像素风移动时发虚。
  - 相机中心限制在地图范围内，避免看到地图外黑边。
- 调整 UI 适配 `1024x576` 设计视口：
  - `InteractionPrompt` 从旧的 1024 高度底部移动到 576 高度底部。
  - `MvpHud` 宽度与字体缩小，避免在新视口中过宽。

当前实现边界：

- 这一步没有强制启动 `2048x1152` 的 2 倍窗口，避免默认窗口大到超出部分显示器。
- 当前策略是：游戏内部按 `1024x576` 运行；窗口放大或全屏时，由 Godot 的整数缩放模式处理显示放大。
- 相机暂时不开平滑，优先保证像素清晰和行为可预测。
- `project.godot` 的 `config/features` 当前仍由现有工程保持为 `4.7`；项目目标仍按 Godot 4.6 管理，后续需要用 4.6 编辑器复验。

验证状态：

- 已使用 Godot 4.7 headless 加载验证：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码为 `0`。
- 注意：本次验证证明当前脚本和场景可在本机 Godot 4.7 加载启动，不等同于 Godot 4.6 最终兼容验证。

下一步建议：

- 人工运行一次窗口模式，确认玩家移动时相机确实跟随、地图边缘不会露黑边、HUD 与交互提示在 `1024x576` 视口内可读。
- 若相机运动确认无误，下一步可做玩家占位 Sprite 的 pivot / Y-sort 基线整理，避免后续正式角色和大型建筑替换时出现脚底漂移。
## 2026-07-04 更新：Godot 4.7 版本确认与脚底基线 / Y 排序整理

版本决策：

- 用户已确认当前项目正式更新并使用 Godot 4.7。
- `project.godot` 当前 `config/features=PackedStringArray("4.7", "Forward Plus")`，后续编程线程按 Godot 4.7 作为实际验证版本推进。
- 早期文档中关于 Godot 4.6 的描述视为历史迁移记录；新实现和验证以 Godot 4.7 为准。

本次完成内容：

- 更新 `scenes/actors/player/player.tscn`：
  - 玩家占位视觉从 `Polygon2D` 改为 `assets/art/placeholder/actors/player_placeholder_32x64.png`。
  - 新增 `VisualSprite`，位置为 `Vector2(0, -32)`，让 32x64 贴图底部落在玩家节点原点。
  - 新增 `FootAnchor`，明确玩家节点原点就是脚底 / 排序点。
  - `BodyCollisionShape` 调整到 `Vector2(0, -12)`，碰撞集中在角色下半身区域。
- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`：
  - 新增并使用 `WorldObjects` 作为世界对象 Y 排序父节点。
  - `WorldObjects.y_sort_enabled = true`。
  - 世界树根、五个交互物、玩家都作为 `WorldObjects` 的直接子节点，确保它们进入同一个 Y 排序队列。
  - 保持所有占位 Sprite 底部对齐节点原点。
- 更新默认 NodePath：
  - `RootSurfaceController.player_interactor_path` 指向 `WorldObjects/Player/InteractionDetector`。
  - `MvpWaterLoopState.interactions_root_path` 指向 `../WorldObjects`，并只连接带有 `interacted` 信号的交互对象。
  - `PixelCameraFollow.target_path` 指向 `../WorldObjects/Player`。
- 新增说明文档：`docs/tech/脚底基准与Y排序规范.md`。

验证状态：

- 静态检查确认旧的 `Actors/Player`、`Interactables` 场景路径已替换为 `WorldObjects` 结构。
- 已使用 Godot 4.7 headless 加载验证：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码为 `0`。

下一步建议：

- 人工运行验证：让玩家绕着世界树根、净化器、床、净化池废墟上下移动，确认前后遮挡符合脚底 y 坐标排序。
- 若 Y 排序确认无误，下一步可做第一版地形/物件碰撞边界，至少限制玩家不要走出地图边缘或穿过大型树根底部。
## 2026-07-04 更新：星露谷式可变窗口相机

本次完成内容：

- `project.godot` 显示策略从固定内部视口拉伸改为可变窗口视口：
  - 默认窗口尺寸改为 `1280x720`。
  - `window/stretch/mode` 改为 `disabled`。
  - 移除固定视口整数拉伸相关设置。
- `scripts/world/pixel_camera_follow.gd` 改为按真实窗口尺寸计算可见世界范围：
  - 新增 `pixel_zoom`，默认值为 `2`。
  - `Camera2D.zoom` 由脚本设置为整数缩放。
  - 相机边界不再使用写死的 `1024x576`，而是使用 `get_viewport_rect().size / pixel_zoom`。
  - 窗口越大，可见地图越多；玩家仍作为相机中心跟随目标。
- `scenes/world/root_surface/root_surface_mvp.tscn` 中 `Camera2D.zoom` 同步为 `Vector2(2, 2)`。
- `scenes/ui/interaction_prompt.tscn` 改为底部锚定，适配可变窗口高度。
- 新增技术文档：`docs/tech/摄像机与显示基线.md`。

当前显示口径：

- 这不是“固定 `1024x576` 后整体放大”的模式。
- 当前模式是：世界像素保持整数缩放，窗口变大时显示更多地图内容。
- 在默认 `pixel_zoom = 2` 下，`1280x720` 窗口约显示 `640x360` 世界像素；`1920x1080` 窗口约显示 `960x540` 世界像素。

验证状态：

- 已使用 Godot 4.7 headless 加载验证：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码为 `0`。

下一步建议：

- 人工运行并拖动窗口大小，确认窗口越大显示的地图越多，玩家附近仍是相机中心。
- 如果默认画面太近，可以把 `PixelCameraFollow.pixel_zoom` 从 `2` 调成 `1`；如果太远，可以考虑 `3`，但建议保持整数。
## 2026-07-04 更新：第一批正式美术资源规格与接入清单

本次完成内容：

- 新增 `docs/art_direction/MVP首批正式资产规格.md`：
  - 记录 Godot 4.7、32px tile、`32x64` 玩家、`pixel_zoom = 2`、脚底 pivot、Y 排序等当前工程基线。
  - 明确第一批必须资源：6 张地形 tile、玩家朝下站立图、污水池、净化器、供水点、床铺、净化池废墟、世界树根。
  - 明确每个资源的建议尺寸、目标路径、pivot / 接地点、当前占位图来源。
  - 标记根下入口、玩家四方向动画、地形过渡、复苏特效为可延后资源。
- 新增 `docs/art_direction/资产接入检查表.md`：
  - 记录 PNG 文件级检查、Godot 导入设置检查、场景接入检查和运行验收方式。
  - 当前阶段明确不验收精细碰撞、完整动画、自动地形过渡、正式 UI 等内容。
- 新增 `docs/art_direction/给资产线程的交付说明.md`：
  - 给 `WorldTree-资产` 线程的简短交付说明。
  - 明确生产优先级和关键约束，便于资产线程直接开始第一批正式资源。

当前决策：

- 碰撞、当前目标引导、清晨结算、正式存档、嫩枝小人和建筑链扩展继续暂缓。
- 当前工程优先冻结不会轻易返工的生产接口：尺寸、命名、pivot、相机显示、导入验收。
- 第一批正式美术只用于替换 MVP 占位图和验证资源管线，不要求一次性完成最终美术全量。

验证状态：

- 文件级验证通过：
  - `docs/art_direction/MVP首批正式资产规格.md` 存在。
  - `docs/art_direction/资产接入检查表.md` 存在。
  - `docs/art_direction/给资产线程的交付说明.md` 存在。
  - 规格文档中已包含 `terrain_moss_32`、`player_idle_down_32x64`、`world_tree_root_192x128`、`Godot 4.7` 和 `pixel_zoom`。
  - 验收清单中已包含 `Nearest`、`Mipmaps`、`WorldObjects`、`1280x720` 和 headless 验证命令。
- 本次没有修改 Godot 场景或脚本，因此未额外运行 Godot headless。

下一步建议：

- 将 `docs/art_direction/给资产线程的交付说明.md` 交给资产线程，开始第一批正式资源生产。
- 编程线程下一步可做“资源替换接入准备”：创建正式资源目标目录和一个最小替换记录表，等资产文件到位后按清单逐项替换占位图。
## 2026-07-04 更新：MVP 交互物独立场景化

本次完成内容：

- 新增 5 个具体交互物场景：
  - `scenes/interactables/polluted_pool.tscn`
  - `scenes/interactables/simple_purifier.tscn`
  - `scenes/interactables/world_tree_feed_point.tscn`
  - `scenes/interactables/treehouse_bed.tscn`
  - `scenes/interactables/purification_basin_ruin.tscn`
- 这些具体场景全部复用 `scenes/interactables/interaction_area.tscn` 作为基础交互区域。
- 每个具体场景只配置：
  - `interaction_id`
  - `display_name`
  - `prompt_text`
  - 当前占位 `PlaceholderSprite`
- 更新 `scenes/world/root_surface/root_surface_mvp.tscn`：
  - 主地图不再内联 5 个交互物的 ID、提示文本和 Sprite。
  - 主地图只实例化 5 个具体交互物场景，并保留原始位置。
  - 5 个交互物仍作为 `WorldObjects` 的直接子节点参与 Y 排序。
- 新增技术文档：`docs/tech/交互物场景模式.md`。
- 更新 `docs/art_direction/资产接入检查表.md`，说明正式资源替换优先发生在对应的 `scenes/interactables/*.tscn` 小场景中。

保持不变：

- 不修改水循环逻辑。
- 不修改交互 ID。
- 不修改资源、建筑和昼夜结算规则。
- 不做精细碰撞。
- 不新增独立交互物脚本。

验证状态：

- 文件级检查通过：
  - 5 个新交互物场景均存在。
  - 每个场景均实例化 `interaction_area.tscn`。
  - 每个场景均保留对应的 `interaction_id`、中文显示名、中文提示文本和占位 Sprite。
  - `root_surface_mvp.tscn` 已引用 5 个具体交互物场景。
  - `root_surface_mvp.tscn` 中不再内联 5 个交互物的 `interaction_id` / `display_name` / `prompt_text`。
- Godot 4.7 headless 加载验证通过：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码为 `0`。

下一步建议：

- 可以继续做“正式资源目标目录 + 替换记录表”，为资产到位后的替换做准备。
- 或者开始第一步轻量数据化：把交互物的 ID、显示名、提示文本迁移到 Resource 定义，具体场景引用 Resource，而不是直接写在场景属性上。
## 2026-07-04 更新：资源目录、交互/资源/净化规则数据化与世界树根场景化

本次一次完成 5 个工程地基任务：

1. 正式资源目标目录 + 替换记录表
   - 创建正式资源目标目录：
     - `assets/art/tiles/root_surface/`
     - `assets/art/characters/player/`
     - `assets/art/interactables/root_surface/`
     - `assets/art/set_pieces/world_tree/`
   - 新增 `docs/art_direction/资产替换映射表.md`，记录当前占位资源到未来正式资源的替换关系和接入位置。

2. 交互定义 Resource 化
   - 新增 `scripts/definitions/interaction_def.gd`。
   - 新增 5 个交互定义 `.tres`：
     - `data/definitions/interactions/polluted_pool_01.tres`
     - `data/definitions/interactions/simple_purifier_01.tres`
     - `data/definitions/interactions/world_tree_feed_point.tres`
     - `data/definitions/interactions/treehouse_bed.tres`
     - `data/definitions/interactions/purification_basin_ruin_01.tres`
   - 更新 `scripts/interactables/interaction_area.gd`，优先从 `interaction_def` 读取 ID、显示名、提示文本和默认启用状态。
   - 更新 5 个具体交互物场景，让它们引用对应的 `InteractionDef`。

3. 资源定义 Resource 化
   - 新增 `scripts/definitions/resource_def.gd`。
   - 新增 4 个资源定义 `.tres`：
     - `data/definitions/resources/polluted_water.tres`
     - `data/definitions/resources/clean_water.tres`
     - `data/definitions/resources/tree_water.tres`
     - `data/definitions/resources/life_sprouts.tres`
   - 更新 `scripts/systems/resources/mvp_resource_bank.gd`，启动时加载资源定义，并提供 `get_resource_def()` 和 `get_resource_display_name()`。

4. 净化规则配置化
   - 新增 `scripts/definitions/purifier_rule_def.gd`。
   - 新增 `data/balance/simple_purifier_rule.tres`，配置基础规则：`1 污水 -> 1 淡水`。
   - 更新 `scripts/world/mvp_water_loop_state.gd`，净化器输入/输出改为读取 `PurifierRuleDef`。
   - 净化池修复后的额外 `+1 淡水` 继续来自建筑定义 `purifier_clean_water_bonus = 1`。
   - 当前表现保持不变：未修复 `1 污水 -> 1 淡水`；修复后 `1 污水 -> 2 淡水`。

5. 主地图场景再清理一层
   - 新增 `scenes/world/root_surface/world_tree_root.tscn`。
   - 更新 `scenes/world/root_surface/root_surface_mvp.tscn`，主地图只实例化世界树根场景并设置位置，不再内联世界树根 Sprite。
   - `WorldTreeRoot` 仍作为 `WorldObjects` 的直接子节点参与 Y 排序。

新增 / 更新文档：

- `docs/tech/数据定义基线.md`
- `docs/tech/交互物场景模式.md`
- `docs/art_direction/资产替换映射表.md`
- `docs/progress/WorldTree-编程.md`

验证状态：

- 文件级检查通过：正式资源目录、交互定义、资源定义、净化规则、世界树根场景均存在。
- 主地图已引用：
  - 5 个具体交互物场景。
  - `world_tree_root.tscn`。
  - `simple_purifier_rule.tres`。
- 5 个具体交互物场景已改为 `interaction_def = ExtResource(...)`。
- Godot 4.7 headless 加载验证通过：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码为 `0`。

当前边界：

- 本次没有做自动测试。
- 本次没有做碰撞。
- 本次没有做正式存档。
- 本次没有扩展目标引导、清晨结算、嫩枝小人或建筑链。
- 数据化只推进到当前不会明显返工的交互定义、资源定义和净化基础规则。
## 2026-07-04 更新：第一批去 MVP 命名

本次完成内容：

- 将稳定的 Resource 定义脚本从 MVP 命名改为正式命名：
  - `scripts/definitions/mvp_interaction_def.gd` -> `scripts/definitions/interaction_def.gd`
  - `scripts/definitions/mvp_resource_def.gd` -> `scripts/definitions/resource_def.gd`
  - `scripts/definitions/mvp_purifier_rule_def.gd` -> `scripts/definitions/purifier_rule_def.gd`
  - `scripts/definitions/mvp_building_def.gd` -> `scripts/definitions/building_def.gd`
- 同步移动对应 `.gd.uid` 文件，保持 Godot 4.x 资源 UID 连续。
- 将 class_name 更新为：
  - `InteractionDef`
  - `ResourceDef`
  - `PurifierRuleDef`
  - `BuildingDef`
- 更新所有 `.tres`、`.tscn` 和 `.gd` 引用：
  - 交互定义资源现在引用 `interaction_def.gd`。
  - 资源定义资源现在引用 `resource_def.gd`。
  - 建筑定义资源现在引用 `building_def.gd`。
  - 净化规则资源现在引用 `purifier_rule_def.gd`。
  - `InteractionArea`、`MvpResourceBank`、`MvpWaterLoopState`、`MvpBuildingState` 的类型标注已同步改名。
- 将早期 MVP 数据定义基线文档整理为 `docs/tech/数据定义基线.md`，并更新内容。
- 新增 `docs/tech/命名策略.md`，记录当前去 MVP 命名策略和后续批次建议。

当前边界：

- 本次只处理稳定的 Resource 定义类。
- 运行时节点仍保留 MVP 命名，例如 `MvpResourceBank`、`MvpWaterLoopState`、`MvpBuildingState`、`MvpHud`。
- 这些运行时对象会在系统边界更稳定后分批重命名，避免一次性大改造成断引用。

验证状态：

- `rg` 检查确认 `scripts/`、`data/`、`scenes/` 中旧的 `MvpInteractionDef`、`MvpResourceDef`、`MvpPurifierRuleDef`、`MvpBuildingDef` 和旧脚本路径没有残留；旧名字仅在命名策略和进度文档中作为历史对照出现。
- `.tres` 文件已确认引用新脚本路径和新 `script_class`。
## 2026-07-04 净化器定义与升级结构调整

本次调整把旧的“净化规则”命名替换为更贴近正式生产的“净化器设备定义”：

- 新增 `scripts/definitions/purifier_def.gd`：描述一种净化器设备。
- 新增 `scripts/definitions/purifier_level_def.gd`：描述净化器某一级的输入输出。
- 新增 `data/definitions/purifiers/simple_purifier.tres`：当前简易净化器配置，包含 1 级和 2 级。
- 移除旧的 `scripts/definitions/purifier_rule_def.gd`、`data/balance/simple_purifier_rule.tres`。
- `data/definitions/interactions/simple_purifier.tres` 现在使用行为 ID `simple_purifier`，不再使用实例感较强的 `simple_purifier_01`。
- `InteractionArea` 新增 `runtime_instance_id` 和 `interacted_with_instance` 信号，为以后运行时建造多个同类交互物预留实例识别方式。
- `BuildingDef` 的净化器效果字段改为 `unlocks_purifier_level`，当前净化池废墟修复后解锁简易净化器 2 级。
- `MvpWaterLoopState` 改为通过 `PurifierDef` 按等级读取净化器输入输出；当前效果仍保持：未修复 `1 污水 -> 1 淡水`，修复后 `1 污水 -> 2 淡水`。

验证：Godot 4.7 headless 启动 `res://scenes/app/boot.tscn` 通过。
## 2026-07-05 数据表生成需求记录

用户明确希望后期 `.tres` 数据可以通过 CSV 或 Excel 表格生成，而不是长期手写大量 Resource 文本。

当前记录为中后期工具管线目标：
- 短期继续用 `.tres` 验证 Resource 结构和玩法闭环。
- 等净化器等级、建筑升级、世界树阶段等数据模型稳定后，再在 `tools/import/` 中制作表格转 `.tres` 的生成工具。
- 代码层保持读取 Resource，不直接依赖 CSV / Excel，避免运行时和编辑数据源耦合。
## 2026-07-05 净化器等级数组结构落地

本次完成净化器等级数据结构升级：

- 新增 `ResourceStackDef`，统一表示“资源 ID + 数量”。
- 新增 `PurifierEffectDef`，作为特殊等级效果的数据占位。
- `PurifierLevelDef` 改为使用 `inputs`、`outputs`、`upgrade_costs`、`effects` 四组数组。
- `PurifierDef` 新增数组读取接口，同时保留第一个输入/输出的兼容查询函数。
- `simple_purifier.tres` 已改为数组配置，不再直接写 `input_resource_id/input_amount/output_resource_id/output_amount`。
- `MvpWaterLoopState` 现在执行多输入、多输出净化：先检查所有输入是否足够，再统一扣除并发放所有输出。
- 当前特殊效果只读取为数据，不执行玩法逻辑，避免过早扩展系统复杂度。

验证：Godot 4.7 headless 启动 `res://scenes/app/boot.tscn` 通过。
## 2026-07-05 供水/建筑消耗数据化与运行时命名整理

本次完成用户选择的第 1、3、5 步，暂不做夜晚结算数据化和设施实例状态：

- 新增 `WorldTreeFeedDef` 与 `data/definitions/world_tree/root_surface_feed.tres`，世界树供水改为读取 `ResourceStackDef` 数组：`clean_water x1 -> tree_water x1`。
- `BuildingDef` 的修复消耗从 `repair_cost_resource_id + repair_cost_amount` 改为 `repair_costs: Array[ResourceStackDef]`。
- `purification_basin_ruin_01.tres` 当前修复消耗为 `life_sprouts x1`，修复后仍解锁净化器 2 级。
- 核心运行时脚本去掉 `Mvp` 前缀：`ResourceBank`、`BuildingState`、`WaterLoopState`、`HudController`。
- 场景节点同步改名为 `ResourceBank`、`BuildingState`、`WaterLoopState`、`Hud`。
- `root_surface_mvp.tscn` 暂时保留 MVP 命名，因为它表示当前测试地图，而不是正式系统类名。

验证：Godot 4.7 headless 启动 `res://scenes/app/boot.tscn` 通过。
## 2026-07-05 采集规则、DefinitionDb、交互路由与 HUD 动态规则

本次按用户选择执行第 2、3、4、5 步，夜晚结算/复苏奖励继续跳过：

- 新增 `GatheringRuleDef` 与 `data/definitions/gathering/polluted_pool_basic.tres`，污水池采集改为数据化规则：`polluted_water x1`。
- 新增 `autoload/definition_db.gd` 并在 `project.godot` 注册为 Autoload `DefinitionDb`。
- `DefinitionDb` 当前集中加载资源、交互、采集、建筑、净化器和世界树供水定义。
- 新增 `InteractionRouter`，负责把 `interaction_id` 翻译成 `action_id`，不直接执行玩法。
- `WaterLoopState` 改为通过 `InteractionRouter` 获取 action，再执行采集、净化、供水、睡觉或修复。
- `HudController` 新增规则显示行，动态读取 `WaterLoopState.get_gathering_state()`、`get_purifier_state()`、`get_world_tree_feed_state()`，不再写死净化效率文本。
- `root_surface_mvp.tscn` 新增 `InteractionRouter` 节点，并为 `WaterLoopState` 挂接采集规则资源。

验证：Godot 4.7 headless 启动 `res://scenes/app/boot.tscn` 通过。
## 2026-07-05 DefinitionDb ID 驱动接入与规则文本格式化

本次按用户选择完成第 1、2、3、4 项，继续跳过第 5 项调试定义面板，也没有推进夜晚结算数据化、正式存档、碰撞或美术相关工作。

完成内容：

- `ResourceBank` 改为只负责运行时资源数量；资源定义和中文显示名统一通过 `DefinitionDb` 查询。
- `BuildingState` 改为保存 `purification_basin_id`，运行时从 `DefinitionDb` 解析 `BuildingDef`，不再要求场景直接拖入建筑 `.tres`。
- `WaterLoopState` 改为保存以下稳定 ID：
  - `polluted_pool_gathering_rule_id = &"polluted_pool_basic"`
  - `purifier_id = &"simple_purifier"`
  - `world_tree_feed_id = &"root_surface_basic_feed"`
- `root_surface_mvp.tscn` 已移除采集、净化器、供水、建筑定义 `.tres` 的显式 ExtResource 引用，场景现在只配置稳定 ID。
- 新增 `scripts/ui/rule_text_formatter.gd`，统一格式化 HUD / 面板可能共用的规则文本。
- `HudController` 改为调用 `RuleTextFormatter`，不再自己维护一套资源堆叠格式化函数。
- `docs/tech/数据定义基线.md` 已更新为当前架构：场景保存 ID，`DefinitionDb` 解析 `.tres`，后期可接 CSV / Excel 生成管线。

当前结构结论：

- `.gd` 负责定义数据结构。
- `.tres` 负责保存具体配置值。
- 场景节点负责保存当前选择的稳定 ID。
- `DefinitionDb` 负责从 ID 找到对应 `.tres`。
- 运行时状态和未来存档只保存数量、等级、布尔值和稳定 ID，不保存 Resource / Node 引用。

验证状态：

- Godot 版本：`D:/Godot/Godot_v4.7-stable_win64.exe`。
- Headless 启动验证通过：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码：`0`。

当前仍未做：

- 第 5 项调试定义面板。
- 夜晚结算 / 复苏奖励进一步数据化。
- 正式存档落盘。
- 正式碰撞、遮挡和美术资源接入。
- 自动化玩法测试。
## 2026-07-05 启动链、Autoload 服务与正式生产前工程基线

本次根据用户选择执行 1、2、3、4、5、6、7、9，跳过第 8 项 Debug 命令入口和第 10 项正式生产切片扩张。

完成内容：

1. 启动链整理
   - 新增 `docs/tech/启动链说明.md`。
   - 明确当前启动顺序：`project.godot -> boot.tscn -> boot.gd -> main.tscn -> root_surface_mvp.tscn`。
   - 明确 `boot.gd` 只负责进入 `main.tscn`，不直接加载具体地图。

2. EventBus Autoload
   - 新增 `autoload/event_bus.gd`。
   - 注册 Autoload：`EventBus`。
   - 当前只广播已发生事件，不保存状态、不执行玩法。
   - 当前事件包括：日期变化、资源变化、建筑修复、复苏状态变化、反馈文本变化。

3. GameClockService Autoload
   - 新增 `autoload/game_clock_service.gd`。
   - 注册 Autoload：`GameClockService`。
   - 当前只管理 `day`，暂不做小时、昼夜段、天气或夜晚结算规则。
   - `WaterLoopState` 睡觉时通过 `GameClockService.advance_day()` 推进天数。

4. ResourceBankService 全局资源服务
   - 新增 `autoload/resource_bank_service.gd`，继承现有 `ResourceBank`。
   - 注册 Autoload：`ResourceBankService`。
   - `root_surface_mvp.tscn` 已移除局部 `ResourceBank` 节点。
   - `WaterLoopState` 优先使用 `/root/ResourceBankService`，只在局部测试场景中回退到 `resource_bank_path`。
   - `ResourceBank` 资源变化时会同步广播到 `EventBus`。

5. WaterLoopState 职责轻整理
   - `WaterLoopState` 不再作为资源数量来源；资源由 `ResourceBankService` 保存。
   - `WaterLoopState` 不再作为全局日期来源；日期由 `GameClockService` 保存。
   - 当前仍保留采集、净化、供水、睡觉、首次复苏、净化池修复调用，避免在 MVP 闭环短的时候过早大拆分。

6. 正式交互执行接口
   - 新增 `scripts/systems/interactions/interaction_action_executor.gd`。
   - `WaterLoopState` 继承 `InteractionActionExecutor`。
   - 新增 `get_supported_interaction_actions()` 与 `execute_interaction_action(action_id, interaction_id, interactor)`。
   - `InteractionRouter` 继续只负责 `interaction_id -> action_id`，不执行玩法。

7. 当前运行时架构文档
   - 新增 `docs/tech/当前运行时架构.md`。
   - 记录 Autoload、Main 场景容器、地图局部系统和 Resource 数据定义之间的关系。

9. 正式生产前检查表
   - 新增 `docs/tech/正式生产检查清单.md`。
   - 记录入口、全局服务、数据定义、交互系统和进入正式生产切片前建议达成项。

验证状态：

- Godot 版本：`D:/Godot/Godot_v4.7-stable_win64.exe`。
- Headless 启动验证通过：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码：`0`。

当前仍未做：

- Debug 命令入口。
- 正式生产切片扩张。
- 正式存档落盘。
- 夜晚结算进一步数据化。
- 自动化玩法测试。
## 2026-07-05 交互上下文、结果对象、反馈服务与净化器运行态整理

本次根据用户选择执行 1、2、4、5、6、7、8、9、10，明确跳过第 3 项“把首次复苏状态抽成 RestorationState”。

完成内容：

1. 交互上下文
   - 新增 `scripts/systems/interactions/interaction_context.gd`。
   - `InteractionArea` 可以生成 `InteractionContext`，包含 `interaction_id`、`runtime_instance_id`、`interactor`、`target_node` 和 `action_id`。
   - 这样后续动态建造出来的交互物不需要靠手写唯一行为脚本来传递上下文。

2. 交互动作分发器
   - 新增 `scripts/systems/interactions/interaction_action_dispatcher.gd`。
   - `InteractionRouter` 继续负责 `interaction_id -> action_id`，分发器负责把 `action_id` 交给支持该动作的执行器。
   - `WaterLoopState` 当前注册为一个执行器，后续采集、净化、建筑修复都可以逐步拆成独立执行器。

4. 净化器运行时状态
   - 新增 `scripts/systems/facilities/purifier_runtime_state.gd`。
   - `root_surface_mvp.tscn` 新增 `PurifierRuntimeState` 节点。
   - 当前净化器等级从 `WaterLoopState` 内部变量过渡到独立运行时节点保存；静态数值仍由 `PurifierDef` / `.tres` 提供。

5. 建筑状态边界
   - `BuildingState` 保留净化池便捷接口，同时内部改为按 `building_id` 管理修复状态。
   - 新增通用接口：`is_building_repaired()`、`repair_building()`、`get_repair_cost_stacks()`、`get_unlocked_purifier_level_for_building()`。
   - 这为后续多建筑扩展留出入口，但没有把修复支付逻辑提前拆成新系统。

6. 操作结果对象
   - 新增 `scripts/core/system_result.gd` 和 `scripts/core/action_result.gd`。
   - `InteractionActionExecutor.execute_interaction_action()` 现在返回 `ActionResult`，为未来 UI、任务、音效和失败原因处理预留统一返回格式。

7. FeedbackService
   - 新增 `autoload/feedback_service.gd` 并注册 Autoload：`FeedbackService`。
   - `WaterLoopState` 仍发本地 `feedback_message_changed` 供当前 HUD 使用，同时把最新反馈同步给 `FeedbackService`。
   - `FeedbackService` 只缓存最近一条反馈，不承担任务目标或玩法判断。

8. 稳定 ID 常量
   - 新增 `scripts/core/game_ids.gd`。
   - 资源 ID、当前 MVP 交互 ID、采集规则 ID、净化器 ID 和世界树供水规则 ID 已集中到 `GameIds`。
   - `WaterLoopState` 和 `ResourceBank` 不再直接依赖 `ResourceBank.POLLUTED_WATER` 这类旧资源常量调用。

9. 系统拆分路线图
   - 新增并维护 `docs/tech/系统拆分路线图.md`。
   - 记录后续可拆出的 `GatheringSystem`、`PurifierSystem`、`WorldTreeFeedSystem`、`BuildingRepairSystem`、`Guidance / Feedback`。
   - `RestorationSystem` 因用户本轮选择跳过，文档中只记录为后续建议。

10. 注释与中文显示体检
   - 新增并维护 `docs/tech/注释风格审计.md`。
   - 修复 `scripts/world/water_loop_state.gd` 与 `scripts/systems/resources/resource_bank.gd` 中“注释和代码被挤到同一行”的编码污染问题。
   - 两个脚本已重写为 UTF-8 无 BOM，并补齐信号、变量、函数和形参中文说明。

验证状态：

- Godot 版本：`D:/Godot/Godot_v4.7-stable_win64.exe`。
- Headless 启动验证通过：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码：`0`。
- 文本级检查通过：
  - 未发现 `# ... func/@export/signal/var/const` 形式的注释吞代码残留。
  - 未发现旧式 `ResourceBank.POLLUTED_WATER / CLEAN_WATER / TREE_WATER / LIFE_SPROUTS` 调用残留。

当前仍未做：

- 首次复苏状态独立 `RestorationState`，本轮按用户要求跳过。
- 正式存档落盘。
- 自动化玩法测试。
- 正式美术、碰撞、遮挡和 TileMapLayer 生产接入。
## 2026-07-05 执行器拆分、DefinitionDb 校验与正式命名整理

本次根据用户选择执行第 1-8 项，明确跳过第 9 项“手动验收清单”和第 10 项“正式生产切片定义”。

完成内容：

1. MVP 命名整理
   - `scenes/world/root_surface/root_surface_mvp.tscn` 已改名为 `scenes/world/root_surface/root_surface.tscn`。
   - `scenes/app/main.tscn` 中实例节点名从 `RootSurfaceMvp` 改为 `RootSurface`。
   - `root_surface_controller.gd` 和 `water_loop_state.gd` 中相关中文注释同步改为 `RootSurface`。

2. 交互点读取 InteractionDef
   - `InteractionArea` 原本已支持直接挂 `InteractionDef`。
   - 本次新增 `interaction_def_id` fallback：未来动态交互物只要填稳定 ID，也可以从 `DefinitionDb.get_interaction_def()` 自动读取显示名和提示文本。
   - 当前五个交互物场景仍保留显式 `.tres` 引用，适合编辑器直观看配置。

3. DefinitionDb 数据校验
   - `autoload/definition_db.gd` 新增 `validate_definitions()`。
   - 校验范围包括：资源、交互、采集规则、世界树供水、建筑、净化器等级、资源堆叠引用和重复 ID。
   - `validate_on_ready` 默认开启；没有错误时保持安静，有错误或警告时输出到 Godot 警告面板。

4. 资源支付 / 发放工具函数
   - 新增 `scripts/systems/resources/resource_transaction_helper.gd`。
   - 集中处理：创建兜底资源堆叠、查找缺失资源、批量扣资源、批量加资源、格式化资源文本、转换字典快照。
   - 新拆出的采集、净化、供水、修复执行器都改用这个工具。

5. 净化器行为拆出
   - 新增 `scripts/systems/facilities/purifier_action_executor.gd`。
   - 负责 `ACTION_USE_SIMPLE_PURIFIER`。
   - 输入输出从 `PurifierDef` / `PurifierLevelDef` 读取，当前等级从 `PurifierRuntimeState` 读取。

6. 采集行为拆出
   - 新增 `scripts/systems/gathering/gathering_action_executor.gd`。
   - 负责 `ACTION_COLLECT_POLLUTED_POOL`。
   - 当前读取 `GatheringRuleDef`，未来可扩展第二种采集点。

7. 世界树供水行为拆出
   - 新增 `scripts/systems/world_tree/world_tree_feed_action_executor.gd`。
   - 负责 `ACTION_FEED_WORLD_TREE`。
   - 只处理“淡水 -> 世界树储水”的资源交付；夜晚吸收和首次复苏仍留在 `WaterLoopState`。

8. 建筑修复行为拆出
   - 新增 `scripts/systems/buildings/building_repair_action_executor.gd`。
   - 负责 `ACTION_REPAIR_PURIFICATION_BASIN`。
   - 修复消耗从 `BuildingDef` 读取，资源支付走 `ResourceTransactionHelper`，修复后通过 `PurifierRuntimeState.unlock_level()` 解锁净化器等级。
   - 由于本轮跳过 RestorationState，修复前置条件仍临时从 `WaterLoopState.get_revival_state()` 读取。

场景接入：

- `scenes/world/root_surface/root_surface.tscn` 已新增四个执行器节点：
  - `GatheringActionExecutor`
  - `PurifierActionExecutor`
  - `WorldTreeFeedActionExecutor`
  - `BuildingRepairActionExecutor`
- `WaterLoopState` 现在只注册处理 `ACTION_SLEEP_AND_RESOLVE_NIGHT`。
- `RootSurfaceController` 现在监听 `/root/FeedbackService`，拆出去的执行器反馈也能更新 HUD。

验证状态：

- Godot 版本：`D:/Godot/Godot_v4.7-stable_win64.exe`。
- Headless 启动验证通过：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码：`0`。
- 文本级检查通过：
  - `root_surface_mvp` / `RootSurfaceMvp` 在 `scenes/ scripts/ autoload/ project.godot` 中无残留。
  - 新执行器、`ResourceTransactionHelper`、`validate_definitions()` 和 `interaction_def_id` 均已被引用。

当前仍未做：

- 第 9 项：手动验收清单，按用户要求跳过。
- 第 10 项：正式生产切片定义，按用户要求跳过。
- RestorationState 拆分仍未做；建筑修复前置条件暂时继续读取 `WaterLoopState`。
## 2026-07-05 路由表、复苏状态、规则快照和动态实例 ID

本轮根据用户选择执行除第 6、10 项以外的内容：第 1、2、3、4、5、7、8、9 项已完成。

完成内容：

1. `WaterLoopState` 职责继续收窄：不再提供采集/净化/供水规则快照，只保留交互接入、睡觉和夜晚吸收结算。
2. 新增 `RuleStateProvider`：HUD 规则显示改由该节点读取采集、净化器、世界树供水定义和净化器当前等级。
3. `InteractionRouter` 支持数据化路由表：根地表当前使用 `data/definitions/interactions/root_surface_route_table.tres`。
4. `BuildingRepairActionExecutor` 改为按 `building_id` 泛化，不再只把逻辑写死给净化池废墟一个对象。
5. 新增 `RuntimeInstanceIdService` Autoload：动态对象实例 ID 采用按类型自增模式，例如 `simple_purifier_0001`、`simple_purifier_0002`，不是手写固定后缀。
6. 新增 `RestorationState`：首次复苏和根下入口显现状态独立保存，并向 HUD / EventBus 广播。
7. 建筑修复前置条件改为读取 `RestorationState`，不再回头询问 `WaterLoopState`。
8. 清理过期净化器规则文件：`data/balance/simple_purifier_rule.tres` 已移动到 `archive/obsolete_data/2026-07-05/simple_purifier_rule.tres`。
9. 修正 HUD 注释：规则快照来源已从 `WaterLoopState` 更新为 `RuleStateProvider`。

本轮明确未做：

- 第 6 项 `BuildableRuntimeState`，因为正式建造系统还未进入实现阶段。
- 第 10 项 CSV/Excel 到 `.tres` 的数据生成管线设计；仅保留长期方向：后期希望 `.tres` 数据可以由 CSV 或 Excel 表格生成。

动态实例 ID 结论：

- `0001` 后缀不建议写死在配置或文件名里。
- 动态建造时应由 `RuntimeInstanceIdService.allocate_instance_id(type_id)` 自动生成。
- 未来读档时要恢复计数器，或对已有实例调用 `reserve_instance_id(existing_id)`，避免重新生成重复 ID。

验证方式：

- 代码级检查：确认 `root_surface.tscn` 已引用 `root_surface_route_table.tres`、`RestorationState`、`RuleStateProvider` 和 `RuntimeInstanceIdService`。
- Godot 级检查：继续使用 Godot 4.7 headless 启动验证。
- 本轮验证结果：`D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`，退出码 `0`。
## 2026-07-05 需求池文档

根据用户要求，停止按“每轮 10 个步骤”推进，改为维护可选择的需求文档。

新增文档：

- `docs/requirements/WorldTree_MVP需求池.md`

文档用途：

- 把后续工程事项按 P0 / P1 / P2 / P3 分类。
- 每条需求提供编号、目的、交付物、验收方式和依赖。
- 后续用户可以直接指定需求编号，例如“做 REQ-CORE-03”。

当前没有修改玩法代码，因此本轮不需要 Godot 启动验证。
## 2026-07-05 Git 忽略规则基线

根据用户准备将项目上传到 GitHub 私密仓库的计划，补充 `.gitignore`。

完成内容：

- 忽略 Godot 4.x 生成缓存：`.godot/`、`.import/`。
- 保留 Godot 资源导入 sidecar：`*.import` 不被忽略，确保贴图导入设置可以进入版本控制。
- 忽略导出包和构建产物：`exports/`、`builds/`、`*.pck`、`*.exe`、移动端包等。
- 忽略 Python / Node 工具缓存、本地 IDE 设置、系统临时文件和 Codex 本地 scratch 状态。

验证状态：

- `git status --ignored` 显示 `.godot/` 和 `tools/__pycache__/` 已被忽略。
- `git check-ignore -v` 确认 `413bf9bf-0238-4177-964a-68b140170f14.png.import` 被 `!*.import` 保留为可追踪文件。
- 本轮只修改版本控制配置和文档，不需要 Godot 启动验证。
## 2026-07-05 GitHub 首次提交准备

用户确认准备将项目推送到 GitHub 私密仓库：

- 远程仓库：`git@github.com:LOGFATAL/WorldTree.git`
- 分支名：`main`
- 根目录临时图片处理：移动到 `assets/`

已完成准备：

- 已向总控线程发送请求：首次提交前，请总控线程将 `docs/` 下用户常查阅的英文 Markdown 文档改为中文文件名，并同步修正文档引用。
- 已将根目录临时图片移动到 `assets/art/imported/`：
  - `assets/art/imported/413bf9bf-0238-4177-964a-68b140170f14.png`
  - `assets/art/imported/413bf9bf-0238-4177-964a-68b140170f14.png.import`
- 已修正该 `.import` 文件内的 `source_file` 路径。

验证状态：

- Godot 4.7 headless 启动验证通过：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码：`0`。

当前暂未执行：

- 暂未 commit。
- 暂未 push。
- 等总控线程完成文档中文命名后，再统一执行第一次提交和推送。


## 2026-07-05 首次 GitHub 提交执行记录

用户确认开始执行第一次版本提交。

提交前检查：

- 文档命名：总控线程已将常用 Markdown 文档改为中文文件名。
- 分支策略：本地分支将从 `master` 改为 `main`。
- 远程仓库：`git@github.com:LOGFATAL/WorldTree.git`。
- 资源体积：当前最大单文件小于 5MB，未发现 GitHub 单文件 100MB 限制风险。
- 临时根目录图片已移动到 `assets/art/imported/`。

提交前验证：

- Godot 4.7 headless 启动验证通过：
  - `D:/Godot/Godot_v4.7-stable_win64.exe --headless --path C:/Users/LOGFATAL/Documents/WorldTree --scene res://scenes/app/boot.tscn --quit-after 5`
  - 退出码：`0`。
提交前补充整理：

- 发现 `scenes/world/root_surface/root_surface_mvp.tscn` 仍作为旧副本存在，且内容落后于当前 `root_surface.tscn`。
- 当前工程没有任何运行时代码或场景引用该旧副本。
- 为避免第一次提交中出现两个根地表主场景，已移动到 `archive/obsolete_scenes/2026-07-05/root_surface_mvp.tscn` 作为历史备份。
## 2026-07-05 需求文档转为正式生产视角

用户指出上一版需求文档仍以 MVP 为出发点，不符合当前已经进入正式生产的判断。

本次调整：

- 将 `docs/requirements/WorldTree_MVP需求池.md` 改名为 `docs/requirements/WorldTree_正式生产需求池.md`。
- 文档定位从“继续补 MVP”改为“第一正式生产切片需求池”。
- 当前原型闭环被记录为“已验证基线”，不再作为后续目标本身。
- 新需求编号改为 `PROD-*` 系列，例如 `PROD-SLICE-01`、`PROD-MAP-01`、`PROD-SAVE-01`。
- 文档明确当前最推荐下一步是先定义第一正式生产切片，再建立正式地图入口和验证脚本。

本轮只改文档，不改 Godot 玩法代码，因此不需要 Godot 启动验证。
## 2026-07-05 正式生产 P0 工程项：验证脚本、文档索引、交互注册

用户要求保留原 `REQ-CORE` 中值得做的部分，并明确跳过数据定义校验升级。本轮完成除 `PROD-CHECK-02` 以外的四项：

1. `PROD-CHECK-01 一键启动验证脚本`
   - 新增 `tools/debug/run_headless_smoke_check.ps1`。
   - 脚本使用 Godot 4.7 无头模式加载 `res://scenes/app/boot.tscn`。

2. `PROD-DOC-01 正式生产文档索引`
   - 新增 `docs/README.md`。
   - 列出需求、技术、资产、进度文档入口。

3. `PROD-INTERACT-01 运行时实例 ID 接入交互物`
   - `InteractionArea` 新增实例 ID 来源模式：节点名兜底 / 自动分配。
   - 动态对象可启用自动分配并调用 `RuntimeInstanceIdService.allocate_instance_id()`。
   - 显式实例 ID 会调用 `reserve_instance_id()`，避免后续编号冲突。

4. `PROD-INTERACT-02 交互注册流程整理`
   - 新增 `autoload/interaction_registry_service.gd`。
   - `InteractionArea` 进入场景树时主动注册，离开场景树时注销。
   - `WaterLoopState` 监听注册服务，动态连接交互物，同时保留场景扫描作为兜底。

额外整理：

- `project.godot` 项目名从 `World Tree MVP` 调整为 `World Tree`。
- `docs/requirements/WorldTree_正式生产需求池.md` 补入 `PROD-INTERACT-01/02`。
- `docs/tech/当前运行时架构.md` 和 `docs/tech/启动链说明.md` 同步记录 `InteractionRegistryService`。

本轮明确未做：

- `PROD-CHECK-02 数据定义校验升级`。
## 2026-07-06 Godot 4.7 Autoload 同名 class_name 修复

用户在 Godot 编辑器中看到解析错误：`Class "EventBus" hides an autoload singleton`。

原因：Godot 4.7 会把 Autoload 单例名和 GDScript `class_name` 都注册到全局命名空间。`project.godot` 中已经有 `EventBus`、`GameClockService` 等 Autoload 名称时，对应脚本不能再声明同名 `class_name`。

本次修复：

- 移除 `autoload/event_bus.gd`、`game_clock_service.gd`、`resource_bank_service.gd`、`feedback_service.gd`、`runtime_instance_id_service.gd`、`interaction_registry_service.gd` 中与 Autoload 同名的 `class_name`。
- 将 `WaterLoopState` 中 `_game_clock` 的类型从 `GameClockService` 改为 `Node`，继续通过 `/root/GameClockService` 使用单例。
- 更新 `docs/tech/启动链说明.md`，记录 Autoload 脚本不声明同名单例类名的规则。

验证：

- Godot 4.7 headless 加载 `res://scenes/app/boot.tscn` 通过，退出码 `0`。
- Godot 4.7 headless editor 打开项目通过，退出码 `0`。
## 2026-07-06 正式生产 P0 收尾：切片、Git 节奏与数据校验

用户要求直接完成三个 P0 项：`PROD-SLICE-01`、`PROD-GIT-01`、`PROD-CHECK-02`。

本次完成：

1. `PROD-SLICE-01 定义第一正式生产切片`
   - 新增 `docs/requirements/第一正式生产切片.md`。
   - 明确第一切片目标、开始状态、完成状态、地图范围、资源、交互物、建筑、世界树阶段、UI、存档范围、资产优先级和不进入第一切片的内容。

2. `PROD-GIT-01 建立正式版本节奏`
   - 新增 `docs/tech/Git版本节奏.md`。
   - 记录何时 commit、何时 push、何时 tag，以及中文完整 commit message 规则。

3. `PROD-CHECK-02 数据定义校验升级`
   - 扩展 `autoload/definition_db.gd`。
   - 新增定义路径清单校验。
   - 新增交互路由表校验，检查路由项类型、重复交互 ID、未知交互 ID、未知动作 ID。
   - 保留正常数据安静通过的原则，校验问题只输出中文 warning，不阻止编辑器启动。

文档同步：

- `docs/README.md` 已指向第一正式生产切片和 Git 版本节奏文档。
- `docs/requirements/WorldTree_正式生产需求池.md` 已更新 P0 状态与下一步推荐。
## 2026-07-06 PROD-MAP-01 第一正式根部地表场景入口

用户确认开始 `PROD-MAP-01 创建第一正式根部地表场景`。

本次完成：

- 新增 `scenes/world/root_surface/root_surface_formal.tscn`。
- `main.tscn` 当前改为加载 `RootSurfaceFormal`，正式生产内容优先进入该场景。
- 旧 `scenes/world/root_surface/root_surface.tscn` 保留为原型验证场景，不删除。
- 正式场景分层为：`MapLayers`、`SetPieces`、`Interactables`、`Actors`、`Systems`、`CameraRig`、`Debug`。
- `Actors` 下新增 `PlayerSpawnPoint`，当前玩家出生点与该标记一致。
- 局部系统集中到 `Systems` 下，并通过导出 NodePath 接回现有控制器和执行器。
- 新增 `docs/tech/根部地表正式场景入口.md`，说明正式场景与原型场景的关系。
- 更新 `docs/README.md`、`docs/tech/启动链说明.md`、`docs/tech/当前运行时架构.md` 和 `docs/requirements/WorldTree_正式生产需求池.md`。

当前保留：

- `MapLayers` 仍实例化运行时生成地图层，后续由 `PROD-MAP-02` 推进正式 TileMapLayer / TileSet 工作流。
- 美术仍为工程占位资源。

## 2026-07-06 PROD-MAP-02 正式 TileMapLayer / TileSet 工作流

用户确认在没有正式美术资源的情况下继续推进代码与工程生产流程。本轮目标不是做最终视觉，而是用工程占位资源建立正式地图生产底板。

本次完成：

- 新增 `assets/tilesets/root_surface_formal_terrain.tres`，作为根部地表正式 TileSet 入口。
- 新增 `scenes/world/root_surface/root_surface_formal_map_layers.tscn`，包含 `TerrainBase`、`TerrainPath`、`TerrainWater`、`TerrainPollution`、`TerrainRevival`、`TerrainDetail` 和 `MapBoundsGuide`。
- 新增 `scripts/world/root_surface_formal_map_layers.gd`，提供 `get_map_size_pixels()`，供像素相机读取地图边界。
- 新增 `tools/tiles/generate_root_surface_formal_map.gd`，可用占位 tile 重新生成 TileSet 与地图层场景。
- `root_surface_formal.tscn` 的 `MapLayers` 已从旧运行时生成层切换为正式地图层场景。
- 新增 `docs/tech/正式TileMapLayer工作流.md`，记录资源位置、分层规则、尺寸规则、重新生成方式和正式美术替换方式。
- 同步更新 `docs/README.md`、`docs/requirements/WorldTree_正式生产需求池.md`、`docs/tech/根部地表正式场景入口.md`、`docs/tech/当前运行时架构.md`、`docs/tech/启动链说明.md` 和 `docs/art_direction/资产替换映射表.md`。

当前说明：

- 正式地图层仍使用工程占位 tile，不代表最终美术。
- 旧 `root_surface_layers.tscn/gd` 保留给原型验证场景，不再作为正式入口地图层。
- 运行 Godot 4.7 console 生成工具时，已有部分 `.tres` 会出现 UID fallback warning；Godot 会按文本路径兜底，本次地图层生成成功。

验证结果：

- Godot 4.7 无头模式加载 `res://scenes/app/boot.tscn` 通过，退出码 `0`。
- Godot 4.7 无头模式加载 `res://scenes/world/root_surface/root_surface_formal.tscn` 通过，退出码 `0`。
- `tools/debug/run_headless_smoke_check.ps1` 通过。
- Godot 4.7 headless editor 打开项目通过，退出码 `0`；`--quit-after` 触发的扫描线程中止 warning 不影响本次验证。

## 2026-07-06 PROD-GAME-01 复苏规则数据化

用户要求继续下一步，本轮选择需求池推荐项 `PROD-GAME-01`。

本次完成：

- 新增 `scripts/definitions/restoration_rule_def.gd`，定义复苏规则 Resource。
- 新增 `data/definitions/restoration/root_surface_first_revival.tres`，配置根部地表首次复苏规则。
- `DefinitionDb` 新增复苏规则路径、加载、查询和校验。
- `WaterLoopState` 的夜晚结算改为读取复苏规则，不再写死“生命芽 +1”。
- `root_surface_formal.tscn` 的 `WaterLoopState` 显式指定 `restoration_rule_id = root_surface_first_revival`。
- 新增 `docs/tech/复苏规则数据化.md`，记录字段、运行时流程和修改方式。
- 同步更新 `docs/README.md`、`docs/requirements/WorldTree_正式生产需求池.md` 和 `docs/tech/当前运行时架构.md`。

当前说明：

- 修改首次复苏奖励时，优先改 `root_surface_first_revival.tres` 的 `rewards`。
- 修改首次复苏反馈时，优先改同一个 `.tres` 的反馈文本字段。
- `WaterLoopState` 和 `DefinitionDb` 对复苏规则使用 `Resource` 弱类型读取，用来避开 Godot 首次扫描新 `class_name` 前 Autoload 找不到类型的问题。

## 2026-07-06 PROD-GAME-02 世界树阶段系统第一版

用户要求把 `PROD-GAME-02` 做掉。

本次完成：

- 新增 `scripts/definitions/world_tree_stage_def.gd`，定义世界树阶段 Resource。
- 新增 `data/definitions/world_tree/root_surface_stage_01_dormant.tres` 和 `root_surface_stage_02_awakened.tres`，当前正式切片至少有 2 个阶段。
- 新增 `scripts/systems/world_tree/world_tree_stage_state.gd`，保存当前世界树阶段并广播阶段变化。
- 新增 `scripts/systems/world_tree/world_tree_action_executor.gd`，世界树交互点现在先尝试推进阶段，条件不足时回退为供水。
- `DefinitionDb` 新增世界树阶段路径、加载、查询和校验。
- `root_surface_formal.tscn` 和保留验证用的 `root_surface.tscn` 接入 `WorldTreeStageState` 与 `WorldTreeActionExecutor`。
- HUD 新增世界树阶段显示，`RuleStateProvider` 负责提供当前阶段与下一阶段消耗快照。
- 新增 `docs/tech/世界树阶段系统第一版.md`，同步更新需求池、架构文档和文档入口。

当前规则：

- 1 阶段：`root_surface_stage_01_dormant`，根须沉睡，起始阶段。
- 2 阶段：`root_surface_stage_02_awakened`，根须苏醒，要求首次复苏并消耗淡水 x2。

验证记录：

- Godot 4.7 无头模式加载 `res://scenes/app/boot.tscn` 通过，退出码 `0`。
- 输出中仅保留既有 `.tres` UID fallback warning，未出现本轮新增解析错误。

补充验证：
- `tools/debug/run_headless_smoke_check.ps1` 使用 Godot 4.7 console 版通过，退出码 `0`。
- Godot 4.7 无头模式加载 `res://scenes/world/root_surface/root_surface_formal.tscn` 通过，退出码 `0`。
- Godot 4.7 无头模式加载 `res://scenes/world/root_surface/root_surface.tscn` 通过，退出码 `0`。
- 单独加载地图场景时出现的 HUD / 交互提示路径 warning 属于预期情况；从 `main.tscn` 进入时这些 UI 节点由主场景提供。

## 2026-07-06 项目教程文档

用户提出当前项目已经初具规模，但自己还不能说非常熟悉代码，需要把现有项目整理成由浅入深的教程，方便后续围绕功能、逻辑、运作方式、编程思维和设计思维继续问答。

本次完成：

- 新增 `docs/tutorial/WorldTree_项目教程.md`。
- 教程按学习路径解释启动链、场景结构、玩家交互链、资源系统、数据定义、世界树阶段、建筑修复、HUD 更新、Autoload 边界和后续扩展方式。
- 更新 `docs/README.md`，把教程作为“项目教程”入口放在文档索引前部。

说明：

- 本次为文档整理，不改 Godot 运行时代码。
- 该教程后续应随架构变化持续维护，尤其是正式存档、目标面板、夜晚结算和更多世界树阶段落地后。

## 2026-07-07 P1 核心需求收尾

用户要求把 P1 中未完成的部分都做掉。本轮对 `PROD-SAVE-01`、`PROD-BUILD-01`、`PROD-UI-01`、`PROD-NPC-01` 做了第一版实现，并对 `PROD-ART-01` 做了工程占位接入记录。

本次完成：

- 新增 `autoload/save_service.gd` 并注册到 `project.godot`，支持一个 `user://save_slot_1.json` 存档槽。
- `RootSurfaceController` 注册正式根部地表的局部状态节点给 `SaveService`，并提供 `F5` 保存、`F9` 读取、`F6` 新游戏入口。
- `SaveService` 当前保存日期、资源、运行时实例 ID、复苏状态、建筑修复状态、净化器等级和世界树阶段。
- `HudController` 和 `hud.tscn` 新增当前目标显示，目标会根据资源、复苏、建筑和世界树阶段推进自动变化。
- `BuildingDef` 新增修复反馈模板字段，`purification_basin_ruin_01.tres` 写入具体中文模板，`BuildingRepairActionExecutor` 改为读取模板。
- 新增 `scenes/actors/twiglings/twigling_placeholder.tscn` 和 `scripts/actors/twiglings/twigling_placeholder.gd`，首片土地复苏后显示嫩枝小人占位。
- 新增 P1 相关技术文档：正式存档 MVP、正式目标面板第一版、第一座正式建筑修复链、嫩枝小人占位第一版。
- 新增 `docs/art_direction/PROD-ART-01工程占位接入.md`，明确正式美术仍待资产线程，当前只完成工程占位接入。
- 更新需求池、文档入口、启动链、运行时架构和数据定义基线。

验证记录：

- `git diff --check` 通过。
- Godot 4.7 console smoke check 加载 `res://scenes/app/boot.tscn` 通过，退出码 `0`。
- Godot 4.7 无头模式加载 `res://scenes/world/root_surface/root_surface_formal.tscn` 通过，退出码 `0`。
- 输出中仍有既有 `.tres` UID fallback warning；单独加载地图场景时仍有缺少 HUD / 交互提示的预期 warning。

当前边界：

- `PROD-ART-01` 不能在没有正式美术资源的情况下宣称最终完成；本轮完成的是工程占位接入和替换原则记录。
- 存档当前只有一个槽位，没有标题界面和存档选择界面。
- 嫩枝小人当前是无碰撞占位表现，不包含任务系统或复杂 AI。

## 2026-07-07 系统与建筑设计库驱动的新项目需求

用户在 `docs/` 下新增 `systems/` 和 `buildings/` 两个设计目录，希望基于系统模块设计和建筑设计整理一份新的项目需求。

本次完成：

- 新增 `docs/requirements/WorldTree_项目需求总纲.md`。
- 需求总纲把新增的系统设计库和建筑设计库整理为长期产品路线、系统需求池、建筑需求池和推荐开发顺序。
- 更新 `docs/README.md`，在“需求与生产范围”中加入项目需求总纲入口。

说明：

- 旧的 `WorldTree_正式生产需求池.md` 仍作为近期工程任务池使用。
- 新的项目需求总纲负责解释长期系统线和建筑线，后续具体开发前再拆成更小的工程任务。

## 2026-07-07 建筑目录表结构规范第一版

用户认可“真正进代码的字段要克制”，并提出建筑目录可以新增一行 `0 / 1` 标记字段是否导出到 `.tres`。本轮先设计建筑目录表结构，不直接改写现有 `建筑目录.tsv`。

本次完成：

- 新增 `docs/buildings/建筑目录表结构规范.md`。
- 规范采用三行表头：第 1 行机器字段、第 2 行中文说明、第 3 行 `.tres` 导出标记。
- 字段分为身份、定位、解锁、放置与场景、系统接口、升级模型、阅读与维护七组。
- 明确第一版建议导出字段和不导出字段，并记录旧版 `建筑目录.tsv` 字段迁移关系。
- 更新 `docs/buildings/建筑系统索引.md`，加入表结构规范入口。

当前边界：

- 尚未迁移 `docs/buildings/data/建筑目录.tsv`。
- 尚未编写 `xlsx -> tsv` 或 `tsv -> tres` 导入脚本。
- 表结构仍等待用户和玩法线程手动审阅与修改。

## 2026-07-07 建筑等级表结构规范第一版

用户认可所有建筑等级先放在一张总表中管理；如果后期某类建筑出现大量独有字段，再追加扩展表。本轮先生成建筑等级表规范和三行表头模板，不覆盖现有 `docs/buildings/data/建筑等级.tsv`。

本次完成：

- 新增 `docs/buildings/建筑等级表结构规范.md`。
- 新增 `docs/buildings/data/建筑等级_三行表头模板.tsv`。
- 建筑等级表采用三行表头：机器字段、中文说明、`.tres` 导出标记。
- 字段分为身份、解锁与前置、升级方式与消耗、运行时数值、能力与规则、UI 与维护信息。
- 明确旧版 `建筑等级.tsv` 到新版字段的迁移关系。
- 更新 `docs/buildings/建筑系统索引.md`，加入建筑等级表规范和模板入口。

当前边界：

- 尚未迁移旧的 `docs/buildings/data/建筑等级.tsv`。
- 尚未编写 `xlsx -> tsv` 或 `tsv -> tres` 导入脚本。
- `capability_ids`、`effect_ids`、`rule_id` 等字段未来可能需要独立定义表。

## 2026-07-07 建筑表管线与等级扩展表修正

用户指出所有建筑等级放在一张大宽表里不合理，例如嫩枝巢庭不应该填写储水或蓄水字段；并提醒建筑数据管线应该是 `xlsx -> tsv -> tres`，不能只设计 TSV。

本次修正：

- 通读 `docs/buildings/categories/` 下五个类别文档：水处理建筑、嫩枝小人巢、根庭家园、根下遗迹与古代设施、天气与生态建筑。
- 将 `docs/buildings/建筑等级表结构规范.md` 改为“建筑等级基础表 + 系统扩展表”方案。
- 等级基础表只保留所有建筑共有字段：身份、前置、升级、通用能力、UI 摘要和维护信息。
- 系统扩展表按真实类别拆分：水处理净化、水处理储水、水网管理、嫩枝巢庭、根庭、遗迹设施、天气生态。
- 新增 `docs/buildings/建筑数据工作簿规范.md`，明确 XLSX 是人工编辑源，TSV 是导出中间层，`.tres` 是 Godot 运行时资源。
- 新增 `docs/buildings/data/建筑数据工作簿模板.xlsx`，包含建筑目录、等级基础、七个系统扩展 sheet 和字段字典。
- 新增 `docs/buildings/data/建筑等级_基础_三行表头模板.tsv`，让它只作为等级基础表模板，不再包含水处理或储水专用字段。
- 更新 `docs/buildings/建筑系统索引.md`，修正原先“TSV 是唯一结构化数据源”的不完整表述。

当前边界：

- 尚未迁移旧的 `docs/buildings/data/建筑等级.tsv`。
- 尚未编写 `xlsx -> tsv` 导出脚本。
- 尚未编写 `tsv -> tres` 生成脚本。
- 扩展表字段仍需用户和玩法线程审阅后再定稿。

## 2026-07-07 清理旧建筑等级宽表模板

用户确认保留 TSV 作为 Git 可读对比层，同时要求清理旧的 `建筑等级_三行表头模板.tsv`。

本次完成：

- 删除旧的 `docs/buildings/data/建筑等级_三行表头模板.tsv`。
- 保留新的 `docs/buildings/data/建筑等级_基础_三行表头模板.tsv` 作为等级基础表模板。
- 更新 `docs/buildings/建筑系统索引.md` 和 `docs/buildings/建筑数据工作簿规范.md`，移除旧模板引用。

## 2026-07-07 建筑表四行表头与 ID 规则统一

用户指出 `01_建筑目录` 之外，`02_等级基础` 和后续扩展 sheet 也存在大写短横线 ID 示例；并询问为什么 `02_等级基础` 后直接跳到 `10_水处理净化`。

本次完成：

- 所有导出 sheet 规范从三行表头升级为四行表头：机器字段、中文说明、数据类型、`.tres` 导出标记。
- 机器 ID 规则统一为小写 snake_case，例如 `water_filter_01`、`water_filter_01_l1`、`tree_stage_02`。
- 机器数组分隔符统一为英文分号 `;`，中文说明字段仍可使用中文标点。
- 新增 `03_升级消耗明细` 和 `04_解锁条件明细` 到工作簿，承接资源消耗和复杂前置条件，避免在单元格里塞二维数据。
- 更新 `docs/buildings/data/建筑数据工作簿模板.xlsx`，加入类型行、`03/04` sheet、lower_snake_case 示例 ID 和英文分号数组。
- 将 `docs/buildings/data/建筑等级_基础_三行表头模板.tsv` 替换为 `docs/buildings/data/建筑等级_基础_四行表头模板.tsv`。
- 更新 `docs/buildings/建筑数据工作簿规范.md`、`docs/buildings/建筑等级表结构规范.md`、`docs/buildings/建筑目录表结构规范.md` 和 `docs/buildings/建筑系统索引.md`。

当前边界：

- `docs/buildings/data/建筑目录.tsv` 和 `docs/buildings/data/建筑等级.tsv` 仍是旧版设计快照，尚未迁移。
- 尚未编写 `xlsx -> tsv` 导出脚本。
- 尚未编写 `tsv -> tres` 生成脚本。

## 2026-07-07 升级消耗表人工录入规则修正

用户明确提出 `03_升级消耗明细` 的 XLSX 人工录入需要更短、更接近数值表的结构，并要求 `id` / 分组字段可留空，由导出 TSV 和 `.tres` 时补全。

本次完成：

- 明确 `03_升级消耗明细` 的人工录入列为 `id`、`level`、`item_id`、`amount`、`consume_timing`、`notes`。
- `id` 和 `level` 在 XLSX 中允许留空，导出器必须向下继承上一条非空值。
- 导出 TSV / `.tres` 时生成 `cost_group_id = id + "_l" + level + "_cost"`。
- 导出 TSV / `.tres` 时生成 `level_id = id + "_l" + level`。
- `item_id` 明确使用数字，后续由 item 表统一定义显示名、类型和运行时含义。
- 建筑配置 ID 不再为了运行时多实例追加 `01` 后缀；配置表使用 `water_filter`，运行时实例 ID 以后由场景或存档系统生成。
- 更新 `docs/buildings/建筑数据工作簿规范.md`、`docs/buildings/建筑等级表结构规范.md`、`docs/buildings/建筑目录表结构规范.md` 和 `docs/buildings/data/建筑等级_基础_四行表头模板.tsv`。

当前边界：

- `docs/buildings/data/建筑数据工作簿模板.xlsx` 当前被表格软件占用，无法直接覆盖。
- 已生成 `docs/buildings/data/建筑数据工作簿模板_待替换.xlsx`，内容已按新规则更新；关闭原工作簿后可替换正式模板文件。

## 2026-07-07 建筑 JSON 源数据第一版

- 根据当前讨论，建筑配置源数据开始从 `xlsx/tsv` 方案转向手写 JSON 源数据，便于表达等级、消耗、解锁条件和系统专属规则的嵌套结构。
- 新增 `data/source/building/water_filter.json`，作为“滤根器官”的第一版建筑源配置样板。
- 本文件采用 `id = 1000` + `building_id = water_filter` 的双标识：数字 ID 用于稳定引用和后续导表，字符串 ID 用于人工阅读和调试。
- 源 JSON 不手写 `level_id`；建筑等级由 `id + level` 定位，导表阶段如有需要再生成调试唯一键。
- `item_id`、`event_id` 等外部引用当前仍是占位值，正式 item / event / building catalog 表确定后需要统一回填。
- 后续建议补 `JSON Schema`，用于校验必填字段、类型、ID 范围、枚举值和外部引用合法性。

## 2026-07-07 建筑 JSON Schema 字段说明

- 新增 `data/schemas/building.schema.json`，用于给 `data/source/building/*.json` 提供中文字段说明、类型提示和基础校验。
- 已给 `data/source/building/water_filter.json` 添加 `$schema`，VS Code 打开该文件时可以通过鼠标悬停查看字段用途。
- Schema 当前覆盖 `water_filter.json` 已使用的字段，包括建筑基础信息、运行时规则、等级数组、升级消耗、解锁条件、水处理配置、天气修正和沉渣规则。
- 约定 JSON 源数据继续保持标准 JSON，不改成 JSONC；字段说明放在 Schema 中，避免后续导表工具还要剥离注释。
- 本机 Python 环境未安装 `jsonschema` 包，因此命令行暂时只验证了 JSON 格式；VS Code 侧的 Schema 提示不受影响。

## 2026-07-07 建筑 JSON 字段瘦身

- 根据用户反馈，`water_filter.json` 顶层移除 `production_stage`、`source_doc`、`role`、`runtime`。
- `levels` 中移除 `level_name`、`design_status`、`world_tree_stage_required`、`upgrade_method`、`requires_night_settlement`。
- 同步更新 `data/schemas/building.schema.json`，避免 VS Code 继续提示已废弃字段。
- 当前保留 `upgrade_days`，因为它属于可能直接影响建造/升级结算的数值字段；如果后续确认升级都即时完成，再移除。
- 当前数据源原则调整为：JSON 只放高价值运行/导表字段，玩法说明、生产阶段、来源文档和设计状态留在 Markdown 文档或任务系统中。

## 2026-07-07 回到 XLSX 建筑表工作流

- 用户确认 JSON + Schema 的维护体验不适合当前手动配表阶段，建筑数据工作流回到 `building.xlsx -> TSV -> TRES`。
- 已检查 `docs/buildings/data/building.xlsx`，当前 sheet 为 `readme`、`catalog`、`upgrade_info`、`upgrade_cost`、`upgrade_cond`。
- 已修正 `upgrade_info` 表头拼写：`upgrda_cost` -> `upgrade_cost`，`upgrda_cond` -> `upgrade_cond`。
- 已将 `upgrade_cond.target_id` 改为 `target`，因为该字段含义由 `condition_type` 决定，不一定是 ID。
- 已同步 `readme`，明确 `upgrade_info.id` 引用 `catalog.id`，`upgrade_cost.id` 和 `upgrade_cond.id` 是组 ID。
- 新增 `docs/buildings/建筑表导出规则.md`，固定四行表头、空白继承、组 ID、数组分隔、跨表引用和导出流程。

## 2026-07-07 全局定义表

- 用户确认 `condition_type` 长期会被建筑、任务、成就、科技树等系统复用，因此不放在 `building.xlsx` 内部。
- 新增 `docs/definitions/data/definitions.xlsx`，当前包含 `condition_type` 和 `condition_operator` 两个数据 sheet。
- 新增 `docs/definitions/通用定义表导出规则.md`，说明全局条件类型、操作符和业务表引用方式。
- 更新 `docs/buildings/建筑表导出规则.md`，要求 `upgrade_cond.condition_type` 和 `upgrade_cond.operator` 引用 `definitions.xlsx`。
- `condition_type` 当前启用 `world_tree` 与 `event`；预留但未启用 `building_level` 与 `item_owned`。
- 尝试直接更新 `docs/buildings/data/building.xlsx` 时文件被表格软件占用，已生成 `docs/buildings/data/building_待替换.xlsx`，其中包含 `tree_level -> world_tree` 和 readme 引用全局定义表的改动。

## 2026-07-07 XLSX 到 TSV 导出脚本

- 用户关闭 `building.xlsx` 后，已用 `building_待替换.xlsx` 替换正式 `docs/buildings/data/building.xlsx`。
- 新增通用脚本 `tools/data/export_xlsx_to_tsv.py`。
- 脚本读取四行表头：字段名、中文说明、类型、导出标记；只导出第 4 行标记为 `1` 的列。
- 当前支持 `int`、`bool`、`String`、`StringName`、`Array[...]` 的基础转换。
- 当前支持通过 `--inherit-column SHEET:FIELD` 指定空白继承字段。
- 已用 `docs/definitions/data/definitions.xlsx` 生成 `definitions_condition_type.tsv` 和 `definitions_condition_operator.tsv`。
- 已用 dry-run 验证 `building.xlsx` 可导出 4 个数据 sheet，但暂未正式生成建筑 TSV。

## 2026-07-07 建筑表 TSV 首次导出

- 已正式导出 `docs/buildings/data/building.xlsx`：
  - `building_catalog.tsv`：7 行。
  - `building_upgrade_info.tsv`：8 行。
  - `building_upgrade_cost.tsv`：6 行。
  - `building_upgrade_cond.tsv`：3 行。
- 导出器的空白继承生效，`upgrade_info.id`、`upgrade_cost.id`、`upgrade_cond.id` 在 TSV 中均已补全。
- 轻量交叉检查结果：`upgrade_info.id` 均能在 `catalog.id` 中找到。
- 当前数据仍未完整：`upgrade_info` 引用了尚未填写的消耗组 `1000103`、`1000104`、`1000105`、`1001100`、`1002100`。
- 当前数据仍未完整：`upgrade_info` 引用了尚未填写的条件组 `1000102`、`1000103`、`1000104`、`1000105`、`1001100`、`1002100`。

## 2026-07-07 building_upgrade_info TSV 转 TRES 试验

- 新增 `scripts/definitions/building_upgrade_info_row_def.gd`，表示 `building_upgrade_info.tsv` 的单行资源。
- 新增 `scripts/definitions/building_upgrade_info_table_def.gd`，表示表级资源，并提供按建筑 ID + 等级查询的方法。
- 新增 `tools/data/export_building_upgrade_info_tsv_to_tres.py`，将 `building_upgrade_info.tsv` 转成表级 `.tres`。
- 已生成 `data/generated/buildings/building_upgrade_info_table.tres`，当前包含 8 行升级主表数据。
- 已新增验证脚本和验证场景：`tools/data/validate_generated_building_upgrade_info_table.gd`、`tools/data/validate_generated_building_upgrade_info_table_node.gd`、`tools/data/validate_generated_building_upgrade_info_table.tscn`。
- Python 转换器语法检查通过，并已重跑生成 `.tres`。
- Godot 4.7 `--check-only --script` 未报告解析错误；但当前 Windows Godot CLI 没有进入运行态 marker 验证，后续需要在编辑器或修正 CLI 调用方式后再做真正加载查询验证。

## 2026-07-07 Dictionary TRES 示例

- 用户询问 `.tres` 是否可以直接保存 `Dictionary`。
- 新增 `scripts/definitions/building_upgrade_info_dictionary_example_def.gd`，只用于演示 Dictionary 字段导出，不参与正式数据流。
- 新增 `data/generated/buildings/building_upgrade_info_dictionary_example.tres`，演示用字符串复合键 `"1000:1"` 和 `Vector2i(1000, 1)` 保存升级行资源。
- 结论：`.tres` 可以保存 Dictionary，但可读性和与 TSV 行表的对应关系都不如 `Array[RowResource]` 清晰；更推荐正式资源用数组保存，运行时再建立 Dictionary 索引。

## 2026-07-07 生成表 manifest 方案记录

- 用户询问以后每新增一张表，是否都要在 `DefinitionDb.reload_definitions()` 中手动增加加载语句。
- 已确认后续改造方向：导表脚本不直接改写 `DefinitionDb.reload_definitions()` 的函数体，而是生成或更新统一的 `data/generated/generated_table_manifest.gd`。
- `DefinitionDb` 后续只实现一次通用加载逻辑：读取 manifest、加载表级 `.tres`、如果表提供 `build_index()` 就调用、再按 `table_id` 缓存。
- 新增表时只更新数据源、生成 `.tres` 和 manifest，避免每张表都手动维护 DefinitionDb 路径代码。
- 已同步记录到 `docs/tech/数据定义基线.md` 和 `docs/buildings/建筑表导出规则.md`；当前仅记录方案，尚未改造代码。

## 2026-07-07 Luban 配置管线验证切片

- 用户提供本机 Luban 主项目 `D:/github/luban` 和示例项目 `D:/github/luban_examples`，并确认后续大概率迁移到 Luban 方案。
- 已运行官方 `Projects/GDScript_json` 示例，确认本机可用 Luban 预编译工具生成 GDScript + JSON。
- 新增 WorldTree 自己的 Luban 实验入口：
  - `data/luban/luban.conf`
  - `data/luban/Defines/building.xml`
  - `data/luban/Datas/building/upgrade_info.xlsx`
  - `tools/luban/gen_gdscript_json.bat`
- 已用当前 `building_upgrade_info.tsv` 数据生成 Luban 源表，并通过 Luban 生成：
  - `scripts/generated/luban/schema.gd`
  - `data/generated/luban/json/building_tbupgradeinfo.json`
- 验证结果：
  - Luban 生成成功。
  - JSON 行数为 8。
  - `id = 1001` 的 `capability_ids` 已正确导出两个能力标签。
  - Godot 4.7 `--check-only --script res://scripts/generated/luban/schema.gd` 通过。
- 关键发现：
  - Luban `mode="map"` 不支持 `id+level` 联合主键，当前改用 `mode="list" index="id+level"`。
  - GDScript 生成结果当前只提供列表访问，后续应由 `DefinitionDb` 或包装服务建立 `id + level` 查询索引。
  - Luban 源表中的简单字符串数组使用英文逗号更稳；旧 TSV 的英文分号数组在迁移时由脚本转换。
- 已新增 `docs/tech/Luban配置管线验证.md` 和 `data/luban/README.md` 记录方案、命令、结论和迁移边界。

## 2026-07-07 Luban Schema 改为 Excel 源表

- 用户明确希望以 Excel 方式维护源表，认为 Excel 比 XML 更好维护、更可读。
- 已将 WorldTree Luban 切片从 XML schema 改为 Excel schema：
  - 新增 `data/luban/Datas/__tables__.xlsx`。
  - 新增 `data/luban/Datas/__beans__.xlsx`。
  - 新增 `data/luban/Datas/__enums__.xlsx`。
  - `data/luban/luban.conf` 改为读取上述三张 Excel schema 表。
  - 删除不再使用的 `data/luban/Defines/building.xml`。
- 处理了 Luban Excel schema 的细节：`__beans__.xlsx` 的 `*fields` 表头必须合并单元格，否则字段组无法正确识别。
- 已用 Excel schema 重新生成 `scripts/generated/luban/schema.gd` 和 `data/generated/luban/json/building_tbupgradeinfo.json`。
- 验证结果：
  - Luban 生成成功。
  - JSON 行数仍为 8。
  - `id = 1001` 的 `capability_ids` 仍正确导出两个能力标签。
  - Godot 4.7 `--check-only --script res://scripts/generated/luban/schema.gd` 通过。
- 已更新 `docs/tech/Luban配置管线验证.md` 和 `data/luban/README.md`，明确正式路线不再手写 XML schema。

## 2026-07-08 Luban 正式迁移第一、二步

- 将 `D:/github/luban_examples/Tools/Luban` 的预编译工具完整复制到 `tools/luban/bin`，固定版本为 Luban `4.10.1`。
- `tools/luban/gen_gdscript_json.bat` 已移除本机绝对路径，改为只调用项目内 `tools/luban/bin/Luban.exe`。
- `.gitignore` 已为 `tools/luban/bin` 增加例外，确保 Luban 可随私有仓库同步到其他开发机器。
- `data/luban/Datas/building/upgrade_info.xlsx` 已改成 `##var / ##type / ##group / ##` 四类内嵌表头，并保留原有 8 条配置数据。
- `data/luban/Datas/__tables__.xlsx` 已将 `building.TbUpgradeInfo.read_schema_from_file` 设为 `true`。
- `data/luban/Datas/__beans__.xlsx` 已移除重复的 `building.UpgradeInfo` 定义，后续仅用于跨表复用的复杂结构。
- 已使用项目内 Luban 重新生成 GDScript 和 JSON；8 条数据、整数类型和 `capability_ids` 数组断言均通过。
- Godot 4.7 对 `res://scripts/generated/luban/schema.gd` 的 `--check-only` 解析检查通过。
- 下一同步点：把 Luban 生成结果接入 `DefinitionDb`，建立 `Vector2i(building_id, level)` 运行时索引；在此之前继续保留旧 TSV/TRES 管线。

## 2026-07-08 配置管线试验文件清理

- 用户决定由独立 `WorldTree-Luban` 线程重新设计正式配置表，并指定 `docs/buildings/data/building.xlsx` 为当前唯一保留的业务工作簿。
- 已清理 JSON + Schema、XLSX -> TSV -> TRES、Luban -> JSON 三套试验链路的数据源、生成物、转换脚本和专属说明文档。
- 已删除建筑升级表的试验 Resource 脚本、生成 TRES、验证场景和旧 TSV 文件。
- 保留正式建筑玩法/分类文档、Godot 当前手写 Resource 系统和 `tools/luban/bin` 工具本体。
- 已更新 `docs/buildings/建筑系统索引.md` 与 `docs/tech/数据定义基线.md`，移除旧 TSV/TRES manifest 路线。
- 用户关闭被占用的 `upgrade_info.xlsx` 后，已删除整个残留的 `data/luban` 目录；当前业务工作簿只保留 `docs/buildings/data/building.xlsx`。

## 2026-07-10 通用游戏日志工具

- 新增 `scripts/core/game_log.gd`，提供无状态静态日志接口，不需要注册 Autoload。
- 已统一定义 `DEBUG / INFO / WARN / ERROR` 四个日志级别，以及配置、交互、采集、库存、设施、建筑、世界树、存档和 UI 等常用分类。
- 日志支持附加结构化 `Dictionary` 上下文；调试构建中的 `DEBUG / WARN / ERROR` 会通过 `get_stack()` 自动定位真实调用文件、函数和行号。
- 底层继续使用 Godot 原生 `print()`、`push_warning()` 和 `push_error()`，文件记录与日志轮换仍交由 Godot 处理。
- 开发构建会把全部日志级别镜像到“输出”面板，`WARN / ERROR` 同时保留 Godot 错误分类；Release 构建默认只保留 `WARN / ERROR`。
- 当前只完成公共工具，不批量替换旧 MVP 输出；后续新正式代码优先使用 `GameLog`，旧输出随所属模块替换时逐步迁移。
- `InteractionService` 的空上下文错误和交互拒绝警告已接入 `GameLog`；拒绝日志会附带完整 `InteractionCtx` 调试字段。
- 已删除 `FacilityComp` 对公开字段的三个无逻辑 getter，修复其与 `Object.get_instance_id()` 的签名冲突；调用方后续直接读取设施组件字段。
- 已删除未被调用的 `ConfigDb.get_tables()`，并将原始 Luban 表引用收为内部 `_tables`，外部继续通过领域 Repo 查询配置。
- `SystemResult` 已增加 `success()` 与 `failure()` 工厂函数，新交互链路不再使用啰嗦的 `new().setup(...)`；为兼容旧 `ActionResult` 暂时保留 `setup()`，并避免与子类旧静态工厂重名。
- 组件命名已统一为 `facility_comp.gd / FacilityComp`；交互目标后续采用业内常见的 `interactable_comp.gd / InteractableComp`，与发起方 `PlayerInteractor` 形成 `Interactor / Interactable` 语义对。
- 后续命名优先采用 Godot 与常见游戏架构术语；文件使用 `snake_case`、类使用 `PascalCase`，仅保留 `id / ui / db / ctx / comp` 等清晰且常用的缩写。
- 污水池场景已由旧 `InteractionArea` 继承结构重建为 `PollutedPool + FacilityComp + MainInteractable + CollisionShape2D`，并正确关联新 `InteractableComp`。
- 已修复 `player.tscn` 对旧 `item_container_component.gd` 路径和 UID 的残留引用；启动场景和污水池独立加载均无红色错误。
- 当前剩余的未使用参数提示来自旧定义校验和旧交互执行接口，暂不作为新交互链路阻塞项，待对应旧模块替换时处理。
- Godot 4.7 编辑器级解析和现有 headless smoke check 均已通过。

## 2026-07-10 新采集交互链路与工程复盘

- 新增抽象 `InteractionHandler`，明确每个动作处理器必须分别实现无副作用的 `can_execute(ctx)` 与正式 `execute(ctx)`。
- `InteractionDispatcher` 改为保存 `InteractAct -> InteractionHandler` 映射；预检和执行均直接按枚举查表，不再遍历旧执行器列表。
- 新增 `CollectHandler` 并注册到 `InteractionService`；旧草案 `CollectionHandler` 已改为与 `COLLECT` 动作一致的命名。
- 玩家通过 `PlayerController.get_item_container()` 暴露物品接收能力；Handler 不再扫描交互者子节点寻找 `Inventory`。
- `InteractableComp.check_interaction()` 已提供给提示 UI 做靠近预检；预检失败会返回 `SystemResult.message`，例如“背包已满。”，且不会修改游戏状态。
- `ItemContainerComp` 原有的总数量容量只是临时模型，已于 2026-07-11 被固定格子与单格堆叠模型替换。
- 采集产出的 item ID、数量、等级与引用完整性已移到 `ConfigDb` 加载阶段统一验证，不再在每次按 E 时重复验证静态配置。
- Handler 只返回 `SystemResult`，不重复输出成功/失败日志；正式执行结果由 `InteractionService` 统一记录并发送 `interaction_finished`。
- 新增 `tests/integration/collect_interaction_test.tscn`：验证空背包预检、采集 `item 1000 x 10`、满背包提示、失败执行不改变库存。
- Godot 4.7 console 实际运行测试通过，marker 为 `[WorldTreeTest] collect interaction passed`；主场景 smoke check 同时通过。

### 后续编码约束

- 新增模块前先确认领域归属、调用频率、依赖方向、失败报告者和数据校验时机，不能只因为模式常见就直接套用。
- 静态配置错误优先在 Luban 生成或 `ConfigDb` 加载阶段检查；运行时只检查会变化的状态和执行边界。
- `can_execute()` 必须无副作用；`execute()` 必须重新确认动态条件，不能把靠近时的预检结果当成执行保证。
- 不允许 Handler 通过遍历场景树猜测依赖；交互者或目标应提供明确、可测试的能力接口或组件引用。
- 不为每个 Handler 重复定义只做日志与 Result 包装的 `_fail()`；结果由 Handler 返回，日志由明确的上层边界统一记录。
- 同一层不得把相同 message 和 changes 同时写日志并再原样塞入 Result；先确定这一层是结果生产者还是结果观察者。
- 双遍历只能用于有明确事务理由的 `preflight + commit`；静态合法性检查不得放进高频交互热路径。
- 修改基类静态 API 前必须检查子类同名方法；GDScript 静态方法不能依赖 C++ 风格的重载或隐藏语义。
- 验证“运行成功”必须使用 `Godot_*_console.exe`、实际场景 marker 和结果断言；GUI 可执行文件快速返回 0 只能证明启动请求已提交，不能证明场景逻辑执行完成。

## 2026-07-11 格子背包与采集原子提交

- Luban 物品表已加入 `max_stack`，生成的 `GlobalConfig.Item` 可以读取每种物品的单格堆叠上限。
- 新增 `ItemConfigRepo`，业务代码通过 `ConfigDb.item` 查询物品定义；修正初始化参数为 `_tables.Tb`，不把完整配置表误传给物品仓库。
- 新增运行时值对象 `ItemStack`，只保存 `item_id` 和 `amount`；`max_stack` 始终来自配置，避免运行时状态和策划数据产生双重来源。
- `ItemContainerComp` 已改为固定格子模型：空格使用 `null`，支持按物品上限堆叠、查询格子副本、原子批量加入、原子移除和只增不减的格子扩容。
- 批量加入会先在格子深层副本中模拟，任意产出放不下时不提交任何变化，避免采集多种产出时出现一半成功、一半丢失。
- `CollectHandler` 已删除旧 `CollectPlan` 和依赖 `assert` 保证提交正确性的逻辑，改为调用容器的 `can_add_items()` 与 `try_add_items()`。
- 采集集成测试使用一个格子的背包验证：污水从 10 补到 `max_stack = 40` 后预检返回“背包已满”，再次执行不会改变库存；marker `[WorldTreeTest] collect interaction passed` 已通过。
- `run_headless_smoke_check.ps1` 已改用 Godot console 可执行文件，并会检查 `SCRIPT ERROR / ERROR / [ERROR]` 输出，避免脚本解析失败时仍误报 passed。
- 新增 `docs/requirements/物品与设施水循环链路开发需求.md`，将后续工作拆为 `FLOW-01` 至 `FLOW-07`；后续可以按编号选择执行，并以需求中的迁移门槛控制旧文件删除。
- `FLOW-01` 已完成自动化验收：新增 `item_container_transaction_test.tscn`，验证跨格堆叠、批量加入/扣除原子性、扣空格子、变化信号和只读格子副本；专项 marker、原采集测试及主场景 smoke check 均通过。
- 已更新 `docs/tutorial/WorldTree_项目教程.md`：明确当前处于新旧交互迁移期，将污水采集改为 `ConfigDb -> InteractionService -> CollectHandler -> ItemContainerComp` 正式链路，并把旧 Router / ActionExecutor 标记为仅服务尚未迁移内容。
- `facility.xlsx` 已新增 `storage_copy`：使用 `level -> storage_key -> StorageInfo` 两层 Map，示例包含净水器 `input/output` 两个 BULK 存储位。
- `__enums__.xlsx` 中已确认存在 `StorageMode(SLOT/BULK)`；`__beans__.xlsx` 已将 `StorageInfo` 更新为 `mode/slot_count/max_amount/item_ids/item_types`，并新增 `StorageLevelInfo.storages`。
- Luban 已成功完成 Schema 加载；完整数据生成暂被 `facility.xlsx` 的 `upgrade!B8` 既有标量 ID 多行/子列错误阻断，本轮未覆盖 `scripts/config` 与 `data/json` 正式生成物。
- 用户与编程线程后续固定分工：用户负责业务代码与配置修改；编程线程负责新增测试脚本/场景、命令行执行、回归检查和验收记录。
- 新增 `facility_storage_config_test.tscn`，验证净水器 `input/output` 的 BULK 模式、容量、物品过滤，以及不存在的 storage key、等级和设施查询；marker `[WorldTreeTest] facility storage config passed` 已通过。
- `FLOW-01` 容器事务测试、污水采集测试和主场景 smoke check 同时回归通过。

## 2026-07-11 显式存储槽位配置

- FLOW-02 存储模型从“整个容器共享一种模式和容量”调整为“每个槽位独立拥有规则和物品堆”。
- `StorageInfo` 已改名为 `StorageSlotInfo`，字段为 `slot_id/mode/max_amount/item_ids/item_types`；旧 `slot_count` 已删除。
- 新增 `StorageGroupInfo.slots`，用于表达 `input/output/main` 等命名存储组所包含的槽位数组。
- `StorageLevelInfo.storages` 当前结构为 `map<string, StorageGroupInfo>`；包装层用于适配 Luban Excel 的多行数组录入，同时为存储组后续扩展访问规则保留清晰边界。
- `facility.xlsx` 的净水器一级配置当前包含 `input/slot_id=0` 与 `output/slot_id=0` 两个 BULK 槽位，容量均为 50，分别限制物品 1000 与 1001。
- Luban Schema 加载、数据校验、GDScript 和 JSON 生成全部通过；生成 JSON 已确认形成 `storage group -> slots[] -> slot fields` 层级。
- 旧 `FacilityConfigRepo.get_storage_info()`、`ItemContainerComp.apply_storage_info()` 和两份存储专项测试仍引用已删除的 `GlobalConfig.StorageInfo/slot_count`，下一步必须按 `StorageGroupInfo + StorageSlotInfo` 重构，当前不应运行 Godot 回归测试。

## 2026-07-12 Luban 配方与通用加工组件

- Luban 正式配置已加入独立 `recipe.xlsx` 和 `facility.xlsx/processing`；配方保存基础处理时间、输入与输出，设施加工配置保存等级、配方 ID、批量倍率和速度倍率。
- `building.TbProcessing` 已注册到 Luban 表定义，生成 `building_tbprocessing.json` 与 `GlobalConfig.BuildingTbProcessing`；净水器 `1001` 一级当前使用配方 `1000`。
- 新增 `RecipeConfigRepo`，并通过 `ConfigDb.recipe` 查询全局配方；`FacilityConfigRepo` 新增设施等级加工配置与指定配方加工参数查询。
- `ItemConfigRepo` 已同步 Luban 当前生成类型 `CommonTbItem/CommonItem`，`ConfigDb` 使用 `_tables.TbItem/TbRecipe/TbProcessing` 完成正式加载。
- 新增 `ProcessingComp`，实现单次通用加工：检查设施配方支持、计算批量输入输出、预检并扣除原料、按 `recipe.speed / speed_multi` 计时、写入产物。
- 加工状态当前包括 `IDLE/RUNNING/BLOCKED_OUTPUT`；加工期间输出仓被其他逻辑占满时保留 `_pending_outputs`，空间恢复后再完整写入，不返还或复制原料。
- `ProcessingComp` 作为设施场景中的独立能力组件读取兄弟 `FacilityComp` 的设施 ID 与等级；`FacilityComp` 继续只承担设施身份，不反向管理所有能力组件。
- 新增 `processing_config_test.tscn`，验证配方 `1000` 与净水器 `1001` 一级加工参数能够通过两个 Repo 正确关联。
- 新增 `processing_comp_test.tscn`，验证原料不足、成功扣料、禁止重复启动、输出阻塞、恢复落仓、状态信号和完成信号。
- 回归 marker `[WorldTreeTest] processing config query passed`、`[WorldTreeTest] FLOW-04 processing component passed`、FLOW-01 容器事务和污水采集测试全部通过；Godot 4.7 主场景 smoke check 通过。
- 下一步进入加工交互与场景接入：建立对应 Handler，将净水器的 `FacilityComp/input/output/ProcessingComp` 组合到正式场景，并继续补齐玩家与设施之间的存取交互。

## 2026-07-13 FLOW-05 设施 UI 与槽位转移基础

- 新增 `UiStateService` 与 `OpenHandler`，净水器 `PRIMARY` 交互现已通过 Luban 配置解析为 `OPEN`，并把完整 `InteractionCtx` 交给 UI 状态服务。
- 净水器场景已组合 `FacilityComp`、input/output `ItemContainerComp`、`ProcessingComp` 和 `InteractableComp`；OPEN 动作的运行时目标为该设施的 `ProcessingComp`。
- 新增可复用 `ItemSlotView` 与 `ItemContainerView`，支持根据运行时容器动态建立槽位、响应槽位变化信号和显示物品名称及数量。
- 新增 `ProcessingView` 与 `ProcessingPanel` 场景骨架；完整面板控制器、鼠标携带状态和上下半屏布局留到下一工作日继续。
- `ItemContainerComp` 新增槽到槽转移、单个源槽自动分配和全部同类物品批量转移；支持部分合并、玩家背包整堆交换、点击槽优先扣除和数量守恒。
- 新增并通过 `item_slot_transfer_test.tscn`，覆盖部分合并、空槽移动、交换、跨容器限制、Ctrl 单堆分配、Shift+Ctrl 同类批量分配、部分容量、不兼容目标和无关物品不变。
- 新增并通过 `open_interaction_test.tscn`，验证净水器 OPEN 动作、`UiStateService` 打开信号、活动上下文和关闭清理。
- 容器事务、设施存储、加工配置、加工组件、容器视图回归测试及主场景 smoke check 全部通过。
- 新增 `docs/tech/当前架构严苛审视与待办清单.md`；明日优先处理槽位输入事件、跨容器信号观察原子性和设施面板运行时闭环。

## 2026-07-13 FLOW-05 设施加工闭环完成

- `ItemSlotView` 只采集鼠标按键与 Ctrl/Shift 状态，`ItemContainerView` 只负责动态槽位显示和输入转发，跨容器业务状态统一归属 `ProcessingPanelController`。
- 鼠标持物改为真实的单槽 `ItemContainerComp`：拿起时立即扣除来源槽，右键和关闭面板时优先归还来源，无法归还时禁止关闭。
- 普通左键支持空槽放置、同物品部分合并和不同物品完整交换；跨容器交换要求双方完整容纳，目标 999 个物品无法回到玩家来源槽时保持全部状态不变，双方各 40 个时交换成功。
- Ctrl 支持玩家与设施之间的单堆快速转移；Shift+Ctrl 支持玩家背包全部同类物品向 input 批量投入，目标容量不足时保留未转移部分。
- `ItemContainerComp` 的跨容器提交改为先同时写入源和目标状态，再发送双方变化信号，避免监听者观察到半提交状态。
- `ProcessingPanel` 已接入 `main.tscn`，包含上半部设施加工区、下半部玩家背包、真实鼠标物品视图、关闭按钮、配方选择、加工进度和启动按钮。
- 面板打开时保存并禁用玩家原进程模式，关闭后原样恢复；`UiStateService` 拒绝重复打开，设施退出场景时自动归还鼠标物品并关闭面板。
- 新增 `processing_panel_controller_test.tscn`；当前 10 个集成测试全部通过，Godot 4.7 主场景 smoke check 通过。

## 2026-07-13 ARCH-05 设施存储装配职责拆分

- 新增 `FacilityStorageBinder`，每个实例显式关联 `FacilityComp`、Luban `storage_key` 与目标 `ItemContainerComp`，并在设施场景就绪时应用槽位配置。
- 净水器使用 `InputStorageBinder` 和 `OutputStorageBinder` 分别初始化 input/output；同一 Binder 类型后续可用于只有存储能力、没有加工能力的箱子等设施。
- `ProcessingComp` 已删除 storage 配置查询和容器初始化，只保留配方、扣料、计时、产出与输出阻塞职责。
- Godot 4.7 全量扫描后新脚本 UID 正常注册；10 个集成测试和主场景 smoke check 全部通过。

## 2026-07-13 通用设施面板与加工详情拆分

- 新增 `FacilityUiComp`，由设施场景显式提供 `FacilityComp`、具体详情场景和运行时详情目标；净水器 OPEN 上下文不再直接暴露 `ProcessingComp`。
- 新增抽象 `FacilityDetailView` 与值对象 `FacilityContainerBinding`，统一详情视图的 setup/teardown 生命周期以及容器可取、可放和快捷投入权限。
- 新增通用 `FacilityPanelController` 和 `facility_panel.tscn`，公共层统一负责玩家冻结、背包、真实鼠标持物、普通拿放、完整交换、Ctrl/Shift+Ctrl 转移、关闭归还和目标销毁清理。
- `ProcessingView` 已只保留配方选择、加工启动、状态与进度刷新以及 input/output 容器绑定；标题、关闭按钮、玩家背包和反馈区域已移到公共面板。
- 净水器通过 `FacilityUiComp` 把 `processing_view.tscn` 路由到 `ProcessingComp`；`main.tscn` 已用 `FacilityPanel` 替换旧 `ProcessingPanel`。
- 删除旧 `processing_panel.tscn`、`ProcessingPanelController` 及其旧集成测试；正式运行路径中已无旧控制器引用。
- 新增 `facility_panel_controller_test.tscn`，覆盖动态详情加载、重复打开保护、加工按钮、容器权限、鼠标归还、快捷转移、跨容器交换和设施销毁。
- Godot 4.7 全工程解析、10 个集成测试和主场景 smoke check 全部通过。
