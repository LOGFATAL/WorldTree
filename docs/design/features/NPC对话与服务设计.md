# WT-046A NPC 对话与服务设计

## 1. 文档状态

| 项目 | 内容 |
|---|---|
| 事项编号 | WT-046A |
| 设计状态 | 已冻结 |
| 文档版本 | 1.2 |
| 更新日期 | 2026-07-30 |
| 冻结日期 | 2026-07-30 |
| 待确认问题 | 0 |
| 实现状态 | 已完成：WT-046A 运行时、UI、schema 17 与专项测试已落地 |
| 当前 schema | 17 |
| 目标 schema | 17 |
| 实现证据 | NPC 配置基线 a9b5c80；final full 78/78、Godot parse、boot、Luban 一致性 PASS；evidence 20260730-081151-49588 |
| 后继事项 | WT-046B1 回归名册、WT-046B2 日程导航、WT-046B3 交易服务 |
| Godot 版本 | 4.7 stable |

本文是 WT-046A“NPC 链式对话与枝管家服务”的唯一权威设计，并继承 [WT-046 NPC 统一配置合同设计](NPC统一配置合同设计.md) v1.1。两者冲突时，统一配置合同决定配置结构、身份与状态所有权，本文件决定 A 阶段运行时、UI、存档、文件边界和验收。

### 1.1 v1.1 修订范围

本版本覆盖 v1.0 的以下结论：

1. 删除 `priority + dialogue_id + text` 单句选择模型，改用已生成的 `catalog + dialog.chains[].dialogs[]`。
2. 正式实现顺序对白、条件切链、一次性链、终点重复、每 NPC 对话次数和每链最后已读位置。
3. 新增 Main 唯一 `NpcTalkProgressCtrl`，把 `talk_progress` 纳入正式存档，schema 16 升至 17。
4. 说话者名称改从 NPC catalog 查询；`TalkComp` 不再保存第二份 `speaker_name`。
5. WT-046A 仍只实现固定枝管家和现有服务入口，不实现动态 NPC 回归、日程、交易或 Quest。

### 1.2 v1.2 启动顺序修订

focused quick 暴露出真实启动冲突：WorldTreeCtrl/WorldUnlockCtrl 在 NightService 中就绪时，初始区域设施尚未进入
FacilityRegistry，严格 GameConditionCtrl 因而无法读取世界树等级。本版本冻结以下后继修正：

1. NightService 的世界树/世界解锁注册只建立 pending 关系，不在节点 `_ready` 顺序中抢跑重建。
2. RegionHostCtrl 先完成初始区域 FacilityRegistry 登记，再显式触发唯一一次 WorldUnlock 初始化与区域同步。
3. 初始化和区域同步必须返回 `SystemResult` 并具备失败回滚；失败不得留下 initialized、active unlock 或设施索引残留。
4. 后续区域同样先登记设施再同步解锁；读档候选区域跳过普通同步，由恢复阶段统一重建。
5. WorldUnlockCtrl 不保留 `_world_tree_source` 或其他临时回退；BUILDING_LEVEL 唯一查询源仍是 FacilityRegistry。

## 2. 冻结结论

1. 枝管家菜单保持“培育 / 管理小人 / 聊聊 / 离开”。
2. 培育继续复用 `TwigNestCtrl`，不迁入对白系统。
3. “管理小人”安全关闭 TALK 后打开 WT-082 的同一管理窗口，并默认进入“小人”页。
4. NPC catalog 是 NPC 名称的唯一来源；TalkComp 通过 `NpcInteractionSourceComp` 取得唯一 `npc_id`。
5. dialog 以 `npc_id` 聚合 chains；数组顺序决定链优先级，最后一个可用链胜出。
6. 每个 NPC 必须有唯一默认链：`id=0`、位于首项、conds 为空、repeat=true、dialogs 非空。
7. 每条链内部按 dialogs 数组顺序播放；ID 只负责稳定保存和诊断，不决定顺序。
8. `repeat=false` 的链读完后退出候选；`repeat=true` 的链读完后重复最后一句。
9. 每次请求新对白都重新求值条件；链失去条件时保留历史进度，恢复条件后继续。
10. 每成功显示一条配置对白，立即原子提交该链最后已读 ID，并令该 NPC `talk_count + 1`。
11. 条件失败、目标失效、空文本、UI 未显示或会话已关闭时不推进进度。
12. Main 中新增唯一、非 Autoload 的 `NpcTalkProgressCtrl`，独占对白可变状态与存档。
13. `GameConditionCtrl` 仍是无状态只读条件查询入口，并继续被 WorldUnlock 和 NPC 对话两个真实消费者复用。
14. WT-046A 将 SaveService schema 从 16 升到 17；开发期拒绝 v16，不迁移、不默认补空结构。
15. 不新增 `NpcCtrl`、`NpcRosterCtrl`、`NpcDialogueComp`、DialogueService、DialogueGraph 或通用 UI 跳转框架。
16. NightService 注册 WorldTreeCtrl/WorldUnlockCtrl 时只保持 pending，不得直接调用 `rebuild_from_sources`。
17. 初始区域设施完整登记是 WorldUnlock 首次条件求值的硬前置。
18. WorldUnlock 初始化、初始区域同步和失败回滚构成一个无 `await` 的同步事务。
19. 普通新区域先登记设施再同步解锁；读档准备区域只登记设施，等待恢复重建。
20. WorldUnlockCtrl 不拥有 WorldTreeCtrl 条件源引用，所有 BUILDING_LEVEL 查询统一经过 GameConditionCtrl。

## 3. 已有能力与实现边界

当前项目已经具有：

- `InteractAct.TALK`、`TalkHandler`、`TalkComp`。
- `TalkView` 抽象合同与 Main 唯一 `TalkPanelCtrl`。
- `TwigStewardCtrl` 和枝管家正式场景。
- `TwigStewardView` 的培育服务。
- `NpcInteractionSourceComp` 的 NPC 身份。
- `UiStateService.ModalUi.TALK` 和模态输入消费。
- WT-082 小人管理窗口。
- WT-091 `FacilityRegistryCtrl`。

WT-046A 只扩展上述边界，不重新实现 TALK Router、枝管家、培育、管理窗口或设施注册表。

固定枝管家由正式场景持有。虽然 catalog/dialog 已包含未来种子守数据，A 阶段只做配置校验和索引，不创建种子守实例，也不建立动态名册。

## 4. 目标与非目标

### 4.1 目标

- 让所有合法 TALK 主体从 NPC catalog 取得统一名称。
- 让枝管家使用正式链式配置对白。
- 支持条件切链、链内顺序、一次性链和终点重复。
- 让对白进度跨睡眠即时保存并在读档后静默恢复。
- 保持条件判断只读，不让显示对白产生资源或世界状态副作用。
- 保持培育、管理和对白职责分离。

### 4.2 非目标

- 不实现动态 NPC 回归、住所、名册、日程、移动、离屏模拟或交易。
- 不实现 Quest 接取、交付、剧情布场、选择后果或分支脚本语言。
- 不实现随机对白、每日轮换、好感、送礼、立绘、语音、打字机、自动播放或历史面板。
- 不让配置创建“培育”“管理小人”等运行时服务命令。
- 不新增 TALK 外的头顶闲聊或过场对白消费者。
- 不修改 WT-038 培育事务、WT-082 管理状态或 B1/B2/B3 配置。

## 5. 配置合同

### 5.1 Catalog

```text
id: int
key: string
name: string
desc: string
```

- `id` 是场景身份、dialog 顶层键和存档 npc_id 的根外键。
- `name` 是 TalkPanel 说话者名称的唯一来源。
- A 阶段不消费 catalog 的动态生命周期信息，因为 catalog 不保存该信息。
- 每个 catalog ID 必须通过 WT-089 的规范段映射解析为 `ObjectKind.NPC`。
- `20001` 通过 `20000` 规范段解析，不要求或允许为它新增独立 ids 行。

### 5.2 Dialog

```text
id: npc_id
chains:
  - id: int
    repeat: bool
    conds[]
    dialogs:
      - id: int
        text: string
```

规则：

- dialog 顶层 `id` 必须存在于 catalog，且每个 NPC 最多一条 dialog 记录。
- chains 非空，chain ID 在同一 NPC 内唯一且非负。
- 默认链必须为首项且满足 `id=0`、conds 为空、repeat=true。
- 非默认链 ID 必须为正整数。
- 每条链 dialogs 非空；dialog ID 在同一链内唯一且为正整数；text 非空。
- chains 从低优先级到高优先级排列；多个链可用时最后一项胜出。
- dialogs 从前到后播放；不增加 priority、step、once 或 next_dialog_id。
- 已进入正式存档的 chain/dialog ID 与数组顺序不得改义或复用。

### 5.3 Condition

dialog chain 复用 `GlobalConfig.Condition`：

```text
target_id: int
target_value: int
opt: CompareOp
type: ConditionType
```

A 阶段支持 `BUILDING_LEVEL` 与 `GTE/GT/EQ/LTE/LT`。全部 conds 使用 AND。

- 条件查询必须无副作用，不允许 `CONSUME`。
- QUEST、ACHV、PLAYER_LEVEL、ITEM 等没有正式只读所有者的类型继续拒绝。
- 正常不满足返回 `succeeded=true, satisfied=false`；数据源缺失或重复属于不可判断失败。
- 对话条件不缓存设施等级；每次请求下一句重新查询。

## 6. NPC Config Repo

A 阶段建立一个 NPC Config Repo，只封装 catalog 与 dialog：

```text
npc_id -> catalog record
npc_id -> dialog record
```

职责：

- O(1) 查询 NPC 目录和 dialog。
- 返回 catalog 名称。
- 按配置数组原顺序返回 chains/dialogs。
- 查找 chain/dialog 局部 ID 及其数组位置。
- 执行第 5 节全部静态校验。
- 为 `NpcTalkProgressCtrl` 提供只读配置交叉验证。

不负责：

- 不求值 Condition。
- 不选择当前链或下一句。
- 不保存进度。
- 不创建 NPC、TalkView 或服务。
- 不提前建立 trade/schedule/unlock 运行时索引。

## 7. GameConditionCtrl 与 WorldUnlock

Main 中新增唯一普通节点 `GameConditionCtrl`，不是 Autoload，不保存世界状态。

概念 API：

```gdscript
func evaluate(condition: GlobalConfig.Condition, overrides: Dictionary = {}) -> SystemResult
func evaluate_all(conditions: Array, overrides: Dictionary = {}) -> SystemResult
```

BUILDING_LEVEL 查询链：

```text
GameConditionCtrl
-> FacilityRegistryCtrl.get_unique_facility_by_type(target_id)
-> FacilityComp.level
-> CompareOp(current_or_override, target_value)
```

WorldUnlock 继续拥有永久解锁集合、批次与发布顺序，只把无副作用数值比较委托给 `GameConditionCtrl`。升级预检使用 overrides 提供 prospective level，不写入 FacilityComp 或注册表。

WorldUnlock 保留自己的条件类型和操作符白名单；GameConditionCtrl 支持某种查询不等于所有消费者自动允许该条件。

### 7.1 启动与区域登记顺序

`NightService.register_world_tree()` 与 `register_world_unlock()` 只验证唯一性并保存引用。两个所有者齐备但设施注册表尚未
完成时返回成功并保持 pending，不记录错误、不绑定临时条件源、不执行重建。

RegionHostCtrl 初始区域同步顺序冻结为：

```text
验证 initial_region 与 Spawn
-> FacilityRegistryCtrl.register_region(initial_region)
-> NightService.initialize_world_unlock(initial_region)
-> WorldUnlockCtrl 联合收集、预检、提交 active IDs 和 initial_region 解锁效果
-> NightService 标记 initialized
-> RegionHost 写入区域缓存、活动区、导航/输入绑定并发布 region_registered
```

`NightService.initialize_world_unlock(initial_region) -> SystemResult` 是首次初始化唯一入口：

- 显式调用时要求 WorldTreeCtrl、WorldUnlockCtrl、ConfigDb 和 initial_region 全部有效。
- WorldUnlockCtrl 使用 GameConditionCtrl 查询已经登记的世界树设施。
- WorldUnlockCtrl 必须先完成全部规则收集、initial_region binding 校验和效果预检，再提交 active IDs 与区域效果。
- 任一步失败时 WorldUnlockCtrl 保持调用前 active IDs/区域效果，NightService 保持 pending。
- RegionHost 收到失败后调用 FacilityRegistryCtrl.unregister_region(initial_region)，不写区域缓存、不发 region_registered。
- 成功后重复调用只做同一实例/区域合同验证并幂等成功，不重建、不重复应用、不发布历史反馈。

WorldUnlockCtrl 删除 `bind_world_tree_source/unbind_world_tree_source` 及 `_world_tree_source`。NightService 仍持有世界树用于夜晚升级，
但该引用不得被 GameConditionCtrl 或 WorldUnlock 当作等级回退来源。

普通后续区域顺序为：完成场景/导航/资源预检，登记 FacilityRegistry，调用 `world_unlock_ctrl.sync_region(region)`，最后写入
RegionHost 缓存并发布。同步失败必须先注销该区域设施再释放节点。`initialize_resources=false` 的读档候选区域只登记设施并写入
恢复缓存，不执行普通 sync，也不发布历史解锁反馈。

## 8. NpcTalkProgressCtrl

### 8.1 所有权

Main 中新增唯一、非 Autoload 的 `NpcTalkProgressCtrl`：

```text
npc_id -> talk_count
(npc_id, chain_id) -> last_read_dialog_id
```

它负责：

- 读取当前 NPC/chain 进度。
- 根据 Repo 中的数组顺序定位下一句。
- 判断 `repeat=false` 链是否已经完成。
- 构建无副作用进度提交计划并同步提交。
- 构建保存快照、联合预检恢复计划、静默恢复。

它不负责：

- 不求值 Condition。
- 不操作 TalkPanel 或创建 View。
- 不保存配置文本、数组下标、当前 UI、当前候选链或条件结果。
- 不拥有 NPC 实例或动态名册。

### 8.2 下一句规则

对给定 chain：

1. 没有已读进度时选择 dialogs 首项。
2. last_read_dialog_id 不是末项时，按数组位置选择下一项。
3. 已读到末项且 `repeat=true` 时继续选择末项。
4. 已读到末项且 `repeat=false` 时该链已完成，不再是候选。

`talk_count` 在每次成功显示后加一，包括 repeat 链重复显示末句。它不决定链优先级，也不作为 A 阶段 Condition 类型。

### 8.3 提交可见性

TalkPanel 先取得不可变显示计划，其中包含 npc_id、chain_id、dialog_id、text 和预期旧进度。同步设置 MessageLabel 成功后，立即提交计划：

- 会话、TalkComp、NPC 身份或预期旧进度变化时提交失败且不修改状态。
- 正式调用链不 `await`，显示和提交之间不开放输入或发布领域信号。
- 提交成功后如发布进度信号，监听者只能观察完整的新 `last_read_dialog_id + talk_count`。
- UI 未显示、空文本或提交前目标失效时不推进。

## 9. 对白选择与玩家流程

### 9.1 选择算法

每次请求显示一条新对白：

```text
从 Repo 取得 npc_id 的 dialog
-> 从 chains[0] 到最后一项逐条求值 conds
-> 排除条件不满足和 repeat=false 已完成链
-> 选择最后一个可用链
-> 按该链保存进度选择下一句或 repeat 末句
-> 构建显示/进度提交计划
```

默认链必须始终可用，因此正常配置不会出现无候选链。

### 9.2 打开 TALK

```text
玩家按 E
-> TalkHandler 打开 TALK 模态
-> TalkPanelCtrl 取得 TalkComp 的 npc_id
-> Repo 取得 catalog.name 和 dialog
-> 选择并显示当前下一句
-> 提交对白进度
-> 创建 TwigStewardView 并显示服务菜单
```

打开 TALK 本身会成功显示并结算一条对白。

### 9.3 聊聊

```text
选择“聊聊”
-> TwigStewardView 进入聊天页
-> 请求下一句并结算
-> 聊天页显示“继续”和“返回”
```

- “继续”每次请求并结算一条新对白。
- “返回”只回到服务菜单，不请求对白、不改变 MessageLabel、不推进进度。
- 条件在每次打开和“继续”时重新求值，因此世界状态变化可在下一句切换链。

### 9.4 培育、管理与离开

- “培育”继续进入 WT-038 培育页，所有状态与提交由 TwigNestCtrl 提供。
- “管理小人”先完整预检，然后在同一同步调用链关闭 TALK 并打开 WT-082 管理窗口的 `twiglings` 页。
- “离开”、Esc 和公共关闭按钮沿用 TalkPanelCtrl 正式关闭链。
- TALK 到管理窗口交接不得产生一帧双模态或玩家可移动空档。

## 10. TalkComp、TalkView 与 TalkPanelCtrl

### 10.1 TalkComp

TalkComp 通过显式 `NpcInteractionSourceComp` 引用取得：

```gdscript
npc_source.get_interaction_object_id()
```

TalkComp 保留 `talk_view_scene` 和 `talk_target`，删除 `speaker_name` 导出字段。它不保存第二份 npc_id、catalog 名称、当前 chain 或进度。

### 10.2 TalkView

在现有 `close_requested` 基础上只增加当前真实命令：

```text
next_dialog_requested
twigling_management_requested(source)
```

TwigStewardView 自己管理首页、培育页和聊天页的显示，但不读取 Repo、不选择对白、不修改进度。

### 10.3 TalkPanelCtrl

TalkPanelCtrl 继续拥有：

- TALK 模态生命周期与玩家冻结/恢复。
- TalkView 创建、setup、teardown。
- SpeakerLabel、MessageLabel 和 TalkComp/target 生命周期监听。
- TALK 到 TWIGLING_MANAGEMENT 的明确同步交接。

新增职责：

- 使用 catalog.name 设置 SpeakerLabel。
- 编排条件求值、链选择、MessageLabel 显示和进度提交。
- 响应 `next_dialog_requested`。

若已通过启动校验的正式会话仍无法选择或提交对白：保持或安全关闭 TALK，显示可处理失败信息并记录完整 npc/chain/dialog 诊断；不得硬编码回退文本。

## 11. 输入、生命周期与失败语义

| 输入 | TALK 中行为 |
|---|---|
| E | 消费，无动作 |
| B | 消费，无动作 |
| Esc | 关闭 TALK |
| 鼠标按钮 | 执行当前页面命令 |

TALK 打开期间玩家冻结，但世界、小人和设施加工继续运行。关闭或交接后继续使用 held-interact 抑制，直到 E 物理松开。

生命周期：

- player 失效：清理 TALK，不恢复无效玩家。
- TalkComp、NpcInteractionSourceComp 或 talk_target 失效：安全关闭。
- TwigNestCtrl 在培育页失效：TwigStewardView 请求关闭。
- 会话关闭后所有延迟 UI 请求失效，不得推进进度。
- 当前不支持运行中热重载 NPC 配置；重新启动会话后生效。

## 12. 存档合同

### 12.1 schema 17

WT-046A 将 `SaveService.CURRENT_SCHEMA_VERSION` 从 16 升至 17。开发期继续删档：v16 及更早版本明确拒绝，不迁移、不补默认空数组。

完整 gameplay snapshot 新增严格顶层字段：

```text
talk_progress:
  npcs:
    - npc_id: int
      talk_count: non-negative int
      chains:
        - chain_id: non-negative int
          last_read_dialog_id: positive int
```

### 12.2 SaveService 文件层校验

SaveService 只验证 JSON 结构、基础类型和局部唯一性：

- `talk_progress` 只含 `npcs`。
- 每个 NPC 项只含 `npc_id/talk_count/chains`。
- npc_id 为正整数且数组内唯一；talk_count 为非负整数。
- chain 项只含 `chain_id/last_read_dialog_id`。
- 同一 NPC 内 chain_id 唯一；chain_id 非负；last_read_dialog_id 为正整数。

NPC、chain 和 dialog 是否存在、数组位置与 talk_count 关系等跨配置语义由 `NpcTalkProgressCtrl + MainSaveCtrl` 联合预检。

### 12.3 跨配置不变量

候选存档必须满足：

- npc_id 存在于 catalog 且具有合法 dialog。
- chain_id 存在于该 NPC dialog。
- last_read_dialog_id 存在于该 chain。
- `talk_count=0` 当且仅当 chains 为空。
- `talk_count` 不得小于各已保存链中“最后已读项数组位置 + 1”的总和。

任何未知或不一致引用都严格拒绝候选快照，不静默删除或重置进度。

### 12.4 保存与恢复顺序

```text
ConfigDb 完成 catalog/dialog 校验
-> RegionHost 初始区域先登记设施并完成无反馈 WorldUnlock 初始化
-> 读档所需 visited regions 只登记设施并准备隐藏候选，不执行普通解锁同步
-> MainSaveCtrl 构建全对象恢复计划
-> NpcTalkProgressCtrl 无副作用预检并构建进度计划
-> 全部其他分区预检成功
-> MainSaveCtrl 统一提交
-> 恢复设施和 WorldTree 等正式条件源
-> 恢复 WorldUnlock acknowledged IDs
-> WorldUnlockCtrl.rebuild_from_sources_for_restore() 通过 FacilityRegistry 重建并同步全部已登记区域
-> NpcTalkProgressCtrl 静默恢复
-> Main 完整交付后开放 TALK
```

恢复重建前，所有目标区域的 FacilityRegistry 登记必须完整，世界树等级也必须已经恢复。恢复重建失败时整个候选 Main 释放，
不把半恢复对象交付为可玩会话。不得在恢复期间重新调用普通首次初始化或显示解锁反馈。

恢复期间不发布已读变化、不显示历史对白、不增加 talk_count。当前打开的 TALK、页面、MessageLabel 和候选 chain 不保存。

所有手工构造完整 gameplay snapshot 的 fixture 必须显式增加合法 `talk_progress`，不得放宽严格校验维持旧 fixture。

## 13. 文件边界

### 13.1 新增

```text
scripts/config/repository/npc_config_repo.gd
scripts/config/repository/npc_config_repo.gd.uid
scripts/systems/conditions/game_condition_ctrl.gd
scripts/systems/conditions/game_condition_ctrl.gd.uid
scripts/systems/npcs/npc_talk_progress_ctrl.gd
scripts/systems/npcs/npc_talk_progress_ctrl.gd.uid
tests/integration/npc_dialog_test.gd
tests/integration/npc_dialog_test.gd.uid
tests/integration/npc_dialog_test.tscn
tests/integration/npc_talk_progress_save_test.gd
tests/integration/npc_talk_progress_save_test.gd.uid
tests/integration/npc_talk_progress_save_test.tscn
```

若现有测试组织能在一个专项中完整覆盖 UI 与存档，可合并测试场景，但不得减少第 15 节行为覆盖。

### 13.2 修改

```text
autoload/config_db.gd
autoload/save_service.gd
autoload/night_service.gd
scripts/systems/world_unlock/world_unlock_ctrl.gd
scripts/systems/save/main_save_ctrl.gd
scripts/world/regions/region_host_ctrl.gd
scripts/components/talk_comp.gd
scripts/ui/talk/talk_view.gd
scripts/ui/talk/talk_panel_ctrl.gd
scripts/ui/talk/twig_steward_view.gd
scenes/ui/talk/talk_panel.tscn
scenes/ui/talk/twig_steward_view.tscn
scenes/actors/npcs/twig_steward.tscn
scenes/app/main.tscn
tests/integration/save_service_test.gd
tests/integration/save_restore_test.gd
任何手工构造完整 schema 16 gameplay snapshot 的现有 fixture
```

### 13.3 不修改或新增

- 不修改 Excel、Luban schema、生成 JSON 或 `scripts/config/config.gd`；这些由本次独立 NPC 配置基线先行提交。
- 不修改 TwigNestCtrl、TwiglingRosterCtrl、TwiglingTaskCtrl 或 FacilityRegistryCtrl 的所有权。
- 不新增 NpcCtrl、NpcRosterCtrl、NpcDialogueComp、NpcSaveCtrl、DialogueService、DialogueGraph、UiTransitionService。
- 不实现 trade/schedule/unlock Repo、动态 NPC 场景或 Quest。

## 14. 实施顺序

```text
已授权 NPC 配置基线提交
-> ConfigDb 接入 catalog/dialog Repo 与静态校验
-> GameConditionCtrl 与 WorldUnlock 只读比较复用
-> 修正 NightService pending 注册与 RegionHost 设施先行初始化事务
-> 修正普通区域和读档候选区域的设施登记/解锁同步顺序
-> NpcTalkProgressCtrl 数据对象、计划和单元行为
-> TalkComp 身份/名称去重
-> TalkPanel/TwigStewardView 链式对白 UI
-> TALK 到管理窗口回归
-> schema 17、MainSaveCtrl 联合预检与 fixture
-> 专项与完整 quick
-> final full quality gate
-> 精确暂存、提交、push、delivery
```

## 15. 测试与验收矩阵

### 15.1 配置与身份

- catalog ID/key 唯一，name 非空，ID 解析为 NPC。
- `20000` 和 `20001` 均由 `20000` 规范段解析；不要求 ids 中存在 20001。
- dialog 顶层 NPC、默认链、局部 ID、文本和条件严格校验。
- 场景 `NpcInteractionSourceComp` ID 与 catalog 一致。
- SpeakerLabel 从 catalog.name 取得，场景不保留第二份名称。

### 15.2 条件与 WorldUnlock

- GTE、GT、EQ、LTE、LT 边界正确，多个 conds 使用 AND。
- 正常不满足与不可判断明确区分。
- 唯一设施缺失或重复时失败；GameConditionCtrl 不缓存等级。
- WorldUnlock prospective level、永久状态、反馈顺序和事件驱动无回归。
- NightService 两个所有者先后注册均只保持 pending，设施登记前不求值条件。
- 初始区域设施登记后只初始化/同步一次，第二次调用幂等且不重复反馈。
- 初始 WorldUnlock 初始化失败时 active IDs、区域效果、initialized 与 FacilityRegistry 均回滚。
- 普通后续区域先登记设施再同步；同步失败注销设施且不进入 RegionHost 缓存。
- 读档候选区域不执行普通 sync；设施和世界树恢复后统一无反馈重建。
- 全部 BUILDING_LEVEL 查询均经过 FacilityRegistry，不存在 `_world_tree_source` 回退。

### 15.3 链式对白

- 首次打开显示默认链第一句并提交 count=1。
- “聊聊”与“继续”按数组顺序推进。
- 多个条件链可用时最后一项胜出，ID 数值不影响优先级。
- 条件切换后进入新链；条件失效保留旧链进度；恢复后继续。
- repeat=true 到末尾重复末句并继续增加次数。
- repeat=false 到末尾后退出候选，下一次回到其他可用链。
- 返回菜单不显示新句、不推进。
- UI 显示失败、目标退出和关闭后的请求不推进。

### 15.4 服务与模态

- 培育继续显示实时容量、pending、类型和成本，并只调用 TwigNestCtrl。
- 管理请求关闭 TALK 后打开唯一 TWIGLING_MANAGEMENT，默认 twiglings 页。
- 不出现双模态或玩家可移动空档；source 退出按 WT-082 关闭。
- 离开、Esc、E/B 消费和 held E 抑制无回归。

### 15.5 存档

- schema 17 严格接受合法空/非空 talk_progress。
- v16、缺字段、额外字段、重复 NPC/chain、负数和错误类型拒绝。
- 未知 catalog/chain/dialog ID 与 talk_count 下界不变量拒绝。
- 睡眠即时保存后读档恢复各链 last_read 与 talk_count。
- 恢复不显示对白、不增加次数、不发布历史反馈。
- 恢复后下一次 TALK 从正确链和正确下一句继续。

### 15.6 回归与质量门

- WT-038 培育、WT-082 管理入口、WT-010 WorldUnlock、WT-011 保存恢复通过。
- OPEN、COLLECT、SLEEP、REPAIR、TRAVEL、TALK 输入无回归。
- Godot parse、正式 Main boot、完整 integration 和 Luban 再生一致性通过。
- final full、staged manifest、commit、push 和 delivery 全部通过后才能把 A 标为完成。

## 16. 第二消费者审查

- `GameConditionCtrl` 的两个真实消费者是 WorldUnlock 与 NPC dialog，集中只读比较合理。
- NPC Config Repo 的两个真实 catalog/dialog 消费者是固定枝管家和已配置的未来种子守；A 不需要实例化后者。
- `NpcTalkProgressCtrl` 同时保存默认链和条件链，并需在 NPC 未实例化时保留进度，因此不能把状态留在 TalkComp。
- TalkPanel 与枝管家专属 View 分别拥有公共对白与服务页面，避免复制 MessageLabel。
- 任务布告栏与枝管家是 WT-082 管理窗口的两个正式入口，继续复用同一窗口。

当前没有第二种 TALK 外对白消费者，不新增 NpcDialogueComp 或通用对话运行器。

## 17. 决定来源

| 冻结结论 | 决定来源 |
|---|---|
| catalog/dialog 结构、链顺序、repeat、进度保存 | WT-046 统一配置合同 v1.1 与用户确认 |
| 文本成功显示立即推进 last_read 与 talk_count | WT-046 统一配置合同 v1.1 |
| 打开 TALK 结算一条；聊天页继续/返回行为 | 当前后继设计对现有枝管家 UI 的技术收敛 |
| catalog.name 是唯一说话者名称 | WT-046 统一配置合同 v1.1 |
| Main 唯一 NpcTalkProgressCtrl 与 schema 17 | WT-046 统一配置合同 v1.1、WT-011 |
| GameConditionCtrl 与 WorldUnlock 复用 | WT-046A v1.0 已冻结合同 |
| FacilityRegistry 先于 WorldUnlock 首次求值；NightService pending；失败回滚 | focused quick 运行时证据与 v1.2 技术修订 |
| 删除 WorldUnlock 的 WorldTreeCtrl 条件源回退 | WT-091 单一设施身份索引与 v1.1 单一数据源合同 |
| 培育与管理入口行为 | WT-038、WT-082 及 WT-046A v1.0 |
| 不实现 B1/B2/B3、Quest 和 TALK 外对白 | WT-046 分阶段边界 |

## 18. 冻结声明

WT-046A《NPC 对话与服务设计》v1.2 已冻结，待确认问题为 0。

本轮只实现 catalog/dialog、链式 TALK、NpcTalkProgressCtrl、GameConditionCtrl、设施先行的 WorldUnlock 启动事务、枝管家服务回归和 schema 17 严格存档。动态 NPC 回归、日程、交易和 Quest 继续留给 B1/B2/B3 与 WT-047，不得提前实现。
