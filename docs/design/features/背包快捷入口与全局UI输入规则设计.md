# 背包快捷入口与全局 UI 输入规则设计

## 1. 文档状态

| 字段 | 内容 |
|---|---|
| 设计状态 | 已冻结 |
| 文档版本 | 1.0 |
| 更新日期 | 2026-07-14 |
| 冻结日期 | 2026-07-14 |
| 待确认问题 | 0 |
| 实现状态 | 已完成 |
| Godot 版本 | 4.7 stable |

本文是“背包快捷入口与全局 UI 输入规则”的唯一权威实现依据。实现任务不得复制 `FacilityPanelCtrl` 的鼠标持物和物品转移代码，不得继续在 `PlayerInteractor`、设施面板和玩家面板中分别硬编码按键。

本设计只冻结玩家面板、模态 UI 状态、公共物品会话和输入层边界。计时采集、按住 E 连续采集、掉落物、人物属性、装备、技能、任务、设置和调试控制台均不在本轮实现。

## 2. 设计结论摘要

1. 世界状态按 B 打开统一的 `PlayerPanel`，当前第一版只显示玩家背包。
2. `PlayerPanel` 预留 `PlayerTabs` 和 `DetailHost`，但第一版隐藏，不创建空的技能、任务或设置页面。
3. 新增非 Autoload 的 `ItemUiSessionCtrl`，由设施面板和玩家面板共同使用。
4. `ItemUiSessionCtrl` 唯一持有鼠标物品、来源记录、容器绑定、物品转移事务和玩家冻结状态。
5. `FacilityPanelCtrl` 只保留设施详情、设施生命周期和面板显示，不再持有公共物品事务。
6. `UiStateService` 使用 `NONE / PLAYER_PANEL / FACILITY` 三种模态状态，并保证同时最多打开一个面板。
7. 新增场景级 `GameInputCtrl`，通过 InputMap 和 `_unhandled_input()` 统一处理 B、E、Esc。
8. `PlayerInteractor` 不再读取键盘，只保留 `try_interact()`。
9. 独立玩家面板中 E 被消费但不执行任何动作；B 和 Esc 安全关闭。
10. 设施面板中 E 和 Esc 安全关闭；B 被消费但不执行任何动作。
11. Space 不再是交互键。
12. 关闭面板前按“原来源槽 -> 原来源容器 -> 玩家背包 -> 拒绝关闭”的顺序安置鼠标物品。
13. 设施节点消失且物品仍无法归还时，自动进入玩家面板恢复模式，不丢弃物品。
14. `FacilityContainerBinding` 改为 `ItemContainerBinding`，`quick_deposit_target` 改为 `quick_transfer_target`。
15. 普通提示和未来 `RepairOverlay` 不占用模态状态；模态面板打开期间暂时隐藏，关闭后重新路由。
16. `GameInputCtrl` 同时提供经过 UI 屏蔽的 interact held 状态，为后续计时采集保留可靠入口。
17. 所有新类、文件、节点和变量统一使用 `Ctrl`，不使用 `Controller`。

## 3. 设计复盘与强制检查项

### 3.1 本次暴露的问题

之前的通用设施面板设计检查了 `ProcessingView`、`WorldTreeView` 等设施详情是否能复用 `FacilityPanel`，但没有继续检查鼠标持物和物品事务是否存在第二个消费者。

结果是：

- `ItemContainerView` 的显示得到复用。
- 鼠标持物、来源记录、交换、快捷转移和玩家冻结仍被写进 `FacilityPanelCtrl`。
- 当独立玩家背包成为第二个入口时，`FacilityPanelCtrl` 中约 600 行逻辑无法直接复用。

这属于设计评审遗漏，不是新需求必然造成的返工。

### 3.2 后续设计门禁

每个有状态行为都必须单独回答：

1. 状态由谁持有？
2. 状态生命周期是否真的与当前节点一致？
3. 是否存在或即将出现第二个消费者？
4. 第二个消费者出现时是否需要复制业务代码？
5. 当前对象是否同时负责界面布局、输入、生命周期和领域事务？
6. 删除当前第一个消费者后，这项能力是否仍具有独立价值？
7. 第二消费者、相似消费者和边界异类是否都经过压力测试？

以后不能只检查“视图能否复用”，还必须检查“有状态行为和事务能否复用”。

## 4. 目标

- 让玩家在世界状态按 B 打开自己的背包。
- 让玩家面板、设施面板和世界交互使用一致且不会穿透的输入规则。
- 让鼠标持物只有一份运行时真相。
- 让设施面板与玩家面板复用同一套拿取、放置、合并、交换和关闭归还逻辑。
- 保证关闭失败时物品不丢失、玩家不被错误恢复、UI 状态不被提前清空。
- 为以后的人物详情页和计时交互保留明确边界，但不提前实现其业务。
- 让未来调试控制台可以获得更高输入优先级，而不推翻当前输入结构。

## 5. 非目标

- 不实现人物属性、装备、技能、任务或设置页面。
- 不冻结未来 PlayerPanel 的正式页签列表。
- 不实现快捷键重绑定界面。
- 不实现游戏手柄默认映射。
- 不实现物品拖拽、拆分堆叠或右键放置单个物品。
- 不实现掉落物或关闭失败时掉落到地面。
- 不实现计时采集、采集进度条、连续采集状态机或采集产出反馈。
- 不实现调试控制台。
- 不修改 Luban Schema 或配置表。
- 不建立覆盖所有未来 UI 的通用窗口框架。

## 6. 术语与状态

### 6.1 模态面板

会冻结玩家并独占当前 UI 操作的全屏或窗口面板：

- `PlayerPanel`
- `FacilityPanel`

### 6.2 非模态提示

不会冻结玩家、不占用当前面板状态：

- `InteractionPrompt`
- 未来 `RepairOverlay`

### 6.3 物品 UI 会话

从模态物品面板打开，到鼠标物品清空并安全关闭的完整生命周期。一次只能存在一个 `ItemUiSessionCtrl` 活动会话。

## 7. 玩家操作矩阵

| 当前状态 | E / `interact` | B / `player_panel_toggle` | Esc / `ui_cancel` |
|---|---|---|---|
| 世界状态 | 执行当前世界交互 | 打开 PlayerPanel | 当前不处理 |
| PlayerPanel | 消费输入，无动作 | 安全关闭 PlayerPanel | 安全关闭 PlayerPanel |
| FacilityPanel | 安全关闭 FacilityPanel | 消费输入，无动作 | 安全关闭 FacilityPanel |
| RepairOverlay | 执行修复或当前交互 | 打开 PlayerPanel | 当前不处理 |
| 普通 InteractionPrompt | 执行当前交互 | 打开 PlayerPanel | 当前不处理 |

补充规则：

- B 在 FacilityPanel 中不会切换到 PlayerPanel。
- E 在 PlayerPanel 中不会关闭，也不会执行世界交互。
- 面板关闭失败时，触发关闭的输入仍然被消费。
- GUI 控件先处理输入；被输入框等 GUI 控件消费的按键不会继续进入 `GameInputCtrl`。
- 当前世界状态下 Esc 保持未处理，未来可以由暂停菜单或其他更高层系统接管。

## 8. 总体结构

```text
InputMap
-> GameInputCtrl
   -> UiStateService
   -> PlayerInteractor.try_interact()
   -> PlayerPanelCtrl.try_close_panel()
   -> FacilityPanelCtrl.try_close_panel()

UiStateService
-> PLAYER_PANEL: PlayerPanelCtrl
-> FACILITY: FacilityPanelCtrl
-> active_modal_changed: InteractionUiCtrl

PlayerPanelCtrl -------------------┐
                                  ├-> ItemUiSessionCtrl
FacilityPanelCtrl -----------------┘

ItemUiSessionCtrl
-> ItemContainerBinding
-> ItemContainerView
-> ItemContainerComp
```

## 9. UiStateService

### 9.1 模态状态

```gdscript
enum ModalUi {
    NONE,
    PLAYER_PANEL,
    FACILITY,
}
```

运行时状态：

```gdscript
var active_modal: ModalUi = ModalUi.NONE
var active_player: PlayerCtrl = null
var active_context: InteractionCtx = null
```

不变量：

1. `NONE` 时 `active_player` 和 `active_context` 必须为空。
2. `PLAYER_PANEL` 时必须存在有效 `active_player`，`active_context` 必须为空。
3. `FACILITY` 时必须存在有效 `active_player` 和 `active_context`。
4. 同时最多存在一个模态面板。
5. 关闭预检完成前不得清空状态。
6. `RepairOverlay` 和 `InteractionPrompt` 不进入该状态机。

### 9.2 信号

```gdscript
signal active_modal_changed(previous: ModalUi, current: ModalUi)
signal player_panel_open_requested(player: PlayerCtrl, reuse_item_session: bool)
signal facility_panel_open_requested(ctx: InteractionCtx)
```

### 9.3 建议接口

```gdscript
func open_player_panel(player: PlayerCtrl) -> SystemResult
func open_facility_panel(ctx: InteractionCtx) -> SystemResult
func commit_close(expected: ModalUi) -> SystemResult
func recover_facility_to_player_panel() -> SystemResult
func is_modal_open() -> bool
```

`UiStateService` 只管理状态和打开冲突，不移动物品、不冻结玩家、不保存鼠标物品，也不直接操作场景节点。

### 9.4 打开冲突

```text
NONE -> PLAYER_PANEL     允许
NONE -> FACILITY         允许
PLAYER_PANEL -> FACILITY 拒绝
FACILITY -> PLAYER_PANEL 普通请求拒绝
FACILITY -> PLAYER_PANEL 仅设施失效恢复流程允许
```

正常玩法不存在直接切换。玩家必须先成功关闭当前面板，再通过下一次输入打开另一个面板。

## 10. GameInputCtrl

### 10.1 所有权

`GameInputCtrl` 是 `Main` 场景中的普通 `Node`，不是 Autoload。它统一处理当前玩家的世界交互和模态面板快捷键。

它负责：

- 读取 InputMap action。
- 根据 `UiStateService.active_modal` 选择唯一分支。
- 在执行动作前消费已识别输入。
- 调用 `PlayerInteractor.try_interact()`。
- 请求打开 PlayerPanel。
- 请求当前面板安全关闭。
- 向后续系统提供经过 UI 屏蔽的 interact held 状态。

它不负责：

- 具体交互业务。
- 物品事务。
- 面板布局。
- 设施或玩家详情。
- 计时采集状态机。

### 10.2 Godot 输入入口

键盘和未来可映射游戏输入统一在：

```gdscript
func _unhandled_input(event: InputEvent) -> void
```

中处理。

Godot 4.7 的传播顺序为：

```text
_input
-> Control._gui_input
-> _shortcut_input
-> _unhandled_key_input
-> _unhandled_input
```

因此当前选择具备以下结果：

- GUI 可以先消费输入。
- 当前游戏快捷键只处理 GUI 未处理的事件。
- 未来调试控制台可在 `_input()` 中优先消费事件。
- 世界输入不会与槽位 GUI 输入争抢。

官方依据：

https://docs.godotengine.org/en/4.7/tutorials/inputs/inputevent.html#how-does-it-work

### 10.3 InputMap

第一版新增或确认：

| Action | 默认按键 | 说明 |
|---|---|---|
| `interact` | E | 世界交互和未来 held-interact |
| `player_panel_toggle` | B | 打开或关闭 PlayerPanel |
| `ui_cancel` | Esc | 关闭当前模态面板 |

Space 从交互输入中移除，不保留为 `interact` 的第二按键。

本需求不顺手迁移玩家移动的 WASD 硬编码；移动输入统一属于后续独立清理。

### 10.4 事件消费

识别到当前状态需要处理或明确忽略的输入后，必须先调用：

```gdscript
get_viewport().set_input_as_handled()
```

再执行打开、关闭或交互调用。

需要消费的无动作输入：

- PlayerPanel 中的 E。
- FacilityPanel 中的 B。

关闭失败也不得把同一事件继续传给世界交互。

按键事件只接受首次按下，`event.is_echo()` 为 true 时直接忽略。不得重新使用 `_process()` 和 `Input.is_action_just_pressed()` 触发一次性交互。

### 10.5 单事件单分支

一次输入开始时先取得 `active_modal` 快照，然后只执行一个分支。

例如世界状态按 E 打开设施：

```text
读取快照 NONE
-> 消费 E
-> PlayerInteractor.try_interact()
-> 调用链中打开 FacilityPanel
-> 本次输入结束
```

不能在交互返回后再次读取新状态并用同一个 E 关闭刚打开的面板。

## 11. 后续计时交互扩展约束

本节只冻结输入层契约，不设计 CollectAction 的计时、重入、进度条、产出或反馈。

### 11.1 just_pressed 与 held

`interact` 必须同时支持：

- 事件级 just-pressed：由 `_unhandled_input()` 启动一次世界交互。
- 帧级 held：由 `GameInputCtrl` 提供经过 UI 屏蔽的查询。

建议接口：

```gdscript
func is_world_interact_held() -> bool
func suppress_interact_until_release() -> void
```

未来计时采集系统不得直接使用：

```gdscript
Input.is_action_pressed(&"interact")
```

它只能读取 `GameInputCtrl.is_world_interact_held()` 或后续由该接口演化出的输入状态对象。

### 11.2 屏蔽到松开

`GameInputCtrl` 维护：

```gdscript
var _interact_suppressed_until_release: bool = false
```

`GameInputCtrl._process()` 只允许观察物理 `interact` 是否已经松开，并在松开后清除该标记。它不得在轮询中调用 `try_interact()`、打开面板或启动任何玩法行为。

以下情况必须屏蔽 interact，直到玩家真正松开 E：

- E 被用于关闭 FacilityPanel。
- 任意方式关闭模态面板时，物理 interact 仍处于按住状态。
- 未来调试控制台打开并接管输入。
- 其他高优先级 UI 明确消费 interact。

屏蔽期间，即使 `UiStateService` 已恢复为 `NONE`，`is_world_interact_held()` 仍返回 `false`。

### 11.3 面板与持续采集

未来世界状态按住 E 的预期兼容行为：

```text
just_pressed
-> 开始一轮计时采集
-> 本轮未完成前不重入
-> 完成后查询 is_world_interact_held()
-> 仍为 true 时开始下一轮
```

本设计只保证输入层能区分按下、按住、被 UI 屏蔽和松开。单轮锁、`time_cost`、计时与产出由未来采集设计负责。

### 11.4 RepairOverlay 与控制台

- `RepairOverlay` 是非模态 UI，不改变 `active_modal`，因此不会误阻断 held-interact。
- 未来调试控制台具有最高输入优先级，必须在 `_input()` 消费事件，并让 `is_world_interact_held()` 返回 `false`。
- 调试控制台的具体状态和接口不在本需求实现。

## 12. PlayerInteractor

删除：

- `_process()` 中的键盘轮询。
- `KEY_E`。
- `KEY_SPACE`。
- `_interact_held`。

保留：

```gdscript
func try_interact() -> bool
func get_active_interactable() -> Area2D
signal active_interactable_changed(interactable: Area2D)
```

`PlayerInteractor` 继续负责范围、候选目标和最近目标，不负责判断当前 UI 是否打开。

## 13. ItemUiSessionCtrl

### 13.1 定位

`ItemUiSessionCtrl` 是 `UiRoot` 下唯一的公共物品 UI 会话控制器，不是 Autoload。

它相当于设施面板和玩家面板共用的“鼠标手”。任何时刻最多存在一个活动会话。

### 13.2 持有状态

```gdscript
const CURSOR_SLOT_ID: int = 0

var _active_player: PlayerCtrl = null
var _player_previous_process_mode: int
var _player_container: ItemContainerComp = null
var _bindings: Array[ItemContainerBinding] = []
var _cursor_origin_container: ItemContainerComp = null
var _cursor_origin_slot_id: int = -1
```

场景子节点：

```text
ItemUiSession                       Control
├── CursorContainer                Node + ItemContainerComp
└── CursorItemView                 ItemSlotView
```

### 13.3 负责

- 绑定和断开全部 `ItemContainerView.slot_clicked`。
- 鼠标单槽物品容器。
- 鼠标物品来源记录。
- 鼠标物品跟随显示。
- 普通拿取、放置、合并和完整交换。
- Ctrl 单堆快捷转移。
- Shift+Ctrl 全部同类快捷转移。
- 读取 `ItemContainerBinding` 的拿取和放入权限。
- 右键归还。
- 关闭前归还。
- 玩家冻结和原 `process_mode` 恢复。
- 设施失效后的会话保留与绑定替换。

全局 `_input()` 只在会话活动且鼠标容器非空时拦截右键，并立即消费该事件。鼠标容器为空时不得在全局层吞掉右键，以免堵死未来槽位菜单或拆分堆叠功能。

### 13.4 不负责

- 显示设施标题。
- 创建 FacilityDetailView。
- 显示人物页签。
- 管理 `UiStateService` 状态。
- 决定 B、E、Esc 的语义。
- 执行物品容器底层事务。

### 13.5 建议接口

```gdscript
signal feedback_requested(message: String)

func begin_session(player: PlayerCtrl, bindings: Array[ItemContainerBinding]) -> SystemResult
func replace_bindings(bindings: Array[ItemContainerBinding]) -> SystemResult
func try_handle_slot_input(...) -> SystemResult
func try_return_cursor_item() -> SystemResult
func try_prepare_close() -> SystemResult
func end_session() -> void
func is_active() -> bool
func is_cursor_empty() -> bool
```

`replace_bindings()` 只用于保持同一玩家和鼠标物品的设施失效恢复流程，不允许被普通面板切换滥用。

## 14. ItemContainerBinding

当前 `FacilityContainerBinding` 的字段本身不属于设施专用能力。出现 PlayerPanel 和未来装备槽后，正式改为：

```gdscript
class_name ItemContainerBinding
extends RefCounted

var view: ItemContainerView
var container: ItemContainerComp
var allow_take: bool
var allow_put: bool
var quick_transfer_target: bool
```

规则：

1. 玩家背包绑定始终允许拿取和放入。
2. 玩家背包本身不是 `quick_transfer_target`。
3. 一次会话最多存在一个 `quick_transfer_target`。
4. PlayerPanel 第一版只有玩家背包，因此没有快捷转移目标。
5. PlayerPanel 中 Ctrl 或 Shift+Ctrl 点击物品时不得移动物品，只返回“当前界面没有快捷转移目标”的反馈。
6. 未来人物装备槽可以提供 `ItemContainerBinding`，但不在本需求实现。

`quick_deposit_target` 正式改名为 `quick_transfer_target`，因为该规则以后不再限定为“玩家向设施投入”。

## 15. 玩家冻结

玩家冻结由 `ItemUiSessionCtrl` 持有，不由 `UiStateService` 或各面板分别实现。

开始会话：

```text
保存 player.process_mode
-> player.process_mode = PROCESS_MODE_DISABLED
```

正常结束：

```text
确认鼠标物品为空
-> 断开容器视图
-> 恢复保存的 process_mode
-> 清空玩家引用
```

不变量：

- 关闭失败时不恢复玩家。
- FacilityPanel 恢复切换到 PlayerPanel 时不结束会话、不重复保存 `process_mode`。
- 玩家原本就是 disabled 时，关闭后仍恢复为 disabled。
- 当前 Main 运行期间，PlayerPanel、FacilityPanel 和 ItemUiSession 节点必须常驻，不允许单独销毁。
- 地图或玩家切换必须先结束当前模态 UI；正式地图切换规则以后独立设计。

## 16. 鼠标物品归还规则

### 16.1 统一顺序

关闭面板或执行全局右键归还时：

```text
1. 尝试归还原来源槽
2. 尝试归还原来源容器的其他可用槽位
3. 尝试归还玩家背包
4. 仍有剩余则返回失败并保留鼠标物品
```

如果来源容器就是玩家背包，第三步不得重复执行。

归还到原来源属于事务回滚，不受 `allow_put` 限制。例如设施 output 槽虽然不允许玩家手动放入，但玩家刚从该槽拿出的物品仍允许退回。

### 16.2 部分归还

前一步只接收部分数量时，剩余部分继续执行下一步。失败时已经安全归还的部分保留在目标容器，未归还部分继续留在鼠标容器，不复制也不删除物品。

### 16.3 未来掉落物

当前没有正式掉落物系统，因此最终失败保持 UI 打开或进入恢复模式。

未来掉落物设计完成后，可以重新评审：

```text
玩家背包仍无法接收
-> 在玩家附近生成掉落物
-> 清空鼠标容器
-> 允许关闭
```

不得在本需求中用临时场景节点模拟掉落物。

## 17. PlayerPanel

### 17.1 定位

当前按 B 打开的界面正式命名为 `PlayerPanel`，而不是 `InventoryPanel`。背包只是第一版可用内容，未来人物相关视图继续复用同一外壳。

### 17.2 场景树

```text
PlayerPanel                         Control
├── Dimmer                         ColorRect
├── Center                         CenterContainer
│   └── WindowPanel                PanelContainer
│       └── PanelMargin            MarginContainer
│           └── RootVBox           VBoxContainer
│               ├── Header         HBoxContainer
│               │   ├── TitleLabel Label
│               │   ├── Spacer     Control
│               │   └── CloseButton Button
│               ├── PlayerTabs     TabBar
│               ├── DetailHost     MarginContainer
│               ├── Separator      HSeparator
│               ├── PlayerCenter   CenterContainer
│               │   └── PlayerInventoryView ItemContainerView
│               └── FeedbackLabel  Label
```

### 17.3 第一版显示

```text
PlayerTabs.visible = false
DetailHost.visible = false
Separator.visible = false
PlayerCenter.visible = true
```

第一版不创建空 Tab、不创建占位人物视图，也不定义页签枚举。

### 17.4 后续扩展边界

未来人物属性、装备、技能和任务可以进入 `DetailHost`。具体页签可以决定 `PlayerCenter` 是否显示：

- 人物属性或装备页可能同时显示背包。
- 任务或设置页可能隐藏背包以获得更多空间。

“设置”最终是否属于 PlayerPanel 仍需以后评审，本设计只保留 DetailHost，不冻结正式功能列表。

## 18. FacilityPanel 迁移

从 `FacilityPanelCtrl` 移出：

- CursorContainer。
- CursorItemView。
- 鼠标跟随更新。
- 来源记录。
- `try_handle_slot_input()`。
- 普通拿取、放置、合并、交换。
- Ctrl 和 Shift+Ctrl 快捷转移。
- 关闭归还。
- 玩家冻结与恢复。

保留：

- 设施标题。
- `FacilityUiComp` 和详情目标。
- FacilityDetailView 创建、setup、teardown。
- 收集详情视图提供的 `ItemContainerBinding`。
- 设施目标 `tree_exiting` 处理。
- 设施详情反馈。
- 面板显示和关闭按钮。

FacilityPanel 打开后，把玩家背包绑定与详情绑定统一交给 `ItemUiSessionCtrl.begin_session()`。

## 19. 打开与关闭调用链

### 19.1 世界状态按 B

```text
GameInputCtrl 收到 player_panel_toggle
-> 读取 active_modal == NONE
-> set_input_as_handled()
-> UiStateService.open_player_panel(player)
-> active_modal_changed(NONE, PLAYER_PANEL)
-> InteractionUiCtrl 隐藏提示
-> player_panel_open_requested(player, false)
-> PlayerPanelCtrl 绑定玩家背包
-> ItemUiSessionCtrl.begin_session()
-> 冻结玩家
-> 显示 PlayerPanel
```

### 19.2 世界状态按 E 打开设施

```text
GameInputCtrl 收到 interact
-> 读取 active_modal == NONE
-> set_input_as_handled()
-> PlayerInteractor.try_interact()
-> InteractionService
-> OpenHandler
-> UiStateService.open_facility_panel(ctx)
-> active_modal_changed(NONE, FACILITY)
-> InteractionUiCtrl 隐藏提示
-> facility_panel_open_requested(ctx)
-> FacilityPanelCtrl 创建详情和绑定
-> ItemUiSessionCtrl.begin_session()
-> 冻结玩家
-> 显示 FacilityPanel
```

### 19.3 正常安全关闭

```text
GameInputCtrl 或 CloseButton 请求关闭
-> 当前 PanelCtrl 调用 ItemUiSessionCtrl.try_prepare_close()
-> 归还成功
-> PanelCtrl 解绑和隐藏自身
-> ItemUiSessionCtrl.end_session()
-> 恢复玩家 process_mode
-> UiStateService.commit_close(expected_modal)
-> active_modal_changed(previous, NONE)
-> InteractionUiCtrl 重新路由当前交互目标
```

### 19.4 关闭失败

```text
try_prepare_close() 失败
-> 不隐藏面板
-> 不结束 ItemUiSession
-> 不恢复玩家
-> 不修改 active_modal
-> 显示失败反馈
```

## 20. 设施失效恢复

设施详情目标离开场景树时：

```text
FacilityPanelCtrl 收到 tree_exiting
-> ItemUiSessionCtrl.try_prepare_close()
```

成功：正常关闭 FacilityPanel。

失败：

```text
拆除失效 FacilityDetailView
-> 隐藏 FacilityPanel
-> 不结束 ItemUiSession
-> 不恢复玩家
-> UiStateService.recover_facility_to_player_panel()
-> active_modal 从 FACILITY 变为 PLAYER_PANEL
-> player_panel_open_requested(player, true)
-> PlayerPanelCtrl 绑定玩家背包视图
-> ItemUiSessionCtrl.replace_bindings()
-> 显示 PlayerPanel 和错误反馈
```

该流程只用于设施目标失效，不作为普通 FacilityPanel -> PlayerPanel 切换方式。

如果玩家背包仍没有空间，PlayerPanel 保持打开，鼠标物品继续存在。未来掉落物系统再替换最终失败分支。

## 21. InteractionUiCtrl 与 RepairOverlay

`InteractionUiCtrl` 监听：

```gdscript
UiStateService.active_modal_changed
PlayerInteractor.active_interactable_changed
```

规则：

```text
active_modal != NONE
-> 隐藏 InteractionPrompt
-> 隐藏未来 RepairOverlay

active_modal == NONE
-> 根据当前 active_interactable 重新路由
```

从 FACILITY 恢复到 PLAYER_PANEL 时仍然是模态状态，提示不应短暂闪现。

`RepairOverlay` 仍是非模态 UI：

- 不进入 `UiStateService.ModalUi`。
- 不冻结玩家。
- E 继续执行当前交互。
- B 可以打开 PlayerPanel。
- PlayerPanel 关闭后重新显示当前有效的 RepairOverlay。

这与《破损设施修复与Level0激活设计》的职责边界一致。

## 22. 场景树

```text
Main                              Node
├── ServicesRoot                  Node
├── WorldRoot                     Node2D
│   └── RootSurfaceFormal
├── UiRoot                        CanvasLayer
│   ├── Hud
│   ├── InteractionPrompt
│   ├── FacilityPanel
│   ├── PlayerPanel
│   ├── ItemUiSession
│   └── InteractionUiCtrl         Node
└── GameInputCtrl                 Node
```

`ItemUiSession` 的 CursorItemView 必须显示在两个模态面板之上，但其根 Control 不得拦截普通鼠标事件。

## 23. 文件边界

### 23.1 新增

```text
scripts/input/game_input_ctrl.gd
scripts/ui/components/item_ui_session_ctrl.gd
scenes/ui/components/item_ui_session.tscn
scripts/ui/player/player_panel_ctrl.gd
scenes/ui/player/player_panel.tscn
tests/integration/item_ui_session_ctrl_test.gd
tests/integration/item_ui_session_ctrl_test.tscn
tests/integration/player_panel_ctrl_test.gd
tests/integration/player_panel_ctrl_test.tscn
tests/integration/game_input_ctrl_test.gd
tests/integration/game_input_ctrl_test.tscn
tests/integration/ui_state_service_test.gd
tests/integration/ui_state_service_test.tscn
```

对应 `.uid` 由 Godot 生成并随脚本提交。

### 23.2 重命名

```text
scripts/ui/facility/facility_container_binding.gd
-> scripts/ui/components/item_container_binding.gd

class_name FacilityContainerBinding
-> class_name ItemContainerBinding

quick_deposit_target
-> quick_transfer_target
```

### 23.3 修改

```text
project.godot
autoload/ui_state_service.gd
scripts/actors/player/player_interactor.gd
scripts/ui/facility/facility_panel_ctrl.gd
scripts/ui/facility/facility_detail_view.gd
scripts/ui/facility/processing_view.gd
scripts/ui/facility/world_tree_view.gd
scripts/ui/interaction_ui_ctrl.gd
scenes/app/main.tscn
scenes/ui/facility/facility_panel.tscn
tests/integration/facility_panel_ctrl_test.gd
tests/integration/item_container_view_test.gd
tests/integration/open_interaction_test.gd
tests/integration/world_tree_view_test.gd
```

具体测试文件只在现有行为契约受影响时修改，不顺手重构无关测试。

### 23.4 不修改

```text
config/luban/__beans__.xlsx
config/luban/__enums__.xlsx
config/luban/__tables__.xlsx
config/tables/facility.xlsx
config/tables/item.xlsx
config/tables/recipe.xlsx
```

本需求不需要任何配置表变化。

以下当前未跟踪场景也不属于本需求，严禁删除、覆盖、暂存或提交：

```text
scenes/interactables/interaction_area.tscn
scenes/interactables/purification_basin_ruin.tscn
scenes/interactables/world_tree_feed_point.tscn
scenes/ui/processing_panel.tscn
```

## 24. 实现顺序

### 提交 1：抽取公共物品会话

- 重命名 `ItemContainerBinding` 和 `quick_transfer_target`。
- 新增 `ItemUiSessionCtrl`。
- 把鼠标持物、转移、关闭归还和玩家冻结从 `FacilityPanelCtrl` 移入。
- FacilityPanel 外观与行为保持不变。
- 更新设施面板和世界树视图测试。

验收：现有设施面板全部物品操作回归通过，鼠标物品只有一份真相。

### 提交 2：扩展模态 UI 状态

- 扩展 `UiStateService.ModalUi`。
- 增加 PlayerPanel 打开和关闭状态。
- 增加设施失效恢复转换。
- 完成状态服务专项测试。

验收：非法双开被拒绝，关闭失败不会提前清空状态。

### 提交 3：实现 PlayerPanel

- 创建 PlayerPanel 场景与 `PlayerPanelCtrl`。
- 当前只显示玩家背包。
- 接入 `ItemUiSessionCtrl`。
- 实现安全关闭和恢复模式。

验收：B 请求可以显示 12 格真实玩家背包，物品操作与设施面板一致。

### 提交 4：统一全局输入

- 添加 InputMap action。
- 新增 `GameInputCtrl`。
- 删除 `PlayerInteractor` 键盘轮询。
- 删除 FacilityPanel 的按键 `_input` 分支。
- 实现输入消费、单事件单分支和 interact 屏蔽到松开。

验收：操作矩阵全部通过，打开和关闭事件均不穿透。

### 提交 5：提示路由、恢复链与全量回归

- `InteractionUiCtrl` 接入模态状态。
- 完成设施目标退出恢复到 PlayerPanel。
- 完成 held-interact 兼容测试。
- 跑全部现有交互、设施、库存、世界树和夜晚测试。

验收：当前正式主场景无输入穿透、无物品丢失、无玩家冻结泄漏。

## 25. 测试与验收矩阵

### 25.1 UiStateService

- NONE 可以打开 PlayerPanel。
- NONE 可以打开 FacilityPanel。
- PlayerPanel 打开时拒绝 FacilityPanel。
- FacilityPanel 打开时普通 PlayerPanel 请求被拒绝。
- `commit_close()` 的 expected 类型不匹配时拒绝修改状态。
- 关闭失败前状态不变。
- 恢复转换只允许 FACILITY -> PLAYER_PANEL。
- 状态引用符合每种枚举不变量。

### 25.2 ItemUiSessionCtrl

- PlayerPanel 和 FacilityPanel 使用同一个 CursorContainer。
- 开始会话时准确保存并禁用玩家 process mode。
- 结束时恢复原 process mode。
- 普通拿取、放置、合并和交换保持现有行为。
- Ctrl 单堆转移保持现有行为。
- Shift+Ctrl 全部同类转移保持现有行为。
- PlayerPanel 没有快捷目标时 Ctrl 不移动物品。
- 右键优先归还原槽。
- 原槽不可用时归还原容器。
- 来源失效时归还玩家背包。
- 全部无法接收时鼠标物品保持不变或只减少已安全归还部分。
- 关闭失败不结束会话。
- `replace_bindings()` 保留鼠标物品和玩家冻结。

### 25.3 PlayerPanel

- 世界状态按 B 打开。
- 打开后显示真实 12 格玩家背包。
- PlayerTabs、DetailHost 和 Separator 第一版隐藏。
- E 被消费但面板保持打开。
- B 安全关闭。
- Esc 安全关闭。
- CloseButton 使用相同安全关闭流程。
- 鼠标物品无法归还时拒绝关闭并显示反馈。

### 25.4 FacilityPanel

- E 安全关闭。
- Esc 安全关闭。
- B 被消费但面板保持打开。
- 设施详情、玩家背包和快捷转移行为不回退。
- 设施目标退出且归还成功时正常关闭。
- 设施目标退出且归还失败时进入 PlayerPanel 恢复模式。

### 25.5 输入传播

- 世界状态 E 只调用一次 `try_interact()`。
- 世界状态 B 只打开一次 PlayerPanel。
- 按键 echo 不重复操作。
- E 打开 FacilityPanel 后不会在同一事件中关闭。
- E 关闭 FacilityPanel 后不会触发世界交互。
- B 关闭 PlayerPanel 后不会立即重新打开。
- GUI 已消费的事件不进入 `GameInputCtrl`。
- PlayerInteractor 不再包含 `KEY_E`、`KEY_SPACE` 或输入轮询。
- FacilityPanelCtrl 和 PlayerPanelCtrl 不直接判断 `KEY_ESCAPE`、`KEY_E` 或 `KEY_B`。

### 25.6 held-interact 兼容

- 世界状态按住 E 时 `is_world_interact_held()` 返回 true。
- 模态面板打开时返回 false。
- E 关闭面板后即使物理键仍按住也返回 false。
- 松开 E 后清除 suppress 状态。
- 再次按下 E 后恢复 true。
- RepairOverlay 显示但无模态面板时不阻断 held 状态。
- 调用 `suppress_interact_until_release()` 后不会提前恢复。
- 当前测试不实现采集计时或重复产出。

### 25.7 正式回归

- 污水池采集链通过。
- 净水器打开和加工链通过。
- 世界树面板、中央水槽和升级链通过。
- 树屋睡眠和 NightService 通过。
- 通用设施面板测试通过。
- ItemContainer、ItemSlot 和容器视图测试通过。
- `tools/debug/run_headless_smoke_check.ps1` 通过。
- Godot 4.7 headless editor 扫描无脚本解析错误。

## 26. 扩展性压力测试

| 类型 | 实例 | 设计结果 |
|---|---|---|
| 当前第一消费者 | FacilityPanel | 迁移后继续使用 ItemUiSessionCtrl |
| 当前第二消费者 | PlayerPanel | 不复制物品事务，直接复用会话 |
| 相似消费者 | 世界树、熔炉、装配台 | 都是 FacilityPanel 的 DetailView，不增加鼠标状态 |
| 未来第二类玩家内容 | 装备槽 | 可以提供 ItemContainerBinding，不复制绑定类 |
| 无物品详情 | 技能、任务 | 使用 DetailHost，不强制参与物品会话扩展 |
| 边界异类 | 设置页面 | 是否属于 PlayerPanel 以后单独确认，不在当前写死 |
| 生命周期异常 | 设施节点退出 | 转入 PlayerPanel 恢复模式，不丢鼠标物品 |
| 关闭失败 | 所有容器已满 | 保持面板、玩家冻结和鼠标物品 |
| 高优先级输入 | 未来调试控制台 | 在 `_input()` 消费并屏蔽 held-interact |
| 非模态 UI | RepairOverlay | 不占模态状态，不误阻断 held-interact |
| 后续交互 | 计时连续采集 | 使用 gated held 状态，不读取原始 Input |

## 27. 与其他冻结设计的关系

### 27.1 通用设施面板

本设计不改变 FacilityDetailView、ProcessingView 和 WorldTreeView 的功能边界，只把公共物品会话从 FacilityPanelCtrl 中抽出。

### 27.2 破损设施修复与 Level 0 激活

`RepairOverlay` 继续是非模态 UI。PlayerPanel 或 FacilityPanel 打开时由 `InteractionUiCtrl` 暂时隐藏；关闭后重新路由当前交互目标。

### 27.3 计时采集与按住 E 连续采集

该需求必须独立设计。本设计只提供：

- `interact` InputMap action。
- just-pressed 世界交互入口。
- `is_world_interact_held()`。
- `suppress_interact_until_release()`。
- 模态 UI 与未来控制台的输入屏蔽边界。

不得在实现本设计时顺手加入采集计时器、进度条或重复采集循环。
