# 破损设施修复与 Level 0 激活设计

## 1. 文档状态

| 字段 | 内容 |
|---|---|
| 设计状态 | 已冻结 |
| 文档版本 | 1.0 |
| 更新日期 | 2026-07-14 |
| 冻结日期 | 2026-07-14 |
| 待确认问题 | 0 |
| 实现状态 | 暂缓实现 |
| 实现优先级 | 完成下一项设计需求后再排期 |
| Godot 版本 | 4.7 stable |

本文冻结破损设施从 `level = 0` 修复到 `level = 1` 的通用运行时、交互和 UI 设计。当前只授权实现通用系统和测试设施，不授权为尚未完成玩法设计的正式设施填写成本、功能或场景配置。

本需求暂缓实现。当前优先进入“夜晚结算迁移与旧世界树链路清理”设计；该设计完成并冻结后，再由 `WorldTree-编程` 根据项目状态安排本需求。

## 2. 设计结论摘要

1. `FacilityComp.level = 0` 是合法的破损、未激活状态，不新增 `repaired`、`is_operational` 等重复状态。
2. 修复本质是升到目标等级 Lv1，成本读取 `facility.upgrade.info[1]`。
3. 玩家新建设施和世界树等非破损设施可以直接从 Lv1 开始，不要求配置 `upgrade.info[1]`。
4. Lv0 设施不能打开正式设施面板；玩家进入交互范围后显示非模态 `RepairOverlay`。
5. 鼠标点击修复按钮和按 E 使用同一个 `InteractableComp -> InteractionService -> RepairHandler` 调用链。
6. 修复成功立即生效，不进入 `NightService`，不自动打开正式设施面板。
7. 修复前后复用同一个 `InteractableComp` 和 `CollisionShape2D`，只切换 `slot` 与 `action_target`。
8. `FacilityRepairComp` 协调材料、storage、视觉和交互切换，不执行具体加工、存储、传送等设施功能。
9. 第一版只专门协调 `FacilityStorageBinder`，不提前建立通用能力激活框架。
10. 第一版不接入正式设施，不修改正式 Luban Excel，不删除仍在运行的旧修复链。

## 3. 目标

- 让破损设施使用统一、明确的 Lv0 状态。
- 让修复成本继续复用建筑升级表，不创建重复的 repair 配置表。
- 让玩家靠近破损设施时直接看到修复材料和按钮。
- 让材料扣除、storage 初始化、视觉切换和交互切换具备明确的原子边界。
- 让修复后的设施继续复用正式 `OPEN`、`TRAVEL` 或其他交互处理器。
- 让净水器废墟、存储设施废墟和无面板遗迹入口都能使用同一修复系统。
- 为第一座正式修复设施保留独立玩法设计空间，不在通用系统中写死成本或功能。

## 4. 非目标

- 不选择第一座正式修复设施。
- 不冻结任何正式设施的 `facility_id`、修复成本或修复后功能。
- 不修改首次复苏奖励、生命芽产量或世界树升级成本。
- 不实现建筑等级回退、损坏、拆除或再次变回 Lv0。
- 不实现修复进度条、分批投入、施工时间、夜晚施工或材料退款。
- 不实现多人同时修复、后台修复队列或 NPC 施工。
- 不新增 `RepairInteractable`，继续复用 `InteractableComp`。
- 不新增 `FacilityVisualComp`，第一版由 `FacilityRepairComp` 管理两组视觉引用。
- 不建立通用 `FacilityActivationTarget` 或所有能力统一激活框架。
- 不设计正式存档系统；只冻结未来存档所需的状态所有权。

## 5. 关键不变量

1. `FacilityComp.level` 是设施修复状态的唯一真相。
2. `level = 0` 合法，表示破损且尚未激活。
3. 正常游戏运行中设施等级只能保持或提高，不能降低。
4. 修复目标等级固定为 `1`，因此成本查询 key 固定为 `upgrade.info[1]`。
5. `upgrade.info` 是 `Dictionary[int, UpgradeInfo]`，key 是目标等级，不是从 0 开始的数组下标。
6. Lv0 不要求存在 storage 配置；Lv1 必须具备场景所声明 storage group 的配置。
7. 材料扣除之前必须完成所有玩家可预见条件和场景装配预检。
8. 材料扣除与修复提交过程同步执行，中间禁止 `await`。
9. `FacilityComp.set_level(1)` 是最后的正式状态提交。
10. `level_changed` 监听者被调用时，Lv1 storage、视觉和交互必须已经可用。
11. 修复成功后不自动打开设施面板。
12. 同一时间只显示当前最近交互目标对应的一个修复窗口。

## 6. 玩家流程

### 6.1 进入范围

```text
玩家进入破损设施的 InteractableComp 范围
-> PlayerInteractor 选出最近的可用目标
-> active_interactable_changed
-> InteractionUiController 判断目标为 Lv0 + FacilityRepairComp
-> 隐藏普通 InteractionPrompt
-> RepairOverlay 绑定目标并自动显示
```

不要求玩家面向设施，也不要求先按 E。进入当前优先目标的交互范围即可显示。

### 6.2 查看需求

```text
RepairOverlay
-> 读取 FacilityRepairComp
-> 查询 facility.catalog 获取设施名称
-> 查询 facility.upgrade.info[1]
-> 读取玩家 ItemContainerComp 当前数量
-> 显示每种材料的 当前数量 / 需求数量
-> 根据 can_repair() 更新修复按钮
```

Overlay 只在显示期间监听玩家背包 `item_amount_changed`。窗口隐藏后不继续刷新。

### 6.3 发起修复

按钮和键盘共用一条链路：

```text
鼠标点击 RepairButton 或玩家按 E
-> 当前 InteractableComp.request_interaction(actor, PRIMARY)
-> InteractionService 解析 repair + PRIMARY
-> InteractAct.REPAIR
-> RepairHandler.can_execute(ctx)
-> FacilityRepairComp.can_repair(player_items)
-> RepairHandler.execute(ctx)
-> FacilityRepairComp.try_repair(player_items)
```

按钮不得直接调用 `try_repair()`，否则会绕过正式交互配置、Handler、日志和 `interaction_finished`。

### 6.4 修复完成

```text
全部预检通过
-> 一次性扣除玩家背包全部材料
-> 所有 FacilityStorageBinder.apply_level(1)
-> 切换 Level0Visual / Level1Visual
-> InteractableComp.slot = main
-> InteractableComp.action_target = main_action_target
-> FacilityComp.set_level(1)
-> repair_completed(previous_level=0, current_level=1)
-> InteractionUiController 重新路由同一个 InteractableComp
-> 隐藏 RepairOverlay
-> 显示 main 对应的普通交互提示
```

玩家需要再次按 E 才会执行修复后的正式交互。

## 7. 职责表

| 对象 | 负责 | 不负责 |
|---|---|---|
| `FacilityComp` | 设施 ID、实例 ID、当前等级、等级变化信号 | 修复成本、视觉、storage、UI |
| `FacilityRepairComp` | 修复成本查询、材料事务、Binder 协调、视觉和交互切换 | 加工、传送、打开面板、通用夜晚结算 |
| `FacilityStorageBinder` | 指定等级 storage 配置的预检和应用 | 决定设施是否修复、扣除材料 |
| `RepairHandler` | 从交互上下文取得修复组件和玩家容器并转发 | 复制修复业务规则、搜索场景中的容器 |
| `InteractableComp` | 创建交互上下文、保存当前 slot 和 action_target、提供提示文本 | 判断设施具体修复成本 |
| `InteractionUiController` | 在普通提示和修复 Overlay 之间路由 | 修复业务、物品事务、设施功能 |
| `RepairOverlay` | 展示材料、按钮、反馈、锚点跟随 | 直接修改等级、扣材料、执行修复逻辑 |
| `PlayerInteractor` | 管理范围内目标并选择最近目标 | 识别修复类型、控制具体 UI |

## 8. 数据设计

### 8.1 facility.upgrade

修复继续使用现有升级表：

```text
BuildingUpgrade.id = facility_id
BuildingUpgrade.info[target_level] = 升到目标等级的需求
```

含义：

```text
upgrade.info[1] = Lv0 -> Lv1 修复
upgrade.info[2] = Lv1 -> Lv2 正常升级
upgrade.info[3] = Lv2 -> Lv3 正常升级
```

`info` 是 `Dictionary`，不是 `Array`。`info[0]` 表示“升到 Lv0”，本项目没有该行为。

第一版修复只解释：

```text
CondType.ITEM + CondOpt.CONSUME
```

全部修复材料从当前玩家背包消耗。世界树升级所使用的中央水库特殊来源规则不适用于普通设施修复。

### 8.2 facility.interaction

同一个设施可以同时配置 repair 和 main：

```text
id    slot    cmd       action   prompt
X     repair  PRIMARY   REPAIR   修复
      main    PRIMARY   OPEN     打开
```

无面板设施可以配置：

```text
id    slot    cmd       action   prompt
X     repair  PRIMARY   REPAIR   修复
      main    PRIMARY   TRAVEL   进入
```

修复后的动作不固定为 `OPEN`。`FacilityRepairComp` 只切换到 `main` 和 `main_action_target`，最终动作仍由 interaction 配置解析。

### 8.3 facility.storage

Lv0 不配置 storage。Lv1 开始提供正式存储组：

```text
facility_id -> level=1 -> storage_key -> StorageSlotInfo[]
```

净水器可以有 input/output 两个 Binder，箱子可以只有 main，一个无存储的入口可以没有 Binder。

### 8.4 facility.component

`component` 继续描述正式启用等级的能力。第一版修复系统不根据该表动态创建组件；场景节点必须预先装配，表用于配置语义和后续查询。

### 8.5 正式内容边界

本设计不向 `config/tables/facility.xlsx` 添加测试行，也不修改任何正式设施数据。第一座正式修复设施必须另行确认：

- facility ID 和设施名称。
- 修复后的具体功能。
- `upgrade.info[1]` 成本。
- 与世界树升级、首次复苏奖励和其他主线资源的顺序关系。
- 是否存在资源软锁。

## 9. FacilityComp

`FacilityComp` 需要支持合法 Lv0：

```gdscript
signal level_changed(previous_level: int, current_level: int)

@export_range(0, 999, 1) var level: int = 1

func set_level(new_level: int) -> void
```

规则：

- `_ready()` 接受 `facility_id > 0`、`level >= 0` 和有效 `instance_id`。
- `is_valid_facility()` 接受 `level >= 0`。
- `set_level()` 允许相同等级并直接返回。
- 正常运行时新等级必须大于当前等级；降级直接断言。
- 更新成员后发出一次 `level_changed(previous, current)`。
- 暂不新增 `is_operational()`，调用方直接根据自己的领域需求判断 level。

## 10. FacilityRepairComp

建议场景引用：

```gdscript
facility_comp: FacilityComp
interactable_comp: InteractableComp
broken_visual: CanvasItem
active_visual: CanvasItem
repair_ui_anchor: Marker2D
main_slot: StringName = &"main"
main_action_target: Node
storage_binders: Array[FacilityStorageBinder]
```

建议接口：

```gdscript
signal repair_completed(previous_level: int, current_level: int)

func can_repair(player_items: ItemContainerComp) -> SystemResult
func try_repair(player_items: ItemContainerComp) -> SystemResult
func sync_from_level() -> void
```

### 10.1 初始化同步

```text
level == 0
-> broken_visual.visible = true
-> active_visual.visible = false
-> interactable.slot = repair
-> interactable.action_target = self

level >= 1
-> broken_visual.visible = false
-> active_visual.visible = true
-> interactable.slot = main_slot
-> interactable.action_target = main_action_target
```

`FacilityRepairComp` 修复后继续存在但保持惰性，不需要删除自身。

### 10.2 can_repair

依次检查：

1. 玩家容器有效。
2. `FacilityComp.level == 0`。
3. `upgrade.info[1]` 存在。
4. 条件全部为当前支持的物品消耗。
5. 重复物品行已汇总。
6. 玩家拥有全部材料。
7. 必要场景引用完整。
8. 所有 `storage_binders.can_apply_level(1)` 通过。

任意失败都不得修改背包、storage、视觉、交互或等级。

### 10.3 try_repair

`try_repair()` 重新执行完整预检，不能假设 UI 之前的 `can_repair()` 结果仍然有效。

预检通过后同步执行：

1. `player_items.try_remove_items(costs)`。
2. 所有 Binder `apply_level(1)`。
3. 切换视觉。
4. 切换 slot 与 action target。
5. `facility_comp.set_level(1)`。
6. 发出 `repair_completed(0, 1)`。
7. 返回成功 `SystemResult`。

配置、场景引用或 Binder 装配错误应在扣费前断言或预检失败。扣费后的步骤在正确装配下不得返回普通失败，因此第一版不引入复杂回滚框架。

## 11. FacilityStorageBinder

当前 `_ready()` 无条件读取 storage，与合法 Lv0 冲突。修改后：

```gdscript
func can_apply_level(level: int) -> bool
func apply_level(level: int) -> void
```

生命周期：

```text
_ready()
├── facility level == 0：只验证节点引用，不查询 storage
└── facility level >= 1：apply_level(current_level)
```

`can_apply_level(level)`：

- 查询指定 facility、level、storage_key 的槽位配置。
- 配置不存在时返回 false。
- 空容器允许首次初始化。
- 非空容器必须通过 `ItemContainerComp.can_reconfigure_slots()`。

`apply_level(level)`：

- 调用前要求 `can_apply_level(level)` 已通过。
- 空容器调用首次配置接口。
- 已配置容器调用重配置接口。
- 配置错误属于开发装配错误，使用断言暴露。

RepairComp 只迭代 Binder，不理解 `input`、`output`、`water`、`main` 等具体 key。

## 12. RepairHandler

`RepairHandler` 继承 `InteractionHandler`，注册到现有 `InteractAct.REPAIR`。

`can_execute(ctx)`：

- `ctx.action_target` 必须是 `FacilityRepairComp`。
- `ctx.actor` 必须提供有效玩家 `ItemContainerComp`。
- 转发到 `repair_comp.can_repair(player_items)`。

`execute(ctx)`：

- 重新取得同一目标和玩家容器。
- 转发到 `repair_comp.try_repair(player_items)`。

Handler 不搜索子节点，不遍历组件，不重复解析成本，不直接输出日志。统一日志和 `interaction_finished` 继续由 `InteractionService` 处理。

## 13. UI 路由

### 13.1 InteractionUiController

新增普通场景节点，不做 Autoload：

```text
UiRoot
├── Hud
├── InteractionUiController
├── InteractionPrompt
├── RepairOverlay
└── FacilityPanel
```

路由规则：

```text
target == null
-> 隐藏普通提示和 RepairOverlay

target.action_target is FacilityRepairComp
and target.facility_comp.level == 0
-> 隐藏普通提示
-> 显示 RepairOverlay

其他目标
-> 隐藏 RepairOverlay
-> 显示普通 InteractionPrompt
```

当前 `RootSurfaceController` 中连接 `active_interactable_changed` 并直接控制提示的职责必须移除，避免两个控制器同时更新 UI。

修复成功时目标 Area2D 没有变化，`active_interactable_changed` 不会再次发出。因此 `InteractionUiController` 必须临时监听当前 `FacilityRepairComp.repair_completed`，成功后主动重新路由当前目标。

### 13.2 InteractableComp 提示

新增：

```gdscript
func get_prompt_text() -> String
```

按当前 `facility_id + slot + PRIMARY` 查询 interaction 配置并返回 `prompt`。现有 `InteractionPromptController` 已经使用该方法，不需要了解 Luban 表结构。

### 13.3 RepairOverlay

场景树：

```text
RepairOverlay                          Control
└── RepairPanel                        PanelContainer
    └── PanelMargin                    MarginContainer
        └── RootVBox                   VBoxContainer
            ├── FacilityNameLabel      Label
            ├── StatusLabel            Label
            ├── RequirementList        VBoxContainer
            ├── RepairButton           Button
            └── FeedbackLabel          Label
```

规则：

- 非模态，不显示 Dimmer，不冻结玩家。
- Requirement 行由代码动态创建，第一版不增加独立行场景。
- 面板位于 `RepairUiAnchor` 上方并跟随摄像机。
- 面板最终位置限制在视口安全边距内，不能超出屏幕。
- 只有显示期间连接玩家背包和当前目标信号。
- 监听 `InteractionService.interaction_finished`，只接受当前 Interactable 且 `ctx.action == REPAIR` 的结果。
- 目标切换、离开范围、`tree_exiting` 或修复成功时完整解绑。

## 14. 场景结构

通用破损设施结构：

```text
BrokenFacility                         Node2D
├── Visuals                            Node2D
│   ├── Level0Visual                   CanvasItem
│   └── Level1Visual                   CanvasItem
├── RepairUiAnchor                     Marker2D
├── FacilityComp                       FacilityComp
├── InputContainer 等                  ItemContainerComp
├── StorageBinders                     FacilityStorageBinder
├── MainActionTarget                   Node
├── FacilityRepairComp                 FacilityRepairComp
└── MainInteractable                   InteractableComp
    └── CollisionShape2D               CollisionShape2D
```

关键引用：

```text
FacilityRepairComp.facility_comp -> FacilityComp
FacilityRepairComp.interactable_comp -> MainInteractable
FacilityRepairComp.broken_visual -> Visuals/Level0Visual
FacilityRepairComp.active_visual -> Visuals/Level1Visual
FacilityRepairComp.repair_ui_anchor -> RepairUiAnchor
FacilityRepairComp.main_action_target -> 正式功能组件
MainInteractable.facility_comp -> FacilityComp
MainInteractable.slot -> repair（初始值，运行时同步）
MainInteractable.action_target -> FacilityRepairComp（初始值，运行时同步）
```

视觉资产替换只需要调整两个 Visual 节点及 `RepairUiAnchor`，不影响修复逻辑和交互范围。

## 15. 状态与失败路径

### 15.1 状态机

```text
BROKEN
level = 0
RepairOverlay 可显示
repair 交互有效

COMMITTING
同步函数内部短暂状态
禁止 await
外部不应观察到中间状态

ACTIVE
level >= 1
RepairOverlay 不显示
main 交互有效
```

不保存独立状态枚举，状态由 `FacilityComp.level` 推导。

### 15.2 玩家可遇到失败

- 材料不足：不扣费，Overlay 保持并显示缺少内容。
- 已经修复：不扣费，重新路由为正常提示。
- 玩家离开范围：请求不再有效，Overlay 隐藏。
- 目标销毁：清理引用，忽略旧交互结果。
- 同帧重复请求：第一次成功后 level 已为 1，后续请求被拒绝，不重复扣费。

### 15.3 开发装配错误

- 缺少 `main_action_target`。
- 缺少视觉节点或 `RepairUiAnchor`。
- 声明了 Binder 但缺少 Lv1 storage 配置。
- interaction 缺少 repair 或 main 配置。
- 配置包含第一版不支持的条件类型。

这些问题应由场景启动验证、集成测试或开发断言暴露，不转化成模糊的玩家提示，也不静默跳过。

## 16. 生命周期与存档边界

- 正式存档系统不在本需求中实现。
- 未来存档只需要保存 `FacilityComp.level` 和各容器自身状态，不保存 `is_repaired`。
- `FacilityRepairComp` 的视觉、slot 和 action target 都是 level 的派生状态。
- 场景实例化或读档恢复后调用 `sync_from_level()`，不得再次扣费。
- Lv1 场景直接加载时 Binder 正常初始化，RepairOverlay 不显示。
- 设施节点销毁时 UI 必须断开信号，不保存节点引用。

## 17. 扩展性压力测试

| 类型 | 实例 | 结果 |
|---|---|---|
| 当前实现实例 | 测试破损设施 | 使用内存 Luban 配置验证完整 Lv0 -> Lv1 链路 |
| 相似实例 | 破损净水器 | 两个 storage Binder 初始化，修复后 main + OPEN + ProcessingView |
| 第二消费者 | 破损箱子 | 一个 main Binder，修复后 main + OPEN + StorageView |
| 边界异类 | 破损遗迹入口 | 没有 Binder，修复后 main + TRAVEL，不打开 FacilityPanel |
| 多目标 | 两个修复范围重叠 | PlayerInteractor 只选择最近目标，只显示一个 Overlay |
| 目标切换 | 破损目标切到正常目标 | Overlay 完整解绑，普通提示立即显示 |
| 目标销毁 | Overlay 显示时设施退出树 | UI 隐藏，不访问失效节点 |
| 多 Binder 原子性 | 第二个 Binder 配置缺失 | 扣费前失败，第一个 Binder 和背包都不变化 |
| 重复输入 | 按 E 与按钮近乎同时触发 | 只允许一次成功和一次扣费 |
| 直接 Lv1 | 场景初始 level = 1 | 正常视觉、storage 和 main 交互直接可用 |
| 未来能力 | 非存储组件需要预激活 | 出现第二个真实消费者后再设计通用激活接口 |

## 18. 测试配置策略

测试不得向正式 `facility.xlsx` 添加测试设施。

集成测试在内存中构造最小 Luban JSON 字典，通过正式生成类型创建：

```text
GlobalConfig.ConfigTables
FacilityConfigRepo
```

测试开始前暂时保存并替换 `ConfigDb.facility`；测试结束后在清理阶段恢复原仓库。测试可以同样替换 `ConfigDb.item`，保证名称与物品数据不依赖正式内容。

该策略验证正式生成结构、Repository 和运行时代码，不需要为生产类新增只供测试使用的依赖注入接口。

## 19. 文件变更清单

### 19.1 新增

```text
scripts/components/facility_repair_comp.gd
scripts/systems/interactions/handlers/repair_handler.gd
scripts/ui/interaction_ui_controller.gd
scripts/ui/repair_overlay.gd
scenes/ui/repair_overlay.tscn
tests/fixtures/test_broken_facility.tscn
tests/integration/facility_repair_flow_test.gd
tests/integration/facility_repair_flow_test.tscn
```

### 19.2 修改

```text
scripts/components/facility_comp.gd
scripts/components/facility_storage_binder.gd
scripts/components/interactable_comp.gd
autoload/interaction_service.gd
scripts/world/root_surface_controller.gd
scenes/app/main.tscn
```

实现时如果前序世界树需求已经为 `FacilityStorageBinder` 增加等价接口，应复用现有接口和命名，不重复实现第二套方法。

### 19.3 本轮不修改

```text
config/luban/*.xlsx
config/tables/*.xlsx
data/json/*.json
正式设施场景
正式设施玩法配置
首次复苏奖励配置
世界树升级配置
```

### 19.4 暂不删除

旧修复执行器、旧修复 `.tres` 和旧废墟场景在尚有正式运行消费者时继续保留。第一座正式设施迁移到本系统后，直接删除其对应旧链路，不增加兼容 Adapter。

## 20. 实现顺序

本需求在下一项设计完成后再排期。届时建议顺序：

1. 修改 `FacilityComp` 支持 Lv0 和统一等级信号。
2. 补齐或复用 `FacilityStorageBinder` 指定等级预检、应用接口。
3. 实现 `FacilityRepairComp` 和测试场景的状态同步。
4. 实现 `RepairHandler` 并注册 `REPAIR`。
5. 给 `InteractableComp` 增加配置提示读取。
6. 创建 `RepairOverlay`。
7. 创建 `InteractionUiController`，移除 `RootSurfaceController` 的旧提示路由。
8. 使用内存 Luban 配置完成完整集成测试。
9. 跑全量交互、库存、设施面板、世界树和主场景回归。
10. 完成后单独进入“第一座正式修复设施”设计，不在本实现中顺手接入。

## 21. 测试与验收

### 21.1 FacilityComp

- `level = 0` 通过有效性检查并获得有效实例 ID。
- `set_level(1)` 只发出一次 `level_changed(0, 1)`。
- 相同等级不重复发信号。
- 运行时降级触发断言。

### 21.2 StorageBinder

- Lv0 `_ready()` 不查询不存在的 storage，也不报错。
- Lv1 空容器按配置初始化。
- 修复时多个 Binder 全部预检后才开始扣费。
- 任意 Binder 不可应用时，所有容器和玩家背包保持不变。

### 21.3 修复事务

- 材料不足时无任何状态变化。
- 材料刚好足够时一次性扣除并完成修复。
- 重复材料行正确汇总。
- 成功后 storage、视觉、slot、target 全部已更新，再发出 `level_changed`。
- 在 `level_changed` 回调中观察到的设施已经完整可用。
- 双击或 E 与按钮同时请求不会重复扣费。

### 21.4 UI

- 进入最近 Lv0 目标范围自动显示 Overlay。
- Overlay 显示时普通提示隐藏。
- 玩家背包变化只在 Overlay 显示期间刷新。
- 修复成功后同一个 Area2D 被重新路由为普通 main 提示。
- 目标切换、离开范围和销毁都能完整解绑。
- 1024x576 和更大窗口下 Overlay 不超出视口。
- Overlay 不冻结玩家，也不阻挡无关屏幕区域输入。

### 21.5 回归

- 正常 Lv1 设施的 OPEN 行为不变。
- COLLECT、SLEEP、TRAVEL 等 Handler 不受影响。
- FacilityPanel、玩家背包和鼠标转移测试继续通过。
- 世界树 storage 重配置和夜晚升级测试继续通过。
- 主场景 Godot 4.7 解析与 smoke check 通过。
- 正式 Excel 和生成 JSON 没有因测试设施产生变化。

## 22. 冻结记录

本设计已经满足冻结条件：

1. 用户确认 Lv0、Overlay、交互复用、事务顺序和 Binder 边界。
2. 用户确认修复后的 main 动作不固定为 OPEN。
3. 用户确认通用系统与第一座正式设施内容分开设计。
4. 用户确认测试使用内存配置，不污染正式 Excel。
5. 用户确认旧修复链在首个正式消费者迁移时再删除。
6. 用户确认本需求暂缓实现，先处理下一项设计需求。
7. 待确认问题为 0。

后续实现不得自行选择正式修复设施、修改生命芽经济或添加通用能力激活框架。需要改变这些边界时，必须重新进入设计评审。
