# WT-087 任务布告栏与 WorkRequest 发布入口设计

## 1. 文档状态

| 字段 | 内容 |
|---|---|
| 事项编号 | WT-087 |
| 设计状态 | 已冻结 |
| 文档版本 | 1.1 |
| 更新日期 | 2026-07-22 |
| 冻结日期 | 2026-07-21 |
| 待确认问题 | 0 |
| 实现状态 | 已完成 |
| 前置事项 | WT-004、WT-083 |
| Godot 版本 | 4.7 stable |

本文是 WT-087“任务布告栏与 WorkRequest 发布入口”的唯一权威实现依据。它冻结首个正式任务布告栏、通用需求列表、搬运需求编辑器、生命周期命令、模态输入和第二消费者边界。WT-085 后续增加制作编辑器和小人详情 OPEN 目标，但不改变本文的任务面板生命周期。

设计任务只维护本文和事项总表。业务代码、场景、配置生成、测试、质量门、暂存、提交与推送由 WorldTree-编程负责。实现涉及新的设施和交互配置时，编程任务必须停下并告诉用户需要表达哪些字段，由用户完成配置；不得代替用户修改 Excel 或生成 JSON。

## 2. 背景

WT-083 已冻结两层任务模型：

```text
WorkRequest：玩家希望长期或一次性完成什么
WorkOrder：系统为某只小人拆出的有限执行订单
```

当前缺少正式玩家入口。如果继续依赖场景预置 `TransferRuleComp`、调试代码或直接改写 `TwiglingTaskCtrl` 字典，会重新产生第二套任务真相，并无法支持玩家发布、暂停、编辑、恢复和删除需求。

任务布告栏是第一位真实 UI 消费者。已知的后续消费者包括：

- WT-082 小人管理页中的任务管理内容。
- WT-084 采集需求编辑器。
- WT-085 制作需求编辑器。
- 未来调试控制台和枝管家 NPC 对同一任务 API 的调用。

因此本设计既不能把全部逻辑写进一个布告栏面板，也不能提前建立覆盖所有未来 UI 和任务类型的重量级框架。

## 3. 冻结结论

1. 玩家在世界中靠近任务布告栏并按 E，通过现有 `InteractAct.OPEN` 打开独立 `TaskBoardPanel`。
2. 布告栏使用设施身份和 `main + PRIMARY + OPEN` 交互语义，但不使用 `FacilityPanel`、玩家背包或 `ItemUiSessionCtrl`。
3. `OPEN` 的第二个真实目标触发最小 `OpenTargetComp` 抽取；不新增动作枚举或第二个 OpenHandler。
4. `FacilityUiComp` 和 `TaskBoardComp` 都继承 `OpenTargetComp`，分别请求 FacilityPanel 和 TaskBoardPanel。
5. TaskBoardPanel 使用独立 `TASK_BOARD` 模态状态；E/Esc 关闭，B 消费但无动作。
6. `TaskBoardPanelCtrl` 只持有模态外壳、世界目标生命周期和玩家冻结。
7. `TaskBoardView` 持有需求列表、筛选、详情、命令和编辑器 Host，可被未来 WT-082 管理页复用。
8. `WorkRequestEditorView` 定义最小编辑器合同，首版只有 `TransferRequestEditorView`。
9. 首版支持查看全部需求，并按“全部 / 一次性 / 长期”筛选；调度仍固定 `ONE_SHOT > STANDING`，不恢复数字优先级。
10. UI 只通过 `TwiglingTaskCtrl` 的公开查询和命令 API 工作，不扫描区域场景树，不持有可改写的领域对象。
11. 精确端点失效后已有需求保持阻塞，不删除、不自动换成另一台设施。
12. 当前来源库存不足或目标容量已满不阻止发布，只影响后续执行状态。
13. 编辑只允许 PAUSED 需求；保存失败时旧需求完全不变。
14. 未保存草稿只存在于当前 UI 会话，不进入存档。
15. 首个布告栏实例直接进入正式地表，建议放在嫩枝巢庭入口附近；具体坐标属于可调整的地图内容。

## 4. 目标与非目标

### 4.1 目标

- 给玩家提供正式的 WorkRequest 发布和管理入口。
- 让一次性与长期需求的差异在 UI 中清晰可见。
- 让需求生命周期命令严格复用 WT-083 的原子 API。
- 让搬运来源、目标、物品、数量、小人上限和分配方式可编辑。
- 保证任务执行过程中打开布告栏仍能看到实时状态变化。
- 保证未来管理页和新 Request 类型可以复用内容，不复制领域命令。
- 保持现有 OPEN、模态 UI、任务存档和玩家输入合同一致。

### 4.2 非目标

- 不实现 WT-041 的 WorkPoint、正式搬水内容或跨区域搬运验收。
- 不实现 WT-084 采集、WT-085 制作、种植、畜牧或战斗编辑器。
- 不实现数字任务优先级、拖拽排序、紧急等级或玩家自定义优先级。
- 不实现任务完成历史、统计报表、任务模板、收藏、复制或批量命令。
- 不实现命名物流组的成员维护 UI。
- 不把 PlayerPanel 的技能、人物属性或快捷菜单纳入 `InteractAct.OPEN`。
- 不新增通用窗口管理器、编辑器注册 Service、任务板 Service 或配置驱动 UI 框架。
- 不修改任务执行算法、导航、容器事务、ProcessingComp 或掉落规则。
- 不规定 Luban 工作簿、sheet、单元格、生成类名或具体配置数值。

## 5. 玩家流程

### 5.1 打开

```text
玩家进入布告栏交互范围
-> InteractionPrompt 显示配置中的 OPEN 提示
-> 玩家按 E
-> PlayerInteractor / InteractionService
-> OpenHandler
-> TaskBoardComp.request_open(ctx)
-> UiStateService.open_task_board(ctx)
-> TaskBoardPanelCtrl 冻结玩家移动并显示面板
-> TaskBoardView 查询需求快照
```

### 5.2 发布一次性搬运需求

```text
点击“新建”
-> 选择“搬运”与“一次性”
-> 选择来源、目标和物品
-> 填写总搬运量、单次上限、最多小人数和分配方式
-> 点击“发布”
-> TransferRequestEditorView 构建候选 Request
-> TwiglingTaskCtrl.try_post_request(candidate)
-> 成功后分配 request_id 并刷新列表
```

### 5.3 发布长期搬运需求

长期模式把数量字段解释为“目标保持量”：

```text
目标当前数量 + 已承诺交付量 < 目标保持量
-> TaskCtrl 可以继续生成有限搬运订单
```

长期需求不会自然完成，只会被玩家暂停或删除。

### 5.4 编辑

```text
选择 ACTIVE 需求
-> 点击暂停
-> PAUSING 安全结束已有订单
-> 进入 PAUSED
-> 点击编辑
-> 修改允许变化的字段
-> 点击保存
-> TwiglingTaskCtrl.try_update_request()
-> 成功后仍保持 PAUSED
-> 玩家明确点击恢复后才重新调度
```

## 6. OPEN 第二消费者

### 6.1 为什么布告栏不是 FacilityDetailView

箱子、净水器、世界树虽然详情不同，但都共享：

- `FacilityPanel` 外壳。
- 设施详情生命周期。
- 玩家背包和物品 UI 会话。
- 公共容器转移与关闭归还。

布告栏显示的是全局 WorkRequest，不需要玩家背包、鼠标持物或设施容器绑定。若把它塞入 FacilityPanel，就必须给公共设施外壳增加隐藏背包、改变尺寸和特殊关闭等分支，并把未来管理页绑到设施详情基类。

因此布告栏使用独立面板，但继续复用玩家动作 `OPEN`。

### 6.2 OpenTargetComp

新增最小公共目标合同：

```gdscript
class_name OpenTargetComp
extends Node

func can_open(ctx: InteractionCtx) -> SystemResult
func request_open(ctx: InteractionCtx) -> SystemResult
```

职责：

- `OpenHandler` 只接受 `OpenTargetComp`。
- `OpenHandler.can_execute()` 调用目标的无副作用预检。
- `OpenHandler.execute()` 调用目标的正式打开请求。
- `FacilityUiComp` 继承该基类并委托 `UiStateService.open_facility_panel()`。
- `TaskBoardComp` 继承该基类并委托 `UiStateService.open_task_board()`。

`OpenTargetComp` 不持有模态状态、不创建面板、不保存数据，也不成为通用 UI Service。出现第三种世界交互 OPEN 目标时可以继承该合同，不修改 OpenHandler。

### 6.3 不属于 OPEN 的界面

- B 打开的 PlayerPanel 继续由 `GameInputCtrl -> UiStateService.open_player_panel()` 直接路由。
- PlayerPanel 内的人物、技能或任务页签不经过 InteractionService。
- 快捷键直接打开的未来菜单也不因为函数名含有 open 就成为 `InteractAct.OPEN`。
- 只有依附世界对象、通过 E 交互打开的独立功能才进入本合同。

## 7. 世界对象与配置语义

### 7.1 TaskBoard 场景

```text
TaskBoard                         Node2D
├── Visual                        Sprite2D
├── FacilityComp                  FacilityComp
├── TaskBoardComp                 TaskBoardComp
└── MainInteractable              InteractableComp
    └── CollisionShape2D
```

冻结规则：

- `FacilityComp` 提供设施类型身份和稳定 instance_id。
- `MainInteractable.slot = main`，`action_target = TaskBoardComp`。
- 初始为可使用的 Level 1 静态设施。
- 首版没有 Storage、Processing、FacilityUiComp、FacilitySaveComp、RepairComp 或升级逻辑。
- TaskBoardComp 不保存任何 WorkRequest；所有任务状态只在 TwiglingTaskCtrl。
- 多个布告栏实例显示同一份全局需求，不各自拥有任务副本。
- 临时占位图可以替换，交互和任务逻辑不得依赖贴图尺寸或资源路径。

### 7.2 用户配置需要表达的内容

用户配置只需要能够表达：

- 一种任务布告栏设施身份和显示名称。
- 初始可用等级。
- `main + PRIMARY` 解析为 `OPEN`。
- 玩家可见交互提示。

本文不规定 facility_id、表名、行号、字段排列或生成文件。代码不得依赖 `SPECIAL` 等仅用于内容分类的值判断布告栏能力；运行时能力由 TaskBoardComp 明确表达。

## 8. 模态状态与输入

`UiStateService.ModalUi` 增加：

```text
TASK_BOARD
```

新增语义：

```gdscript
signal task_board_open_requested(ctx: InteractionCtx)
func open_task_board(ctx: InteractionCtx) -> SystemResult
```

状态不变量：

- 只有 `NONE` 可以打开 TaskBoardPanel。
- `TASK_BOARD` 时必须存在有效 Player 和 TaskBoardComp 上下文。
- 关闭前 PanelCtrl 必须完成自身清理，再调用 `commit_close(TASK_BOARD)`。
- FacilityPanel、PlayerPanel、TalkPanel 和 TaskBoardPanel 同时最多一个。

### 8.1 输入矩阵

| 当前状态 | E / interact | B / player_panel_toggle | Esc / ui_cancel |
|---|---|---|---|
| 世界状态且选中布告栏 | 执行 OPEN | 打开 PlayerPanel | 保持现状 |
| TaskBoardPanel，无脏草稿 | 关闭 | 消费，无动作 | 关闭 |
| TaskBoardPanel，有脏草稿 | 打开放弃确认 | 消费，无动作 | 打开放弃确认 |
| 放弃确认显示中 | GUI 按钮处理 | 消费，无动作 | 取消确认并留在面板 |

GUI 控件先消费输入，`GameInputCtrl._unhandled_input()` 只处理未被控件接收的事件。关闭后继续沿用现有 interact suppress-until-release，不能顺手再次触发世界交互。

### 8.2 玩家冻结

TaskBoardPanelCtrl 保存玩家原 `movement_enabled`，打开时设为 false，关闭时精确恢复。它不禁用整个玩家节点，也不暂停世界：

- 小人任务继续推进。
- ProcessingComp 继续运行。
- TaskBoardView 可以收到需求状态刷新。

关闭被脏草稿确认阻止时不能提前恢复移动。玩家或布告栏节点意外退出时执行强制清理；草稿被丢弃，已经提交的领域需求不受影响。

## 9. UI 结构

### 9.1 职责拆分

| 对象 | 负责 | 不负责 |
|---|---|---|
| TaskBoardPanelCtrl | 模态打开/关闭、玩家冻结、世界目标生命周期、放弃确认 | 创建或修改 WorkRequest、扫描端点 |
| TaskBoardView | 筛选、列表、详情、按钮状态、编辑器 Host、本地反馈 | 玩家冻结、InteractionCtx、任务执行 |
| WorkRequestEditorView | 编辑器 setup/teardown、脏状态、候选构建合同 | 分配 ID、提交 TaskCtrl 字典 |
| TransferRequestEditorView | 搬运字段控件、字段级验证、构建 TransferRequest 候选 | 调度、预留、导航和物品提交 |
| TwiglingTaskCtrl | 查询快照、端点候选、发布/更新/生命周期命令、信号 | UI 布局和控件状态 |

### 9.2 场景树

```text
TaskBoardPanel                    Control
├── DimBackground                ColorRect
├── Window                       PanelContainer
│   └── RootVBox                 VBoxContainer
│       ├── Header               HBoxContainer
│       │   ├── TitleLabel       Label
│       │   └── CloseButton      Button
│       └── TaskBoardView        TaskBoardView
└── DiscardDialog                ConfirmationDialog

TaskBoardView                     Control
└── RootVBox                     VBoxContainer
    ├── Toolbar                  HBoxContainer
    │   ├── FilterControl        分段筛选
    │   └── NewButton            Button
    ├── Body                     HSplitContainer
    │   ├── RequestTree          Tree
    │   └── RightHost            MarginContainer
    │       ├── DetailView       Control
    │       └── RequestEditorHost MarginContainer
    └── FeedbackLabel            Label
```

界面按项目 1280x720 基准视口设置稳定最大尺寸和外边距；右侧编辑内容使用 ScrollContainer 保证字段不会溢出。列表使用一个 Tree，不为每行创建独立场景。长名称截断时提供 tooltip，不允许覆盖按钮或相邻列。

### 9.3 TaskBoardView 复用

TaskBoardView 的 setup 只接收 TwiglingTaskCtrl，不接收 Player、InteractableComp 或 TaskBoardComp。未来 WT-082 可以把同一 View 放入管理页，由管理页自己的外壳负责打开和关闭。

同一时刻仍只有当前模态中的 View 活动。setup 时连接领域信号，teardown 时断开；关闭的 View 不继续接收刷新。

## 10. 列表与详情

### 10.1 筛选和顺序

筛选固定为：

```text
全部
一次性
长期
```

“全部”视图先显示 ONE_SHOT，再显示 STANDING；同一模式内按 `created_index` 升序。该显示顺序与调度语义一致，但不能被玩家拖拽或解释成数字优先级。

### 10.2 行信息

每行至少显示：

- 类型：首版为搬运。
- 模式：一次性或长期。
- 简短摘要：物品、来源和目标。
- 进度：一次性为已交付/总量，长期为目标保持量和当前显示状态。
- 状态：运行中、阻塞、暂停中、已暂停或删除中。

`BLOCKED` 仍是派生显示状态，不写入 lifecycle。详情可以显示当前阻塞原因，例如来源暂空、目标暂满、端点失效、没有合适小人或等待安全边界；不把每张底层 Order 全部暴露给首版面板。

ONE_SHOT 完成和 CANCELLING 完成后从活动列表移除。首版不保留历史页。

### 10.3 按钮状态

| 生命周期 | 可用命令 |
|---|---|
| ACTIVE | 暂停、删除 |
| PAUSING | 删除；该命令把停止过程提升为 CANCELLING |
| PAUSED | 编辑、恢复、删除 |
| CANCELLING | 无 |

重复命令继续遵守 WT-083 幂等合同。按钮状态只是 UI 预防误操作，TaskCtrl 仍必须在命令边界重新验证。

## 11. TransferRequestEditorView

### 11.1 控件

首版字段：

| 字段 | 控件 | 语义 |
|---|---|---|
| 需求模式 | 分段选择 | ONE_SHOT / STANDING；编辑时不可改 |
| 来源 | OptionButton | 允许物流取出的精确存储端点 |
| 目标 | OptionButton | 允许物流送入的精确存储端点 |
| 物品 | OptionButton | 完整有效物品目录 |
| 数量 | SpinBox | 一次性为总搬运量；长期为目标保持量 |
| 单次上限 | SpinBox | 每张有限订单最多搬运量 |
| 最多小人数 | SpinBox | Request 的 worker_limit |
| 分配方式 | 分段选择 | 自动安排 / 指定小人 |
| 指定小人 | 多选列表 | 指定模式下允许领取的稳定小人 ID |

所有数量必须为正数。单次上限可以高于当前某只小人的携带能力，运行时仍按实际容量取最小值，以免以后升级背包后必须重建需求。

### 11.2 候选来源

TaskBoardView 和编辑器不得扫描场景树。TwiglingTaskCtrl 提供只读查询语义：

- 当前需求列表和单份需求快照。
- 可作为 pickup 来源的精确端点候选。
- 可作为 delivery 目标的精确端点候选。
- 完整有效物品目录。
- 可用于指定分配的当前小人目录。

存储候选通过 `FacilityStorageBinder` 明确表达：

```text
allow_transfer_pickup
allow_transfer_delivery
```

默认语义：

- 普通箱子 main：两项都允许。
- 加工 input：两项都允许。
- 加工 output：允许 pickup，拒绝 delivery。
- 权限不从 `storage_key` 文本猜测。

候选显示名称可以组合区域名、设施名和实例标识，但候选值必须保存稳定端点身份：

```text
region_id
facility_instance_id
storage_key
```

### 11.3 发布验证

拒绝发布：

- 来源与目标是同一端点。
- 来源不允许 pickup 或目标不允许 delivery。
- 端点身份、物品 ID、数量、worker_limit 或 assignee 组合非法。
- 指定小人模式下没有选择任何有效小人。
- TaskCtrl 正在提交、恢复或通知，返回 BUSY。

不拒绝发布：

- 来源当前没有该物品。
- 目标当前没有空间。
- 当前没有空闲或合适的小人。
- 物品当前没有出现在任何来源库存中。

这些条件只让需求暂时阻塞。物品下拉选项来自完整有效目录，不能按当前来源库存裁剪。

### 11.4 编辑约束

- 只有 PAUSED 且没有活动 Order/handoff 的需求可以编辑。
- request_id、created_index、mode、order_kind 和 lifecycle 不可改。
- 一次性累计交付量保留；新总量不能低于已交付量。
- 已有交付进度后不能改变 item_id。
- 来源、目标、数量、单次上限、worker_limit 和 assignee 可以按 WT-083 合同修改。
- 保存成功后仍保持 PAUSED，不自动恢复。

已有需求的精确端点失效时，编辑器保留一个标记为“失效”的当前选项，允许玩家看见并改选。新需求不能从候选目录选择失效端点。若玩家保留原端点，需求可以继续存在并在恢复后显示为阻塞。

## 12. 草稿、过期与切换

### 12.1 脏草稿

以下操作遇到未保存变化时显示放弃确认：

- 关闭 TaskBoardPanel。
- 选择另一份需求。
- 点击新建另一份需求。
- 从当前编辑返回详情。

切换筛选只改变左侧列表，不自动丢弃右侧草稿。确认放弃后才执行原操作；取消确认则保持原编辑状态。

### 12.2 提交失败

- 发布失败：保留新建草稿，不分配 request_id，不改变列表。
- 更新失败：保留编辑值，旧需求完整不变。
- BUSY：显示本地反馈，允许玩家稍后重试，不偷偷排队。
- 完全相同的更新：按 WT-083 返回成功，不重复发信号。

### 12.3 外部修改

调试控制台、未来 NPC 或另一 View 可能在编辑期间修改同一需求。TaskBoardView 收到刷新后：

- 不覆盖当前脏控件。
- 把编辑器标记为过期。
- 禁用保存并提示重新打开编辑。
- 取消编辑后重新查询最新快照。

如果目标需求已经删除，详情回到空状态；草稿不能重新创建一个沿用旧 request_id 的需求。

## 13. 刷新与信号

TwiglingTaskCtrl 增加一个面向查询消费者的高层刷新信号：

```gdscript
signal requests_changed()
```

规则：

- 只在完整领域提交后发出。
- 发布、更新、生命周期变化、完成删除以及会改变列表显示的 Order 结果可以触发。
- 同一事务内多次底层变化合并为一次刷新。
- 幂等无变化命令不重复发送。
- 底层容器、Facility、导航和 WorkPoint 信号不能直接连接 TaskBoardView。
- View 收到后重新查询脱离内部可变索引的只读快照。
- View 的信号回调只查询和刷新，不在回调中自动提交新命令。

首版请求数量有限，整表重新查询比维护第二份 UI 增量索引更可靠。若未来真实规模证明存在性能问题，再基于测量引入按 ID 增量刷新。

编辑器的端点和小人候选在打开编辑时重新查询。提交边界由 TaskCtrl 再次验证；候选在编辑期间失效时，提交失败并保留草稿，不需要为每种世界变化建立 UI 监听网络。

## 14. 状态所有权与存档

| 状态 | 唯一所有者 | 是否保存 |
|---|---|---:|
| WorkRequest / WorkOrder / handoff / allocator | TwiglingTaskCtrl | 是，进入 twigling_tasks |
| 设施存储端点身份和物品 | FacilityStorageBinder / ItemContainerComp | 按现有设施存档 |
| 当前筛选 | TaskBoardView | 否 |
| 当前选中 request_id | TaskBoardView | 否 |
| 新建或编辑草稿 | 具体 EditorView | 否 |
| 放弃确认状态 | TaskBoardPanelCtrl | 否 |
| 布告栏世界实例 | 正式区域场景 | 首版无可变状态，不单独保存 |

关闭面板、切换区域或退出游戏不会保存未发布草稿。睡眠存档仍只保存已经由 TaskCtrl 成功提交的领域状态。

配置数值和非新增结构变化继续采用当前删档开发政策；本事项不新增旧存档迁移。

## 15. 失败路径与反馈

| 情况 | 结果 |
|---|---|
| 已有其他模态 UI | OPEN 预检失败，由现有交互反馈显示 |
| action_target 不是 OpenTargetComp | OpenHandler 返回可处理失败并记录装配错误 |
| TaskBoardComp 或 Player 无效 | 不打开面板 |
| TaskCtrl 未装配或意外退出 | 启动/运行时暴露开发错误；已打开面板强制关闭 |
| 布告栏离开场景树 | 强制关闭、丢弃草稿、恢复玩家，不删除领域需求 |
| 玩家离开场景树 | 清理面板和 UiState，不再尝试恢复无效玩家 |
| 发布/保存字段非法 | 保留草稿，FeedbackLabel 显示一次失败 |
| TaskCtrl BUSY | 保留草稿，稍后可重试 |
| 精确端点失效 | 已有需求显示阻塞，不自动换设施 |
| 来源空或目标满 | 允许需求存在，显示阻塞，不刷重复 HUD |
| PAUSING 中点击删除 | 提升为 CANCELLING，沿用同一安全释放过程 |
| CANCELLING 重复删除 | 幂等成功，不重复处理 |

面板内命令结果只写 `FeedbackLabel`，不同时调用公共 FeedbackService，避免同一失败在面板和 HUD 重复出现。打开交互失败仍沿用 InteractionService 的现有玩家反馈。

## 16. 第二消费者与扩展压力测试

### 16.1 OPEN 目标

| 消费者 | 结果 |
|---|---|
| FacilityUiComp | 继续打开 FacilityPanel |
| TaskBoardComp | 打开 TaskBoardPanel |
| TwiglingDetailComp（WT-085） | 打开 TwiglingDetailPanel，不使用 FacilityPanel 或 ItemUiSession |
| 未来世界研究台 | 若复用设施外壳则仍是 FacilityUiComp；只有独立外壳才新增 OpenTargetComp 子类 |
| PlayerPanel 技能页 | 不走 OPEN，不继承 OpenTargetComp |

### 16.2 TaskBoardView

| 消费者 | 结果 |
|---|---|
| 当前 TaskBoardPanel | 通过 setup/teardown 使用 |
| WT-082 管理页 | 可直接承载同一 View，不复制列表和命令 |
| 第二块实体布告栏 | 打开同一全局 TaskCtrl 数据，不复制 View 业务 |
| 调试控制台 / NPC | 不实例化 View，直接调用 TaskCtrl API |

### 16.3 EditorView

| 实例 | 结果 |
|---|---|
| TransferRequestEditorView | 首版正式实现 |
| HarvestRequestEditorView | WT-084 继承公共编辑器合同，拥有资源区/资源类型字段 |
| CraftRequestEditorView | WT-085 继承公共编辑器合同，拥有目标物品、配方、原料、设施和仓库字段 |
| Combat 编辑器 | 真实需求出现前不创建空文件 |

### 16.4 边界异类

- 命名物流组需要成员维护，不能把组编辑硬塞进 TransferRequestEditorView；首个真实消费者出现时单独设计。
- 任务历史是已完成记录，不属于活动 WorkRequest 列表；当前不保存无限历史。
- 多人设施占用属于 WorkPoint/具体 WorkCtrl，不由 worker_limit 控件保证。
- 科技树和技能系统有自己的领域数据，不能因为都使用面板就复用 WorkRequestEditorView。

### 16.5 删除测试

- 删除 OpenTargetComp 后，OpenHandler 必须重新出现具体目标分支，通用 OPEN 目标测试失败。
- 删除 TaskBoardView 分层后，WT-082 复用宿主测试失败并需要复制列表逻辑。
- 删除 WorkRequestEditorView 合同后，第二种 Request 编辑器宿主测试失败。
- 绕过 TaskCtrl 直接修改 Request 时，领域 API 独占测试失败。
- 恢复数字 priority 或场景预置 TransferRuleComp 时，旧引用删除测试失败。

## 17. 文件边界

### 17.1 新增

```text
scripts/components/open_target_comp.gd
scripts/components/task_board_comp.gd
scripts/ui/task_board/task_board_panel_ctrl.gd
scripts/ui/task_board/task_board_view.gd
scripts/ui/task_board/work_request_editor_view.gd
scripts/ui/task_board/transfer_request_editor_view.gd

scenes/interactables/task_board.tscn
scenes/ui/task_board/task_board_panel.tscn
scenes/ui/task_board/task_board_view.tscn
scenes/ui/task_board/transfer_request_editor_view.tscn

tests/integration/task_board_flow_test.gd
tests/integration/task_board_flow_test.tscn
```

对应 `.uid` 由 Godot 正常生成。首版使用一个综合 UI 流程测试，不为每个 View 强制创建独立测试场景；领域 API 继续扩展现有 TwiglingTaskCtrl 测试。

若没有可复用的合适占位资源，允许增加一个任务布告栏临时位图；正式美术替换不得改变节点和交互合同。

### 17.2 修改

```text
scripts/components/facility_ui_comp.gd
scripts/components/facility_storage_binder.gd
scripts/systems/interactions/handlers/open_handler.gd
scripts/systems/twiglings/twigling_task_ctrl.gd
autoload/ui_state_service.gd
scripts/input/game_input_ctrl.gd

scenes/app/main.tscn
scenes/world/root_surface/root_surface_formal.tscn

tests/integration/open_interaction_test.gd
tests/integration/ui_state_service_test.gd
tests/integration/game_input_ctrl_test.gd
tests/integration/twigling_task_ctrl_test.gd
```

`FacilityStorageBinder` 的 transfer 权限若已经由 WT-083 实现，WT-087 只消费和回归，不重复新增第二组字段。

### 17.3 删除

无。

旧 `TransferRuleComp`、数字 priority 和旧规则扫描由 WT-083 删除；WT-087 不恢复兼容链路。

### 17.4 配置保护

设计任务不修改：

```text
config/luban/*.xlsx
config/tables/*.xlsx
data/json/*.json
scripts/config/config.gd
```

实现任务在需要建立布告栏设施和 interaction 数据时先交给用户配置，再基于最终生成合同继续。

## 18. 实现顺序

1. 完成 WT-083 Request/Order、生命周期、查询和存档实现，删除旧 TransferRuleComp 链路。
2. 新增 OpenTargetComp，让 FacilityUiComp 迁移后完成原有净水器、箱子和世界树 OPEN 回归。
3. 新增 TaskBoardComp，并扩展 UiStateService 的 TASK_BOARD 模态与 GameInputCtrl 输入路由。
4. 为 TwiglingTaskCtrl 增加只读显示查询、端点/物品/小人候选查询和 `requests_changed`。
5. 实现 WorkRequestEditorView 与 TransferRequestEditorView。
6. 实现可复用 TaskBoardView 的列表、详情、命令、草稿和过期规则。
7. 实现 TaskBoardPanelCtrl、放弃确认、目标退出和玩家冻结恢复。
8. 到达配置门禁后让用户建立布告栏设施与 OPEN 语义；编程任务只读核对生成结果。
9. 建立 TaskBoard 世界场景，在正式地表巢庭入口附近装配首个实例。
10. 完成专项测试、旧设施 OPEN 回归、模态输入回归和 WorldTree full quality gate。
11. WT-087 完成后进入 WT-041A，同区域搬运能力不得在本事项中提前实现。

## 19. 测试与验收矩阵

### 19.1 OPEN 与世界装配

- 原有 FacilityUiComp 通过 OpenTargetComp 后仍打开 FacilityPanel。
- TaskBoardComp 使用同一 OPEN Handler 打开 TaskBoardPanel。
- 不新增 InteractAct 或第二 OpenHandler。
- 非 OpenTargetComp action_target 被拒绝。
- 首个正式地表布告栏有唯一 instance_id 和可用提示。
- 多个 TaskBoardComp 打开同一全局需求列表。

### 19.2 模态与输入

- NONE 可以打开 TASK_BOARD，其他模态打开时拒绝。
- 打开后玩家不能移动，小人和 ProcessingComp 继续推进。
- E/Esc 关闭，B 消费无动作。
- 关闭后 held E 屏蔽到松开，不再次与布告栏交互。
- 有脏草稿时 E/Esc/关闭按钮进入放弃确认。
- 取消确认保持面板、草稿和玩家冻结。
- 布告栏或玩家退出树时安全清理，不泄漏模态状态。

### 19.3 列表与命令

- 全部/一次性/长期筛选正确。
- 全部列表按 ONE_SHOT、STANDING 和 created_index 稳定排序。
- ACTIVE、PAUSING、PAUSED、CANCELLING 按钮状态正确。
- 阻塞是派生状态，不修改 lifecycle。
- 暂停、恢复、删除和 PAUSING 提升删除走 TaskCtrl API。
- 完成或删除后列表移除，当前选择安全清空。

### 19.4 搬运编辑器

- 来源只列出 pickup 允许端点，目标只列出 delivery 允许端点。
- 加工 output 不会出现在 delivery 候选中。
- 物品候选来自完整有效目录，不受来源当前库存影响。
- 来源空、目标满、没有空闲小人仍可发布并显示阻塞。
- 来源和目标相同、数量非正、权限错误和空指定集合无副作用失败。
- ONE_SHOT 与 STANDING 数量字段生成正确 Request 字段。
- 自动安排和指定小人保存稳定 ID。

### 19.5 编辑原子性

- ACTIVE 不能直接编辑。
- PAUSED 可以编辑，成功后仍 PAUSED。
- 保存保留 request_id、created_index、mode、order_kind 和累计进度。
- 新总量低于已完成量或已完成后改变物品被拒绝。
- 保存失败保留旧 Request 和当前草稿。
- 完全相同更新不重复刷新。
- 同一需求被外部修改后编辑器标记过期，不覆盖新状态。

### 19.6 刷新与复用

- 一次完整领域提交最多触发一次 requests_changed。
- View 收到信号后查询完整快照，不持有 TaskCtrl 内部 Dictionary。
- 底层容器、设施和导航变化不直接调用 View。
- View teardown 后不再刷新。
- TaskBoardView 在非 TaskBoardPanel 测试宿主中仍能查看、发布和执行生命周期命令。
- 第二种测试 Editor 可以遵守 WorkRequestEditorView Host 合同而不修改 PanelCtrl。

### 19.7 存档与回归

- 已发布需求继续通过 WT-083 twigling_tasks 完整往返。
- 筛选、选择、草稿和确认框不进入存档。
- 多个布告栏不产生重复需求或额外存档分区。
- 原有 PlayerPanel、TalkPanel、FacilityPanel 输入全部回归。
- 箱子、净水器、世界树 OPEN 全部回归。
- WT-037、WT-039、WT-040、WT-058、WT-083 专项回归通过。
- 编程任务执行最终 full quality gate；设计任务不运行质量门。

## 20. 与后续事项的关系

```text
WT-083：提供正式 Request/Order API
-> WT-087：提供正式发布和管理入口
-> WT-041A：实现同区域搬运与 WorkPoint
-> WT-042：补齐非当前区域与跨区域推进
-> WT-041B：验收正式地表搬运内容
-> WT-084 / WT-085：增加采集和制作 RequestEditor
-> WT-082：在真实工种稳定后建设完整小人管理页
```

WT-082 可以复用 TaskBoardView，但是否把任务内容放在哪个页签、从何处打开以及是否同时显示小人详情，仍由 WT-082 单独冻结。

## 21. 冻结结论

用户于 2026-07-21 逐轮确认：

- 一次性优先、同类 FIFO 和三种列表筛选。
- UI 通过 TwiglingTaskCtrl 查询，不扫描场景树。
- 精确端点失效后保持阻塞，不自动换设施。
- FacilityStorageBinder 的 pickup/delivery 权限。
- 完整物品目录、暂时空仓/满仓不阻止发布。
- PAUSED 原子编辑和失败时保留旧需求。
- 生命周期按钮、脏草稿、过期编辑和高层刷新信号。
- TaskBoardView 与 WorkRequestEditorView 的第二消费者边界。
- OPEN 第二目标、OpenTargetComp、TASK_BOARD 模态和独立面板。
- 首个实例进入正式地表并按 WT-083 -> WT-087 -> WT-041A 实施。

待确认问题为 0。本文自此以 1.1 作为 WT-087 唯一冻结设计依据。实现不得把布告栏塞进 FacilityPanel、恢复 TransferRuleComp/数字 priority、让 UI 扫描场景树或为每种 Request 复制一套面板生命周期。WT-085 的小人详情和 CraftRequestEditorView 必须复用本文的 OpenTargetComp、TaskBoardView 和 WorkRequestEditorView 合同。
