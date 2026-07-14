# 计时采集与按住 E 连续采集设计

## 1. 文档状态

| 字段 | 内容 |
|---|---|
| 设计状态 | 已冻结 |
| 文档版本 | 1.0 |
| 更新日期 | 2026-07-14 |
| 冻结日期 | 2026-07-14 |
| 待确认问题 | 0 |
| 实现状态 | 未开始 |
| Godot 版本 | 4.7 stable |

本文是“计时采集与按住 E 连续采集”的唯一权威实现依据。

本设计依赖《背包快捷入口与全局 UI 输入规则设计》已经冻结的以下能力：

- InputMap `interact` action。
- 场景级 `GameInputCtrl`。
- `GameInputCtrl.is_world_interact_held()`。
- `GameInputCtrl.suppress_interact_until_release()`。
- 模态 UI 对世界交互输入的消费和屏蔽。

当前工作区尚未出现正式 `GameInputCtrl` 文件，因此编程任务必须先完成该前置设计的对应实现，再开始本需求。不得在缺少输入屏蔽契约时让采集系统直接读取原始 `Input`。

## 2. 设计结论摘要

1. 轻按一次 E 启动一轮采集，松开 E 不取消当前轮。
2. 按住 E 时，一轮成功完成后重新对最初锁定的目标发起完整交互，从而开始下一轮。
3. 当前轮未完成前不重入、不并行，也不累计额外按键次数。
4. 移动输入立即取消当前轮；取消后即使 E 仍按住也不能自动重启，必须松开再按。
5. 当前轮和连续采集链始终锁定最初目标，更近目标出现时不切换。
6. 目标失效、离开范围或被禁用时取消当前轮。
7. 第一版不实现地面掉落物。开始前必须确认全部产物能完整进入背包。
8. 完成时再次执行一次原子背包提交；若采集期间背包变化导致提交失败，则本轮无产出并停止连续采集。
9. `CollectHandler` 只负责把通用交互请求转交给玩家的 `CollectCtrl`。
10. `CollectCtrl` 是玩家节点下的状态控制器，负责计时、锁定目标、取消、提交产物和连续下一轮。
11. `CollectProgressView` 是玩家头顶的世界空间进度条，只显示状态，不执行玩法逻辑。
12. `CollectCtrl` 只使用 `IDLE / COLLECTING` 两种长期状态，完成和取消通过信号表达。
13. 打开玩家面板或其他模态 UI 时取消采集。
14. `interaction_finished` 改名为 `interaction_request_finished`，它只表示一次交互请求已经由 Handler 返回，不表示异步玩法已经完成。
15. 正常连续采集不反复刷新全局 HUD 文本；失败和取消通过现有 `FeedbackService` 显示。
16. 当前只实现玩家采集，不提前设计 NPC 任务、寻路或通用采集组件。
17. `stamina_cost` 第一版必须配置为 `0`，本需求不实现体力系统。
18. 所有配置表仍由用户维护；设计和编程任务不得代为修改或提交 Excel。

## 3. 目标

- 让配置中的 `time_cost` 真正控制单轮采集耗时。
- 支持轻按一次 E 完成一轮采集。
- 支持按住 E 依次执行多轮采集。
- 保证同一玩家同一时间最多只有一轮采集。
- 保证移动、目标失效和模态 UI 能可靠中断采集。
- 保证采集产物原子写入，不发生部分写入或凭空丢失。
- 在玩家头顶显示清晰的采集进度。
- 继续复用现有 InteractionService、Dispatcher、Handler 和 ItemContainerComp。
- 让异步采集完成信号与同步交互请求完成信号语义明确分离。

## 4. 非目标

- 不实现地面掉落物、拾取、部分拾取、地面物品合并或掉落物存档。
- 不实现体力扣除、体力恢复或体力不足中断。
- 不实现 NPC 采集、NPC 工作队列、NPC 寻路或设施工人系统。
- 不实现工具、技能、天赋或天气对采集速度的影响。
- 不实现采集暴击、稀有产物概率或随机掉落表。
- 不实现可保存、可恢复的采集进度；采集是运行时瞬时动作。
- 不实现采集文字、剩余秒数、物品图标或成功飘字。
- 不新增通用 Action 状态机、任务框架或全局事件总线。
- 不把 `GameInputCtrl` 改成 Autoload。
- 不把玩家移动输入整体迁移到新的 InputComp。
- 不兼容或保留立即发放采集产物的旧行为。

## 5. 术语

### 5.1 交互请求完成

`InteractionService` 已经完成配置解析并让对应 Handler 返回结果。

对于采集而言，请求成功只表示“采集已经开始”，不表示“产物已经获得”。

### 5.2 单轮采集

从 `CollectCtrl` 进入 `COLLECTING`，到成功提交产物或被取消为止的一次计时过程。

### 5.3 连续采集链

玩家持续按住 E 时，由多个相互独立、依次执行的单轮采集组成的过程。每一轮都重新经过完整交互解析和容量预检。

### 5.4 锁定目标

启动当前轮时的 `InteractionCtx.target`。当前轮和连续下一轮都不得自动切换到其他更近目标。

### 5.5 原子提交

全部产物一起成功写入背包，或者任何产物都不写入。第一版不允许部分进入背包、剩余部分消失。

## 6. 玩家操作规则

| 当前状态 | 操作 | 结果 |
|---|---|---|
| 空闲 | 轻按 E | 对当前最近目标发起一次交互；若为 COLLECT，则开始一轮采集 |
| 空闲 | 按住 E | 先开始一轮；成功完成后只要 E 仍按住就开始下一轮 |
| 采集中 | 松开 E | 当前轮继续；完成后不开始下一轮 |
| 采集中 | 再次按 E | 输入被消费，但不取消、不重入、不累计次数、不执行其他世界交互 |
| 采集中 | 开始移动 | 当前轮立即取消，玩家正常移动 |
| 采集中 | 按 B | 当前轮取消，然后打开 PlayerPanel |
| 采集中 | 打开其他模态 UI | 当前轮取消 |
| 采集中 | 更近目标出现 | 无影响，继续锁定原目标 |
| 采集中 | 原目标离开范围 | 当前轮取消 |
| 采集中 | 原目标失效或被禁用 | 当前轮取消 |
| 采集中 | 玩家或场景节点退出 | 当前轮取消且不产出 |

补充规则：

- 当前轮未成功结束前，不存在“排队的下一次采集”。
- 任何取消都会调用 `suppress_interact_until_release()`。
- 成功完成不会屏蔽 held-interact；只有成功完成且 E 仍按住时才允许尝试下一轮。
- 下一轮失败后停止连续采集，并屏蔽 E 到松开。

## 7. 职责模型

### 7.1 简化理解

| 对象 | 中文理解 | 职责 |
|---|---|---|
| `CollectHandler` | 接线员 | 把通用 COLLECT 请求转交给玩家采集控制器 |
| `CollectCtrl` | 执行者 | 保存状态并真正完成计时采集 |
| `CollectProgressView` | 显示器 | 显示玩家头顶进度 |

### 7.2 CollectHandler

`CollectHandler` 继续继承 `InteractionHandler`，由 `InteractionService` 注册为 `InteractAct.COLLECT` 的处理器。

它负责：

- 从 `ctx.actor` 取得 `PlayerCtrl`。
- 确认玩家存在正式 `CollectCtrl` 和 `ItemContainerComp`。
- 从 `ConfigDb.facility` 读取当前设施等级的 collection 配置。
- 把无副作用预检交给 `CollectCtrl.can_start()`。
- 把正式启动交给 `CollectCtrl.try_start()`。

它不负责：

- 保存计时状态。
- 每帧更新。
- 直接读取 E、B 或 WASD。
- 直接发放物品。
- 显示进度条。
- 处理下一轮连续采集。

### 7.3 CollectCtrl

`CollectCtrl` 是 `Player` 下的普通 `Node`。

它负责：

- 保存 `IDLE / COLLECTING` 状态。
- 保存当前轮上下文、锁定目标、产物快照、总时长和已用时间。
- 开始前检查玩家状态、目标状态和背包容量。
- 在物理帧中推进计时。
- 响应移动、模态 UI、目标失效和节点退出。
- 完成时原子提交全部产物。
- 成功后根据经过 UI 屏蔽的 held-interact 状态决定是否重新请求同一目标。
- 发出采集开始、进度、完成和取消信号。
- 把失败和取消原因交给 `FeedbackService`。

它不负责：

- 解析设施 interaction action。
- 选择最近交互目标。
- 直接读取原始 `Input`。
- 绘制进度条。
- 修改 Luban 配置。
- 处理 NPC 工作逻辑。

### 7.4 CollectProgressView

`CollectProgressView` 是玩家头顶的 `ProgressBar` 场景实例。

它负责：

- 监听 `CollectCtrl` 信号。
- 开始时显示并把进度归零。
- 计时时更新填充值。
- 完成或取消时隐藏。

它不负责：

- 判断能否采集。
- 判断背包容量。
- 取消或开始采集。
- 发放产物。
- 输出全局反馈文本。

### 7.5 PlayerCtrl

`PlayerCtrl` 继续负责玩家移动和玩家级能力引用。

本需求增加：

- `movement_started` 信号。
- 当前是否存在移动输入的状态查询。
- `collect_ctrl` 场景引用。
- `GameInputCtrl` 的一次性绑定入口。
- 向玩家动作控制器提供经过 UI 屏蔽的 held-interact 查询和 suppression 命令。
- 判断当前是否允许发起新的世界交互。

`PlayerCtrl` 不负责采集计时和产物提交。

### 7.6 PlayerInteractor

`PlayerInteractor` 继续负责维护交互范围和当前最近目标。

本需求增加：

- 查询一个指定目标是否仍在范围内且仍可交互。
- 在玩家已有采集动作时拒绝新的世界交互。

指定目标查询不得要求该目标仍然是最近目标。

### 7.7 GameInputCtrl

`GameInputCtrl` 仍是 `Main` 下的场景级 Node，不改成 Autoload。

本需求只扩展装配关系：

```text
GameInputCtrl._ready()
-> player.bind_input_ctrl(self)
```

`CollectCtrl` 不直接持有 `GameInputCtrl`，而是通过 `PlayerCtrl` 使用：

```gdscript
player.is_world_interact_held()
player.suppress_interact_until_release()
```

这属于明确依赖注入，不允许替换为场景树搜索、节点组查找或直接读取 `Input`。

## 8. 状态机

```gdscript
enum State {
    IDLE,
    COLLECTING,
}
```

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> COLLECTING: try_start 成功
    COLLECTING --> IDLE: 产物原子提交成功
    COLLECTING --> IDLE: 移动或 UI 中断
    COLLECTING --> IDLE: 目标失效
    COLLECTING --> IDLE: 完成时背包提交失败
```

不新增 `COMPLETED`、`CANCELLED` 或 `FAILED` 长期状态。它们是离开 `COLLECTING` 时发生的结果事件。

状态不变量：

1. `IDLE` 时不得持有当前轮上下文、目标、产物快照或有效计时数据。
2. `COLLECTING` 时必须存在有效玩家、背包、锁定目标、正数 duration 和非空产物快照。
3. 同一 `CollectCtrl` 同一时间最多存在一轮采集。
4. 只有成功提交产物后才能发出 `collection_completed`。
5. 所有失败和中断只能发出 `collection_cancelled`，不得部分发放产物。

## 9. 信号契约

```gdscript
signal collection_started(ctx: InteractionCtx, duration: float)
signal collection_progress_changed(progress: float)
signal collection_completed(ctx: InteractionCtx, result: SystemResult)
signal collection_cancelled(ctx: InteractionCtx, reason: String)
```

### 9.1 collection_started

- 在状态已经切换为 `COLLECTING` 后发出。
- `duration` 来自本轮配置快照。
- `CollectProgressView` 收到后显示并归零。

### 9.2 collection_progress_changed

- 只在 `COLLECTING` 状态发出。
- `progress` 固定为 `0.0` 到 `1.0`。
- 不把 elapsed 或 duration 的可变引用交给 View。

### 9.3 collection_completed

- 只在全部产物已成功进入背包后发出。
- `result.succeeded` 必须为 `true`。
- `result.changes` 至少包含：

```text
facility_id
instance_id
items_added
item_totals
time_cost
```

- 第一版不因为成功完成而刷新全局 HUD 文本。

### 9.4 collection_cancelled

- 所有未产出结束路径统一使用该信号。
- `reason` 是可直接显示给玩家的中文文本。
- 发出前必须清理本轮状态。
- 发出后必须屏蔽 interact 直到物理按键松开。

## 10. 一轮采集调用链

### 10.1 轻按 E 开始

```text
GameInputCtrl 收到 interact just-pressed
-> 确认当前没有模态 UI
-> 消费输入事件
-> PlayerInteractor.try_interact()
-> InteractableComp.request_interaction(player, PRIMARY)
-> InteractionService.execute(ctx)
-> 解析出 InteractAct.COLLECT
-> InteractionDispatcher
-> CollectHandler.execute(ctx)
-> ConfigDb.facility.get_collection_info(facility_id, level)
-> player.collect_ctrl.try_start(ctx, info)
-> state = COLLECTING
-> collection_started
-> CollectProgressView 显示
-> InteractionService 发出 interaction_request_finished
```

此时交互请求已完成，但采集尚未完成，也没有发放产物。

### 10.2 物理帧推进

每个物理帧按以下顺序：

```text
确认仍为 COLLECTING
-> 检查玩家移动输入
-> 检查 UiStateService 当前没有模态 UI
-> 检查锁定目标仍有效、在范围内且可交互
-> 任一失败则取消
-> elapsed += delta
-> 发出 collection_progress_changed
-> elapsed >= duration 时尝试完成
```

如果取消条件与完成时间在同一物理帧发生，取消条件优先，不发放产物。

### 10.3 成功完成

```text
ItemContainerComp.try_add_items(outputs_snapshot)
-> 全部成功
-> 构造成功 SystemResult
-> 清理本轮状态并回到 IDLE
-> collection_completed
-> CollectProgressView 隐藏
-> 查询 player.is_world_interact_held()
```

E 已松开时结束。

E 仍按住时，使用 `call_deferred()` 在下一帧尝试同一锁定目标，避免在完成函数内部嵌套启动下一轮。

### 10.4 连续下一轮

```text
下一帧
-> 再次确认原目标有效
-> 原目标.request_interaction(player, original_cmd)
-> 重新经过 InteractionService、Handler、配置读取和容量预检
-> 成功则开始新一轮
-> 失败则停止连续采集并 suppress 到松开
```

下一轮不得直接复用上一轮的配置对象或把 elapsed 清零后继续。

## 11. 开始预检

`CollectCtrl.can_start(ctx, info)` 必须是无副作用检查。

检查项目：

1. 当前状态为 `IDLE`。
2. `ctx.actor` 是当前 `PlayerCtrl`。
3. 玩家存在有效 `ItemContainerComp`。
4. 玩家没有活动移动输入。
5. `ctx.target` 是有效 `Area2D`。
6. `PlayerInteractor.is_interactable_available(ctx.target)` 返回 `true`。
7. 配置存在且能构建非空产物快照。
8. 全部产物快照能完整进入背包。

`try_start(ctx, info)` 必须再次调用同一套预检，因为 `can_execute()` 可被提示 UI 单独调用，而正式 `execute()` 不能假设之前一定发生过预检。

这不是重复业务校验，而是无副作用查询与正式状态变更之间的必要防线。

配置字段合法性由 Luban 负责。运行时不得再次循环检查每个 ItemPair 的 ID 和数量是否合法。

## 12. 产物快照与确定性

启动当前轮时：

1. 把同一 `item_id` 的配置产物汇总。
2. 按 `item_id` 升序生成 `ItemStack` 快照。
3. 用该快照完成开始容量预检。
4. 当前轮完成时提交同一份快照。

这样可以保证：

- 同一轮前后产物一致。
- 配置热重载或设施等级变化不会改变已经开始的一轮。
- 多产物处理顺序确定。
- 未来接入掉落物时可以继续使用已经冻结的 item_id 升序规则。

成功完成后的下一轮必须重新读取配置并创建新快照。

## 13. 背包容量与原子性

### 13.1 开始前

如果全部产物无法完整进入背包：

- 不开始计时。
- 不显示进度条。
- 返回 `SystemResult.failure("背包空间不足。")`。
- `InteractionService` 把失败文本发送给 `FeedbackService`。

### 13.2 计时期间

背包仍然可能因其他系统发生变化。本需求不锁定或预留背包槽位。

### 13.3 完成时

只调用一次原子操作：

```gdscript
item_container.try_add_items(outputs_snapshot)
```

成功：全部产物进入背包。

失败：任何产物都不进入背包，发出取消，显示“背包空间不足，采集未完成。”并停止连续采集。

不得执行：

```text
can_add_items
-> 再循环逐个 add_item
```

也不得在失败时吞掉产物、只添加部分产物或暂存到隐藏容器。

## 14. 取消规则

统一取消步骤：

```text
确认当前为 COLLECTING
-> 保存需要发送的 ctx 和 reason
-> 清理状态并回到 IDLE
-> player.suppress_interact_until_release()
-> FeedbackService.set_message(reason)
-> collection_cancelled(ctx, reason)
```

取消原因：

| 原因 | 玩家反馈 |
|---|---|
| 开始移动 | 采集已取消。 |
| 打开模态 UI | 采集已取消。 |
| 目标离开范围 | 采集目标已失效。 |
| 目标被禁用或销毁 | 采集目标已失效。 |
| 完成时背包提交失败 | 背包空间不足，采集未完成。 |
| 玩家或 CollectCtrl 退出场景 | 不保证显示反馈，但不得产出 |

重复取消必须无副作用。`IDLE` 状态下调用取消不得重复发信号或刷新反馈。

## 15. 移动边界

`PlayerCtrl` 继续读取当前移动输入，并维护：

```gdscript
signal movement_started
var _movement_input_active: bool
```

建议查询：

```gdscript
func is_movement_input_active() -> bool
```

规则：

- 输入从零向量变为非零向量时发出一次 `movement_started`。
- 从一个非零方向切换到另一个非零方向时不重复发出。
- 回到零向量后，再次出现非零输入时重新发出。
- `CollectCtrl` 开始前查询当前状态，采集中监听 `movement_started`。
- 以“存在移动输入”为取消条件，而不是以角色是否实际改变坐标为条件。

因此玩家顶住墙壁但持续输入移动方向时，也不能继续采集。

## 16. 目标锁定与范围检查

`PlayerInteractor` 增加：

```gdscript
func is_interactable_available(interactable: Area2D) -> bool
```

返回 true 必须同时满足：

- 节点仍然有效。
- 节点仍在 `_nearby_interactables` 中。
- 节点仍符合交互候选条件。
- 节点当前 `can_interact(actor)` 返回 true。

该方法不得调用 `get_active_interactable()` 后进行相等判断，因为锁定目标不必继续是最近目标。

`CollectCtrl` 在物理帧中查询该方法。当前候选数量很少，不新增额外范围信号或目标监听组件。

## 17. 新交互阻断

`PlayerCtrl` 增加玩家级策略查询：

```gdscript
func can_request_world_interaction() -> bool
```

第一版规则：

```text
collect_ctrl == null 或 collect_ctrl.is_collecting() == false
```

`PlayerInteractor.try_interact()` 在寻找目标前调用该查询。

采集中再次按 E 时：

- `GameInputCtrl` 仍消费输入事件。
- `PlayerInteractor` 不发起新请求。
- 不取消当前轮。
- 不显示失败文本。
- 不把输入加入队列。

本设计不新增通用 BusyService 或全局 ActorAction 框架。未来出现第二种互斥玩家动作时，再独立评审是否需要抽取更通用的玩家动作状态。

## 18. 模态 UI 中断

`CollectCtrl` 监听 `UiStateService.active_modal_changed`。

```text
active_modal 从 NONE 变为任意模态状态
-> 取消当前采集
-> 然后面板继续打开并冻结玩家
```

`UiStateService` 的状态信号必须在 `ItemUiSessionCtrl` 冻结玩家处理前同步触发，以保证采集状态先清理。

`InteractionPrompt` 和未来 `RepairOverlay` 是非模态 UI，不改变 `active_modal`，因此不会取消采集。

## 19. 输入装配

### 19.1 冻结方案

采用当前单玩家规模下的显式绑定：

```text
GameInputCtrl
-> PlayerCtrl
-> CollectCtrl
```

建议接口：

```gdscript
# PlayerCtrl
func bind_input_ctrl(input_ctrl: GameInputCtrl) -> void
func is_world_interact_held() -> bool
func suppress_interact_until_release() -> void
```

`GameInputCtrl._ready()` 对配置的当前玩家执行一次绑定。

`CollectCtrl` 只调用 `PlayerCtrl` 的玩家输入能力，不知道 `GameInputCtrl` 的具体场景位置。

### 19.2 明确拒绝的方案

- 不把 `GameInputCtrl` 改成 Autoload。
- 不让 `CollectCtrl` 调用 `Input.is_action_pressed()`。
- 不用 `get_tree().get_first_node_in_group()` 搜索输入控制器。
- 不用绝对 NodePath 搜索 Main 下的输入节点。
- 不为两个方法新增 `InputStateService`、事件总线或 Callable 注入框架。

### 19.3 后续升级条件

只有正式出现以下需求时，才评审 `PlayerInputComp`：

- 本地多人。
- 不同设备控制不同玩家。
- AI 临时接管玩家。
- 输入录制、回放或网络同步。
- 玩家移动、技能和工具输入统一迁移。

## 20. InteractionService 信号语义

现有：

```gdscript
signal interaction_finished(ctx: InteractionCtx, result: SystemResult)
```

改为：

```gdscript
signal interaction_request_finished(ctx: InteractionCtx, result: SystemResult)
```

含义：

- Handler 已经返回。
- `result.succeeded` 表示请求是否被接受和执行。
- 对即时动作，可能同时意味着玩法完成。
- 对 COLLECT，只表示采集成功开始或启动失败。

异步采集最终结果只能通过：

```text
collection_completed
collection_cancelled
```

实现时必须全仓搜索并更新旧信号名，不保留两个同义信号。

## 21. 反馈与日志

### 21.1 FeedbackService

立即请求失败由 `InteractionService` 发送非空失败文本：

```text
背包空间不足。
正在采集中。
采集目标不可用。
```

已经开始后的取消或提交失败由 `CollectCtrl` 发送。

正常成功完成第一版不刷新全局 HUD，避免按住 E 时重复刷“采集完成”。未来成功飘字或物品图标属于独立 UI 需求。

### 21.2 GameLog

- 保留 `InteractionService` 现有集中请求日志。
- `CollectCtrl` 不为正常开始、进度和成功完成增加第二份重复日志。
- 缺少必要组件、无有效输入绑定等工程装配错误使用 `GameLog.error`。
- 目标离开、玩家移动、背包变化等正常玩法分支不记录为 error。

`SystemResult` 继续作为结果数据，不与 `GameLog` 合并。

## 22. 数据设计

继续使用 `facility.xlsx -> collection`：

```text
facility_id + level
-> time_cost: float
-> stamina_cost: int
-> outputs: Array[ItemPair]
```

第一版约束：

- `time_cost > 0`。
- `stamina_cost == 0`。
- `outputs` 至少包含一项有效产物。
- 产物 ID、数量和字段完整性由 Luban 生成校验负责。

当前污水池配置需要用户手动确认：

```text
facility_id = 1004
level = 1
time_cost = 1
stamina_cost = 0
outputs = item 1000 x10
```

本设计任务和后续编程任务不得代为修改、覆盖、暂存或提交用户 Excel。

## 23. 场景树

```text
Player                         CharacterBody2D + PlayerCtrl
├── VisualSprite               Sprite2D
├── CollectProgressView        ProgressBar 场景实例
├── FootAnchor                 Marker2D
├── BodyCollisionShape         CollisionShape2D
├── InteractionDetector        Area2D + PlayerInteractor
│   └── InteractionDetectionShape
├── Inventory                  Node + ItemContainerComp
└── CollectCtrl                Node + CollectCtrl
```

`PlayerCtrl` 的场景引用至少包括：

```text
item_container -> Inventory
collect_ctrl -> CollectCtrl
```

`CollectProgressView` 通过导出引用或明确 setup 绑定同一玩家下的 `CollectCtrl`。不得通过全局搜索发现控制器。

## 24. CollectProgressView

第一版根节点直接使用 `ProgressBar`，不再增加无功能容器。

建议初始布局：

```text
相对玩家 x = -24
相对玩家 y = -76
宽度 = 48
高度 = 6
```

冻结行为：

- 默认隐藏。
- `mouse_filter = MOUSE_FILTER_IGNORE`。
- 不显示百分比文本。
- 不显示“采集中”。
- 不显示剩余秒数。
- 不显示物品图标。
- `collection_started`：value = 0，显示。
- `collection_progress_changed`：value = progress * 100。
- `collection_completed`：隐藏。
- `collection_cancelled`：隐藏。

连续下一轮通过 deferred 请求开始，第一版允许完成与下一轮开始之间存在至多一帧的隐藏间隔，不为消除该间隔增加额外状态。

## 25. 生命周期与存档

- 采集状态不进入存档。
- 存档只保存已经进入背包的最终物品数量。
- 玩家退出场景、地图切换或 CollectCtrl 被释放时，未完成轮次直接取消且不产出。
- 读档后不会恢复一半进度，玩家需要重新按 E。
- 不建立脱离玩家生命周期的全局采集计时器。

## 26. 第二消费者压力测试

### 26.1 当前实例

污水池 `1004 / Lv1`：单产物、1 秒、玩家背包接收。

结果：完整支持。

### 26.2 相似实例

未来采集点一次产生多种物品。

结果：同 item_id 汇总、按 ID 升序快照、全量容量预检和原子提交可以直接支持。

### 26.3 边界异类：NPC 采集

未来嫩枝 NPC 可能采集资源，但它还需要目标选择、寻路、工作队列、接收容器和中断规则。

冻结结论：

- 当前不增加 `NpcCollectCtrl`、通用 `CollectComp` 或任务接口。
- 当前 `CollectCtrl` 不直接读取键盘，计时和提交逻辑保持独立。
- 正式设计 NPC 工作系统时，再根据真实需求决定复用、移动或抽取共享部分。

这是有意识的延后，不是遗漏第二消费者。

### 26.4 边界异类：掉落物

掉落物需要生成、视觉、拾取、部分拾取、同类合并、生命周期和存档边界。

冻结结论：本需求不实现。未来掉落物完成后，采集可改为“按 item_id 升序尽量放入背包，剩余部分掉到地上”。

### 26.5 边界异类：本地多人

当前绑定只服务一个本地玩家。正式出现本地多人时重新设计 per-player `PlayerInputComp`，不在当前需求中预建。

## 27. 文件边界

### 27.1 新增

```text
scripts/actors/player/collect_ctrl.gd
scripts/ui/player/collect_progress_view.gd
scenes/ui/player/collect_progress_view.tscn
tests/integration/collect_ctrl_test.gd
tests/integration/collect_ctrl_test.tscn
```

对应 `.uid` 由 Godot 生成并随正式脚本提交。

如进度条行为无法在 `collect_ctrl_test` 中清晰覆盖，可以新增：

```text
tests/integration/collect_progress_view_test.gd
tests/integration/collect_progress_view_test.tscn
```

不得为了凑文件结构提前创建空测试。

### 27.2 修改

```text
autoload/interaction_service.gd
scripts/input/game_input_ctrl.gd
scripts/actors/player/player_ctrl.gd
scripts/actors/player/player_interactor.gd
scripts/systems/interactions/handlers/collect_handler.gd
scenes/actors/player/player.tscn
tests/integration/collect_interaction_test.gd
tests/integration/collect_interaction_test.tscn
```

如旧信号存在其他真实引用，只修改实际引用文件，不顺手重构无关交互代码。

### 27.3 删除

本需求不删除正式文件。

`CollectHandler` 文件保留，但删除其中立即把产物写入背包的旧实现。

### 27.4 用户维护且禁止修改

```text
config/luban/__beans__.xlsx
config/luban/__enums__.xlsx
config/luban/__tables__.xlsx
config/tables/facility.xlsx
config/tables/item.xlsx
config/tables/recipe.xlsx
```

当前受保护未跟踪场景同样不得代为删除、覆盖、暂存或提交：

```text
scenes/interactables/interaction_area.tscn
scenes/interactables/purification_basin_ruin.tscn
scenes/interactables/world_tree_feed_point.tscn
scenes/ui/processing_panel.tscn
```

编程任务还必须保留当前公共物品会话相关的用户或进行中改动，不得为了本需求回退。

## 28. 实现顺序

### 前置：完成全局 UI 输入设计实现

- 完成 `GameInputCtrl`、PlayerPanel 和 held-interact 屏蔽契约。
- 通过《背包快捷入口与全局 UI 输入规则设计》的输入测试。

验收：`is_world_interact_held()` 和 `suppress_interact_until_release()` 已存在且工作正常。

### 提交 1：补齐玩家动作和交互边界

- `PlayerCtrl` 增加移动状态、`movement_started`、`collect_ctrl` 引用和输入绑定能力。
- `PlayerInteractor` 增加指定目标可用查询和采集中交互阻断。
- `GameInputCtrl` 在启动时绑定玩家。
- `interaction_finished` 全量改名为 `interaction_request_finished`。

验收：现有 OPEN、SLEEP、COLLECT 请求仍能解析；移动状态和输入屏蔽专项测试通过。

### 提交 2：实现 CollectCtrl 并迁移 CollectHandler

- 新增 `CollectCtrl` 两状态状态机。
- 实现开始预检、快照、计时、取消、原子提交和 deferred 连续下一轮。
- `CollectHandler` 改为轻量转交。
- 接入失败与取消反馈。

验收：不挂进度条时，单轮、连续、移动取消、目标失效和容量变化测试全部通过。

### 提交 3：接入玩家头顶进度条

- 新增 `CollectProgressView` 场景和脚本。
- 修改 `player.tscn`，挂载 `CollectCtrl` 与进度条。
- 绑定四个采集信号。

验收：运行正式污水池场景时，进度条只在采集中显示，完成和取消后隐藏。

### 提交 4：全量集成回归

- 更新旧立即采集测试。
- 完成 held、松开、重复按键、B 面板、目标切换和背包边界矩阵。
- 运行全部正式集成测试、headless smoke check 和 Godot editor 扫描。
- 全仓搜索旧信号名和旧立即采集语义。

验收：所有测试通过，工作区只包含本需求文件与用户原有未提交改动。

## 29. 测试矩阵

### 29.1 单轮行为

- 轻按 E 后立即松开，仍在 `time_cost` 后产出一次。
- 计时未完成前背包数量不变化。
- 完成后全部产物一次性进入背包。
- 成功结果包含正确 items_added 和 item_totals。

### 29.2 连续行为

- 按住 E，第一轮完成后自动开始第二轮。
- 任意时刻最多只有一轮处于 `COLLECTING`。
- 每一轮重新读取配置和执行容量预检。
- 松开 E 后当前轮继续，但完成后不再开始下一轮。
- 连续下一轮启动失败后不重复尝试，必须松开再按。

### 29.3 重入

- 采集中再次按 E 不重置进度。
- 采集中多次按 E 不累计轮数。
- 采集中按 E 不会对其他目标执行 OPEN、SLEEP 或 COLLECT。

### 29.4 移动

- 开始采集时已经存在移动输入，启动失败。
- 采集中出现移动输入，立即取消且无产出。
- 顶住墙壁但持续有移动输入，同样取消。
- 移动取消后持续按住 E 不重启。
- 松开 E 后重新按下可以再次采集。

### 29.5 目标

- 原目标在范围内时正常完成。
- 更近目标出现时不切换。
- 原目标离开范围时取消。
- 原目标被禁用时取消。
- 原目标 queue_free 时取消且无错误引用。
- 连续下一轮仍请求原目标，不请求新的最近目标。

### 29.6 背包

- 全部产物可容纳时允许开始。
- 任一产物无法完整容纳时拒绝开始。
- 多产物配置按 item_id 汇总并确定性处理。
- 计时期间背包变化导致完成时无法提交，本轮全部无产出。
- 原子提交失败后停止连续采集。

### 29.7 UI 与输入

- 开始后进度条显示并从 0 增长。
- 进度值始终在 0 到 1 的信号契约范围。
- 完成或取消后进度条隐藏。
- 按 B 取消采集后正常打开 PlayerPanel。
- 模态 UI 打开后 held-interact 返回 false。
- RepairOverlay 或普通 Prompt 不取消采集。
- 关闭面板的 E 不会穿透并重新开始采集。

### 29.8 信号语义

- 请求 Handler 返回时只发 `interaction_request_finished`。
- 计时完成前不发 `collection_completed`。
- 成功只发一次 `collection_completed`。
- 失败或中断只发一次 `collection_cancelled`。
- 全仓不存在 `interaction_finished` 旧引用。

### 29.9 生命周期

- 玩家退出场景时未完成采集不产出。
- 地图退出时未完成采集不产出。
- 采集状态不进入存档。

### 29.10 正式回归

- 污水池正式 COLLECT 链通过。
- 净水器 OPEN 和加工链不回退。
- PlayerPanel 与 FacilityPanel 输入矩阵不回退。
- 世界树面板、中央水槽和升级链不回退。
- 树屋睡眠与 NightService 不回退。
- ItemContainer、ItemSlot 和公共物品会话测试通过。
- `tools/debug/run_headless_smoke_check.ps1` 通过。
- Godot 4.7 headless editor 扫描无脚本解析错误。

## 30. 删除测试

实现完成后必须验证以下内容确实可以删除或不存在：

- `CollectHandler.execute()` 中立即调用 `try_add_items()` 的旧逻辑。
- `CollectHandler` 中把 `time_cost` 仅写入结果但不计时的旧逻辑。
- `interaction_finished` 旧信号名。
- `PlayerInteractor` 中硬编码 E / Space 的旧输入轮询；该项应由前置输入设计删除。
- 任何新加入的 `Input.is_action_pressed(&"interact")` 采集读取。

不得删除：

- `CollectHandler` 本身。
- `InteractionService`、Dispatcher 或 Handler 抽象。
- `ItemContainerComp` 的原子批量接口。
- `FeedbackService`。

## 31. 最终验收标准

设计实现完成必须同时满足：

1. 轻按 E 可以在松开后完成一轮计时采集。
2. 按住 E 可以顺序连续采集且绝不并行。
3. 移动、模态 UI 和目标失效可靠取消，且没有产物。
4. 取消后必须松开再按，不能因 held 状态自动复活。
5. 当前轮和连续链始终锁定原目标。
6. 背包不足时不开始；完成时容量变化也不会产生部分写入。
7. 玩家头顶进度条准确显示，空闲时不占画面。
8. 请求完成和采集完成信号语义已经分离。
9. 正常连续采集不刷全局成功文本。
10. 不存在掉落物、体力、NPC 或通用 Action 框架的附带实现。
11. 不修改或提交用户 Excel 和受保护场景。
12. 专项测试、全量回归、旧引用搜索和 smoke check 全部通过。
