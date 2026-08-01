# NPC 导航、路线与日程设计

## 1. 文档状态

| 项目 | 内容 |
|---|---|
| 事项编号 | WT-046B2 |
| 设计状态 | 已冻结 |
| 文档版本 | 1.1 |
| 更新日期 | 2026-08-01 |
| 冻结日期 | 2026-07-30 |
| 待确认问题 | 0 |
| 实现状态 | 已完成（schema 19；full 86/86；evidence 20260801-080204-6580） |
| 实施门 | WT-046B1 已完成；另需 WT-039、WT-042、WT-043 已完成，并通过生成配置与正式场景门 |
| 后继事项 | WT-046B3、WT-047 |
| Godot 版本 | 4.7 stable |

本文是 WT-046B2“NPC 导航、路线与日程”的唯一权威设计。它让已经由
[WT-046B1](NPC回归与名册设计.md) 持有唯一实例的动态 NPC 按可复用日程计划移动，在当前区域运行真实物理，
在非当前区域低频推进，并向 [WT-046B3](NPC交易与服务事务设计.md) 和 WT-047 提供服务占用与剧情布场合同。

本文不修改固定枝管家、NPC 回归条件、交易库存或玩家背包事务。早期
[自主设计草案](../未来30项功能自主设计草案.md#33-wt-046-npc-回归对话与服务) 只保留目标背景，不再作为实现依据。

本文只规定配置需要表达的业务语义，不规定工作簿、sheet、Luban Bean、生成类型、字段排列或平衡数值。
用户负责配置落地和生成；设计与编程任务不得代填、重排或硬编码替代配置。

### 1.1 v1.1 修订关系

版本 1.1 替代 2026-07-27 的版本 1.0：

1. 日程结构改为 `schedule_plan(id, conds, entries) + schedule(id=npc_id, plans[])`，删除旧的每 NPC 条目与 `overrides` 描述。
2. 第一 plan 必须无条件；后续 plan 按数组顺序求值，最后一个满足全部条件的 plan 胜出。
3. 条件允许暂时失效；失效或再次满足时重新派生当前计划，不要求永久单调。
4. 移动速度统一读取 `npc_tbnpcsetting` 的 `id=default` 记录，不再为每个 NPC 保存速度。
5. 剧情瞬移退出 schedule；B2 提供原子布场、替换和释放 API，WT-047 stage 独占布场意图与持久化。
6. 冻结 `seed_keeper_home`、`market_stall_01`、`forage_clearing` 三个正式 Spawn ID 及导航可达合同。

未被修订的 v1.0 结论继续保留：真实位姿单一来源、正式 A* 与 Travel 链复用、active/inactive 共用同一位姿、
移动中可交互、服务占用原子转交、只保存真实位姿，以及不建立通用 Actor 模拟框架。

## 2. 冻结结论

1. WT-046B2 的实施硬门是 WT-046B1 已完成。B2 不得绕过 `NpcRosterCtrl` 自行创建、回收或复制动态 NPC。
2. Main 中新增唯一、非 Autoload 的 `NpcScheduleCtrl`，独占当前计划和条目、等待原因、服务占用、剧情布场占用、离屏推进与位姿存档编排。
3. 动态 NPC 根节点使用 `NpcActorCtrl` 独占真实位置、朝向、移动意图和碰撞提交；每个动态 NPC 场景使用一个 `NpcNavCtrl` 执行本地 A* 和正式区域旅行。
4. `NpcNavCtrl` 复用 `RegionNavigationCtrl`、`RegionHostCtrl`、TravelPoint 和 TravelComp，不继承 `TwiglingNavCtrl`，也不进入 `TwiglingTaskCtrl`。
5. `schedule.plans[0]` 必须引用无条件基础计划；后续计划必须带条件，按数组顺序求值，最后匹配者胜出。
6. 条件可以暂时失效。时间或条件变化时只重算当前计划和条目；NPC 从真实位置前往新目标，不瞬移、不补走旧目标、不回放错过停留。
7. `schedule_plan.entries` 只表达 `time + region_id + spawn_id`；不存在 entry ID、结束时间、路线、`overrides` 或脚本行为。
8. 唯一速度来源是 `npc_tbnpcsetting/default.move_speed`。速度是可调平衡值，不保存到 NPC、计划、场景或存档。
9. 玩家可以在 NPC 站立或移动时打开 TALK。成功取得服务占用后 NPC 立即停止；面板关闭后若仍在布场则保持剧情位置，否则从真实位置恢复最新日程。
10. 服务 owner 只允许当前 owner 释放或原子转交。B3 的 TALK -> TRADE -> TALK 不经过无 owner 中间状态。
11. 剧情布场是与服务占用正交的临时控制。布场期间 NPC 保持在剧情位置；释放后从剧情位置走向最新日程目标，不回弹旧锚点。
12. WT-047 stage 独占 `npc_id + region_id + spawn_id` 布场意图和任务状态；B2 不建立 quest/staging 配置表，不把剧情位置写成 schedule 或 unlock。
13. 跨区域移动必须走正式 TravelPoint 与 `InteractionService -> TravelHandler -> TravelComp -> RegionHostCtrl`，不得直接改区域。
14. 日程不主动加载尚未访问的区域。目标区域、路线或 Marker 暂不可用时原地静默等待，恢复后重试；不弹 HUD、不改用默认点。
15. 当前区域运行真实物理；非当前区域按 NPC ID 顺序使用 `0.5` 秒固定步沿同一正式网格推进，不运行隐藏物理和动画。
16. B2 只保存已实例化动态 NPC 的真实区域、位置和朝向。计划、条目、路径、区域路线、等待原因、固定步累加器和 owner 均不保存。
17. 睡眠跳跃只重选次日目标，不瞬移或补算整夜路程；退出游戏期间不推进 NPC。
18. 固定枝管家继续没有动态日程、导航、剧情布场、服务占用存档或个人位置存档。
19. 不新增通用 Actor 模拟服务、通用任务基类、日程脚本语言、服务注册表或 NPC 管理 UI。

## 3. 当前真实基线

| 证据 | 只读事实 |
|---|---|
| `docs/planning/事项总表.md` WT-046 行 | WT-046A、WT-046B1 已完成；B2 位于 B1 与 B3 之间，另需 WT-039、WT-042、WT-043。 |
| `docs/design/features/NPC统一配置合同设计.md` v1.1 | 已冻结可复用 schedule_plan + schedule、最后匹配计划胜出、临时条件可失效、剧情布场不进入日程。 |
| `data/json/npc_tbscheduleplan.json` | 已生成 `seed_keeper_normal`，条目引用三个正式 Spawn ID。 |
| `data/json/npc_tbschedule.json` | 已生成 `id=20001 -> plans=[seed_keeper_normal]`。 |
| `data/json/npc_tbnpcsetting.json` | 已生成 `id=default, move_speed=80`；数值 80 只是当前平衡值。 |
| `scripts/config/config.gd` | 已生成 `NpcNpcSetting`、`NpcSchedule`、`NpcSchedulePlan` 与 `ScheduleEntries`。 |
| `scripts/config/repository/npc_config_repo.gd` | 当前只封装 catalog/dialog/unlock；B2 扩展现有 Repo，不另建日程 Repo。 |
| `scripts/systems/npcs/npc_roster_ctrl.gd` | B1 已提供永久回归集合、唯一实例、`npc_instance_ready` 与区域同步。 |
| `autoload/game_clock_service.gd` | WT-043 已落地 `time_changed(day, hour, minute)`、显示分钟、睡眠跳转与静默恢复。 |
| `scripts/world/regions/region_ctrl.gd` | `SpawnPoints` 的直接 Marker2D 按节点名 `to_snake_case()` 建立稳定 Spawn ID。 |
| `scripts/world/navigation/region_navigation_ctrl.gd` | 已提供可走格、`build_path()`、`can_use_spawn_position()` 和 `validate_region_targets()`。 |
| `scripts/world/regions/region_host_ctrl.gd` | 已提供稳定多段路线、RegionActor 正式旅行、路线变化与回滚。 |
| `scenes/world/root_surface/root_surface_formal.tscn` | `SeedKeeperHome` 已存在；`MarketStall01` 尚未落地。 |
| `scenes/world/back_mountain/back_mountain.tscn` | `ForageClearing` 尚未落地；区域已有往返地表的 RegionActor Travel 链。 |
| `autoload/save_service.gd` | 当前真实存档版本是 schema 18；B2 实施时必须重新读取后再加一。 |

当前不需要用户重新制作 schedule 或 setting 配置。B2 的场景门尚未关闭：实现任务必须新增并验证
`market_stall_01` 与 `forage_clearing`，并复核现有 `seed_keeper_home` 的导航可达性。

## 4. 目标与非目标

### 4.1 目标

- 让种子守和后续动态 NPC 在一天中沿明确路线前往配置地点，形成可观察但不繁重的生活节奏。
- 保证当前区域、非当前区域、跨区域、区域重新激活、睡眠和读档使用同一份真实位姿。
- 在导航阻挡、入口关闭、目标区域未访问或服务占用时保持可恢复，不穿墙、不复制 NPC、不丢失交互 owner。
- 为 TALK、B3 交易和 WT-047 任务面板提供一个最小、严格的服务占用事务。
- 为 WT-047 提供多 NPC 原子布场、替换和释放能力，但不拥有 Quest stage。
- 让可复用计划决定条件与每日锚点，让全局 setting 决定速度，运行时只选择、执行和验证。

### 4.2 非目标

- 不实现好感度、送礼、情绪、需求、睡眠动画、住宅分配、约会、节庆或星期日程。
- 不在 B2 新增天气、任务等条件类型；只消费 `GameConditionCtrl` 已正式支持的可保存状态，不实现随机权重、巡逻半径、行为树或脚本化行为。
- 不实现玩家编辑 NPC 路线、查看全局 NPC 地图、召回 NPC 或远程打开服务。
- 不让日程决定交易条目、库存、价格、任务可用性或服务按钮；各 Repo 仍是这些能力的真相。
- 不关闭移动中 NPC 的 TALK，也不把“到达工作地点”作为 B3 交易入口的隐藏条件。
- 不让固定枝管家进入动态日程或位置存档。
- 不保存运行时路径、区域路线、当前日程条目、目标节点、服务 owner 或面板状态。
- 不把剧情位置、布场 owner 或 Quest stage 保存进 B2 日程分区。
- 不模拟退出游戏后的时间，不为睡眠跳跃建立 NPC 瞬移或整夜寻路结算。
- 不修改用户工作簿、Luban schema、生成代码或 JSON。

## 5. 玩家流程

### 5.1 回归后开始日程

```text
NpcRosterCtrl 完成回归并发布 npc_instance_ready
-> NpcScheduleCtrl 绑定唯一动态实例
-> 读取 GameClockService 当前显示时间
-> 按 schedule.plans 顺序选择最后匹配计划
-> 在该计划中选择当前时间对应的最后条目
-> 目标已注册且可达时开始移动；否则记录等待原因
```

实时回归仍由 B1 显示一次到达反馈。B2 不新增第二条反馈，也不要求 NPC 在到达锚点停留到次日。

### 5.2 时间与条件切换

时间越过下一条目的开始点，或正式条件完成一次可恢复状态提交后：

- 重新选择最后匹配计划及其当前条目；条件允许 false -> true -> false 往返变化。
- 服务和布场均未占用时，取消旧导航命令并从当前真实位置规划新目标。
- 已经处于同一目标 Spawn 的合法到达范围时，只调整到配置朝向并保持站立。
- 仍在前往旧目标时不补走旧路线，也不瞬移到新目标。
- 一次时间变化跨过多条记录时只选择最终当前条目，不回放已错过的中间停留。

### 5.3 与移动中的 NPC 交互

```text
玩家触发 TALK
-> TalkHandler 联合预检 NPC、交互上下文、服务 owner 和 UiState
-> 以稳定 TALK owner 令牌提交服务占用与 TALK 模态
-> 清除移动意图并暂停当前导航
-> 打开 TALK
```

如果另一个 owner 已占用、NPC 已失效或不是动态名册实例，动态服务占用预检失败；固定枝管家继续走 WT-046A 原合同。

面板最终关闭时：

```text
Talk/Trade 完成自身清理
-> 当前 owner 释放服务占用
-> 若仍有 staging owner，保持剧情位置
-> 否则重新读取时间与条件，从当前真实位置恢复最新 plan/entry
```

玩家在面板中停留期间时钟继续推进。释放后不恢复打开面板前已经过期的目标，也不提前释放剧情布场。

### 5.4 受阻和晚到

- 本地区域无路、TravelPassage 暂时不可用、RegionHost 正忙或目标区域未注册时，NPC 留在当前合法位置。
- 普通等待不刷 HUD、不重复记录警告；配置/场景合同损坏才写结构化技术日志。
- `grid_changed`、`region_routes_changed`、`region_registered`、服务释放或日程目标变化后事件驱动重试。
- NPC 晚到不会跳过碰撞、导航或正式旅行授权，也不会让服务永久失效。

### 5.5 睡眠、保存与读档

- 02:00 睡眠过渡期间不继续普通逐帧或固定步推进。
- WT-043 提交到次日 06:00 后，B2 只把目标切换为 06:00 条目；NPC 从睡前保存的真实位置继续移动。
- 读档静默恢复位姿，再按已恢复时钟、条件与未来 Quest stage 重建 plan/entry、布场和路线；不显示普通反馈。
- 游戏关闭期间没有离线移动。

### 5.6 剧情布场与释放

```text
WT-047 Quest stage 准备 npc_id + region_id + spawn_id 意图
-> B2 联合预检全部 NPC、正式区域、Marker、可用位置与控制权
-> WT-047 协调淡出
-> B2 原子停止、重挂并放置全部目标 NPC
-> WT-047 淡入并继续剧情
```

任一预检失败时不移动任何 NPC，也不留下部分控制权。剧情结束后 B2 原子释放该 stage 的完整布场集合，
NPC 从剧情结束时的真实位置前往最新日程目标，不回到布场前位置，也不瞬移到日程 Marker。

## 6. 配置语义

### 6.1 结构与唯一来源

```text
schedule_plan:
  id: string
  conds[]
  entries:
    - time: string
      region_id: string
      spawn_id: string

schedule:
  id: npc_id
  plans: Array[string]

npc_setting:
  id: default
  move_speed: positive float
```

- `schedule.id` 是 NPC catalog 根外键；`schedule_plan.id` 是全局稳定英文键，可被多个 NPC 复用。
- `schedule.plans` 非空且不重复；第一项 plan 必须 `conds=[]`，后续 plan 的 `conds` 必须非空。
- 每个 plan 的条件全部使用 AND；多个 plan 同时满足时数组最后一项胜出。
- 日程能力只由合法 `schedule.plans` 派生；固定枝管家不因 setting 存在而进入动态日程。
- 禁止 `overrides`、per-NPC entries、per-NPC speed、route、priority、entry ID、`end_time` 和脚本回调字段。

### 6.2 条件求值与刷新

- 条件只通过现有 `GameConditionCtrl.evaluate_all()` 无副作用求值；B2 不建立第二套解释器。
- 只允许实现时 GameConditionCtrl 已正式支持、可保存、可恢复的条件类型；未知条件使配置门失败。
- `NpcConfigRepo` 建立 `(condition_type, target_id) -> affected npc_ids` 只读反向索引。
- 正式状态所有者在自身事务中显式请求 B2 建立受影响计划，并在状态提交后提交 B2 计划。当前 BUILDING_LEVEL 路径接入 NightService；未来 WT-047 为自己新增的临时任务状态做同样集成。
- 不逐帧扫描全部 plan，不新增全局条件事件总线，也不假设条件只能从 false 变为 true。
- 条件不可判断是合同错误；条件正常不满足仍是成功结果，并继续选择其他 plan。

### 6.3 条目时间与速度

- `time` 允许 `H:mm` 或 `HH:mm`，范围是 06:00..23:59 与 00:00..01:59；分钟必须两位。
- Repo 加载时解析一次为从 06:00 起经过的玩法分钟；每个 plan 第一条必须为 06:00，entries 严格升序且时间不重复。
- 一条 entry 持续到下一条开始；最后一条持续到 02:00。当前 entry 是开始时间不晚于当前玩法分钟的最后一条。
- `NpcConfigRepo` 只读取 `npc_tbnpcsetting` 中 `id=default` 的有限正数 `move_speed`。
- `NpcActorCtrl.get_move_speed()` 查询已验证的全局值，不在 actor、schedule、plan 或存档保存副本。
- 当前生成值 80 可以调平，不构成冻结玩法常量。

### 6.4 跨资源校验

启动配置校验必须验证 schedule NPC 存在于 catalog 和动态名册合同，所有 plan 引用存在，第一 plan 无条件，
后续 plan 有条件，条件受支持，时间合法，以及 `default.move_speed` 有限且大于零。运行时不得跳过坏记录或降级到硬编码计划。

### 6.5 正式 Marker 与导航可达合同

| region_id | 稳定 Spawn ID | Marker2D 节点名 | 当前基线 | 语义 |
|---|---|---|---|---|
| `root_surface` | `seed_keeper_home` | `SeedKeeperHome` | 已存在 | 06:00、22:00 家中锚点和 B1 首次回归点 |
| `root_surface` | `market_stall_01` | `MarketStall01` | 待 B2 实施新增 | 16:00 市集锚点，不决定交易入口或库存 |
| `back_mountain` | `forage_clearing` | `ForageClearing` | 待 B2 实施新增 | 09:00 采集空地锚点，不成为资源点或 WorkPoint |

三者必须是对应正式区域 `SpawnPoints` 的直接 `Marker2D` 子节点，使 `RegionCtrl.to_snake_case()` 恰好得到表中 ID。
不得放入分组节点、改用 NodePath、默认 Spawn 或硬编码坐标。

正式场景门必须验证：

1. 每个 ID 唯一存在，位置与旋转有限，`RegionNavigationCtrl.validate_region_targets()` 通过。
2. 使用种子守真实 RegionActor 规格，以下完整日程链在无动态临时阻挡的正式基线中可达：

```text
seed_keeper_home
-> root_surface 北侧 RegionActor TravelPoint
-> back_mountain/from_root_surface
-> forage_clearing
-> back_mountain 南侧 RegionActor TravelPoint
-> root_surface/from_back_mountain
-> market_stall_01
-> seed_keeper_home
```

3. 两个 TravelComp 保持 `allow_region_actors=true`，到达点附近存在正式可用位置。
4. 运行时动态阻挡属于可恢复等待；正式基线本身不可达属于场景合同失败。

任一 Marker 缺失或基线不可达时，不得使用 B1 到达点、区域默认点、玩家位置或直线移动兜底。

## 7. 所有权与公共合同

### 7.1 状态所有者

| 对象 | 负责 | 不负责 |
|---|---|---|
| `NpcConfigRepo` | setting、schedule、plan 查询，时间解析，正反向索引和跨配置校验 | 条件真相、当前计划、位置 |
| `GameConditionCtrl` | 正式条件无副作用求值 | 条件状态、计划选择、NPC 控制 |
| `NpcRosterCtrl` | 已回归集合、唯一动态实例和 `npc_id -> actor` 查询 | 位姿、日程、导航、服务占用 |
| `NpcScheduleCtrl` | 当前计划/条目、等待、离屏编排、服务 owner、布场 owner、位姿快照 | A* 细节、区域重挂、任务状态 |
| `NpcActorCtrl` | 真实 position、facing、velocity、移动意图、碰撞和 inactive 位姿提交 | 选择目标、区域路线、UI owner |
| `NpcNavCtrl` | 本地 A* 路径、revision 重算、active/inactive 跟随、TravelPoint 到达和正式旅行提交 | 选择日程、直接改区域、服务规则 |
| `GameClockService` | 日期、显示时间、日段、时间变化和静默恢复 | NPC 日程选择、位置或服务占用 |
| `RegionNavigationCtrl` | 区域网格、路径、阻挡、可走性和 revision | NPC 日程和跨区域目标 |
| `RegionHostCtrl` | 区域目录、多段路线、TravelPassage 索引和 RegionActor 旅行事务 | NPC 速度、日程或服务 owner |
| TALK/TRADE/Quest 面板 | 当前服务 owner 身份和自身 UI 清理 | NPC 日程、路径和位置存档 |
| 未来 `QuestCtrl` | Quest stage、布场意图及其持久化 | 移动提交、日程配置、NPC 永久位置 |
| `MainSaveCtrl` | 聚合 `npcs` 与 `npc_schedule` 分区，交叉校验和恢复顺序 | 选择日程或移动 NPC |

不变量：

```text
NpcScheduleCtrl 决定“现在应该去哪里、谁暂时控制日程”
NpcNavCtrl 决定“沿哪条正式路径前进”
NpcActorCtrl 提交“真实位姿变成什么”
RegionHostCtrl 提交“真实区域归属变成什么”
QuestCtrl 决定“当前 stage 是否仍要求剧情布场”
```

### 7.2 NpcScheduleCtrl 概念 API

```gdscript
signal npc_schedule_changed(npc_id: int, plan_id: StringName, entry_index: int)
signal npc_wait_reason_changed(npc_id: int, reason: StringName)
signal npc_service_owner_changed(npc_id: int, owner: StringName)
signal npc_staging_owner_changed(npc_id: int, owner: StringName)

func get_current_plan_id(npc_id: int) -> StringName
func get_current_entry_index(npc_id: int) -> int
func get_wait_reason(npc_id: int) -> StringName
func refresh_from_clock(emit_signals: bool) -> SystemResult
func build_condition_change_plan(condition_type: int, target_id: int, prospective_value: int) -> SystemResult
func commit_condition_change_plan(plan: Dictionary) -> SystemResult

func is_service_owned_by(npc_id: int, owner: StringName) -> bool
func can_acquire_service(npc_id: int, owner: StringName) -> SystemResult
func try_acquire_service(npc_id: int, owner: StringName) -> SystemResult
func can_transfer_service(npc_id: int, expected_owner: StringName, new_owner: StringName) -> SystemResult
func try_transfer_service(npc_id: int, expected_owner: StringName, new_owner: StringName) -> SystemResult
func can_release_service(npc_id: int, owner: StringName) -> SystemResult
func release_service(npc_id: int, owner: StringName) -> SystemResult

func can_apply_staging(owner: StringName, targets: Array[NpcStagingTarget]) -> SystemResult
func try_apply_staging(owner: StringName, targets: Array[NpcStagingTarget]) -> SystemResult
func can_release_staging(owner: StringName) -> SystemResult
func try_release_staging(owner: StringName) -> SystemResult
func is_staging_owned_by(npc_id: int, owner: StringName) -> bool

func get_save_data() -> Dictionary
func can_load_save_data(data: Dictionary, returned_data: Dictionary, session_data: Dictionary) -> SystemResult
func load_save_data(data: Dictionary) -> SystemResult
```

规则：

- `NpcStagingTarget` 是 B2 与未来 QuestCtrl 之间的最小只读值对象，只包含 `npc_id`、`region_id`、`spawn_id`；不包含 Quest 规则、对白或脚本回调。
- 查询只返回稳定 ID、索引、原因或布尔值，不把内部可变 Dictionary 暴露给 UI。
- owner 是 `TALK`、`TRADE` 和未来 `QUEST` 等稳定运行时令牌，不是 Node 引用，也不进入存档。
- 重复同 owner 取得服务为成功 no-op；不同 owner 竞争失败。
- `try_transfer_service()` 同步完成预检和 owner 替换，只发送一次最终信号。
- `release_service()` 只有当前 owner 可成功；若仍有 staging owner 则保持剧情位置，否则恢复最新日程。
- `refresh_from_clock(false)` 用于新游戏初始化和读档，不发送普通玩法信号。
- `NpcActorCtrl` 保存由 Main 绑定的 `NpcScheduleCtrl` 运行时引用，使全局 `TalkHandler` 可通过
  `InteractionCtx.source_comp -> NpcActorCtrl` 查询服务合同；不得把日程控制器注册为 Autoload。

### 7.3 NpcActorCtrl 与 NpcNavCtrl 概念 API

```gdscript
# NpcActorCtrl
func get_move_speed() -> float
func set_move_intent(direction: Vector2) -> SystemResult
func clear_move_intent() -> void
func try_commit_inactive_pose(position_value: Vector2, facing: Vector2) -> SystemResult

# NpcNavCtrl
func try_navigate_to(target: Node2D) -> SystemResult
func try_travel_via(passage: InteractableComp) -> SystemResult
func cancel_navigation(reason: StringName) -> void
func advance_inactive_step(step_seconds: float) -> SystemResult
func is_navigating() -> bool
```

`NpcNavCtrl` 可以沿用 Twigling 导航中已经验证的信号和稳定失败原因概念，但不得继承 Twigling 类、复制任务阶段或暴露 Dictionary 状态机给配置。

## 8. 日程与导航状态机

### 8.1 最小状态

`NpcScheduleCtrl` 只需要以下派生状态：

```text
UNBOUND            已回归但实例尚未出现
AT_TARGET          已处于当前条目目标
MOVING             正在执行本地或跨区域移动
WAITING            当前路线、区域或目标暂不可用
IN_SERVICE         被 TALK/TRADE/Quest owner 占用
STAGED             被 Quest stage 布场 owner 控制
```

服务与布场可以正交叠加：布场 NPC 打开服务后，服务释放仍回到 `STAGED`。这些状态不进入 B2 存档，
服务释放、布场释放、读档和实例重建都从当前配置、时钟、owner 与真实位姿重新计算。

### 8.2 本地移动

- `NpcNavCtrl` 使用当前 `RegionNavigationCtrl.build_path(actor, target)`。
- active NPC 只接收有限方向移动意图，`NpcActorCtrl` 在物理帧通过 `move_and_slide()` 提交碰撞结果。
- inactive NPC 由 `NpcScheduleCtrl` 按 NPC ID 升序分配固定步；Nav 沿 A* 折线计算候选位姿，Actor 验证后提交。
- 网格 revision 变化后从真实位置重算。无路时进入 `LOCAL_ROUTE_BLOCKED`，不直线插值穿过 blocker。
- 到达目标后使用 Spawn 朝向；目标位置发生合同外移动时重新查询，不追随任意移动节点。

### 8.3 跨区域移动

```text
NpcScheduleCtrl 查询目标 region
-> RegionHostCtrl.get_region_actor_route()
-> NpcNavCtrl 前往当前路段 TravelPoint
-> 到达后重新执行 InteractableComp 正式预检
-> TravelComp.request_travel(actor)
-> RegionHostCtrl 同步提交重挂、到达位置和高精度状态
-> NpcNavCtrl 清除旧路径并继续下一路段
```

- 区域路线是运行时计划，不是旅行授权。
- 同跳数选择、入口排序、到达位置、事务锁和回滚完全复用 WT-042/RegionHost，不在 NPC 领域复制。
- 目标区域未注册时使用 `TARGET_REGION_UNREGISTERED` 等待；B2 不调用私有区域准备接口。
- 入口中途失效时 actor 留在源区域，当前条目不丢失，等待路线变化重试。
- 一次固定步的剩余距离不跨过服务获取、条目切换或旅行提交等领域边界。

### 8.4 Active 与 inactive 交接

- RegionHost 切换活动区域时先让 RegionActor 匹配目标区域高精度状态，再恢复对应推进方式。
- active -> inactive 清除物理移动意图并保留真实位姿；下一固定步从当前路径 revision 重算。
- inactive -> active 停止固定步，恢复碰撞和画面，从真实位置建立 active 路径。
- 同一帧不能同时运行 active 物理移动和 inactive 位姿提交。
- 多个 inactive NPC 按 `npc_id` 数值升序推进；每次提交后后续 NPC 重新观察占用，不基于旧快照穿到同一格。

## 9. 服务占用事务

### 9.1 取得

取得服务必须预检：

- `npc_id` 已回归且唯一 actor 有效。
- actor 当前属于已注册 active 区域，玩家通过正式交互上下文接近该实例。
- owner 是当前已实现服务对应的非空稳定令牌，且与准备提交的 `UiStateService.ModalUi` 一致。
- 当前没有其他 owner，或 owner 与请求者相同。

`TalkHandler` 的 `can_execute()` 同时调用 TALK 原有预检和动态 NPC 的 `can_acquire_service()`；固定枝管家跳过后者。
提交由服务所有者与 `UiStateService` 的明确集成事务协调：

```text
再次验证当前 owner 为空且 UiState 为 NONE
-> 取消临时导航并清除移动意图
-> 写入 TALK owner
-> 提交 UiState NONE -> TALK
-> 两边都已是最终状态后发布通知和打开请求
```

预检失败不停止 NPC，也不打开半完成面板。提交区内发生不可能失败时，Debug 断言；Release 在尚未发布通知前
恢复 owner、导航目标和 UiState，不得留下“面板已开但无 owner”或“有 owner 但无面板”的状态。

### 9.2 原子转交

TALK -> TRADE 或 TRADE -> TALK 必须同时满足：

- `expected_owner` 正是当前稳定令牌，`new_owner` 是目标模态对应的稳定令牌。
- 目标 UI 上下文已预检。
- UiStateService 的当前模态和预期模态匹配。

服务 owner 从旧令牌直接变为新令牌。UI 模态切换和 owner 转交位于同一个同步提交链；任一步预检失败都保留旧 owner 和旧面板。

### 9.3 释放与失效

- 只有当前 owner 可以正常释放；错误 owner 返回失败且不改变状态。
- 面板意外退出使 UiState 离开对应模态时，清理对应 owner，记录结构化技术日志，并恢复 staging 或最新日程。
- NPC 实例先失效时清空该 NPC 的 owner，不尝试恢复导航；现有 TALK/TRADE 目标失效流程负责关闭 UI。
- Main 候选释放和 `UiStateService.reset_session_state()` 静默清理全部 owner，不发送普通玩法信号。
- 服务 owner、打开面板和玩家冻结状态不保存。

### 9.4 剧情布场预检

`can_apply_staging()` 必须一次性验证全部目标：

- owner 非空且是 QuestCtrl 提供的稳定 stage 运行时键；B2 不解析其业务含义。
- `npc_id` 唯一、已永久回归、唯一 actor 有效，且当前没有不同 staging owner。
- 当前没有 TALK/TRADE 等服务提交区，也没有 RegionHost 旅行锁。
- 目标区域已注册，目标 Marker 唯一存在、位于可走格，并能为本批次稳定预留不冲突的到达位置。
- 目标不引用区域默认点、玩家位置、资源槽、WorkPoint 或硬编码坐标。

任一预检失败时不停止、不移动、不重挂任何 NPC，也不取得部分 owner。

### 9.5 布场提交、替换与回滚

```text
按 npc_id 升序记录全部源区域、父节点、位姿、导航与 owner 快照
-> 清除全部目标 NPC 的导航和移动意图
-> 原子写入或替换同一 staging owner
-> 按预检结果重挂并放置全部 NPC
-> 全部成为最终状态后发布 owner 与位姿通知
```

- 同 owner、同 targets 重复应用为成功 no-op。
- 同 owner 提交新 targets 表示原子替换本 stage 布局；未继续出现的旧目标同时释放并恢复最新日程。
- 不同 owner 不能抢占同一 NPC。
- 提交区发生不可能失败时，在发布通知前回滚全部 NPC 的区域、父节点、位姿、导航和 owner，不得留下部分布场。
- B2 不负责淡入淡出、镜头、对白或 cutscene 播放；WT-047 在 B2 预检成功后协调画面过渡并调用提交。

### 9.6 布场释放

- `try_release_staging(owner)` 只释放该 owner 当前控制的完整集合，错误 owner 失败且不改变状态。
- 释放前验证全部 actor 仍有效；提交时一次性清空 owner，再按当前时间和条件派生各自日程。
- NPC 从剧情结束时的真实位置正常寻路，不回到布场前位置，也不瞬移到日程 Marker。
- 路线暂不可用时进入普通 WAITING；释放本身仍成功，不把 NPC 永久留在 staging。

## 10. 生命周期与失败语义

### 10.1 新游戏和实例绑定

- `NpcScheduleCtrl` 位于 Main，晚于配置和区域基础对象就绪，早于玩家可交互状态开始推进。
- B1 的 `npc_instance_ready` 是唯一实例绑定入口；重复同 actor 绑定成功 no-op，另一 actor 使用同 `npc_id` 属于合同错误。
- 已回归但区域未实例化的 NPC 保持 `UNBOUND`，不创建逻辑坐标副本。
- actor 出现后从 B1 到达位姿或 B2 已恢复位姿开始当前日程。

### 10.2 时间、条件与重入

- 只消费 GameClockService 已提交的最终时间，不直接写时钟，也不逐帧轮询配置。
- 同一分钟重复时间通知和重复 `refresh_from_clock()` 为成功 no-op。
- 时间信号回调期间以 NPC ID 升序更新；监听者只能观察全部内部目标更新后的最终状态。
- 条件状态所有者只通过依赖索引重算受影响 NPC；正常不满足可再次满足，不删除历史配置或运行时身份。
- 正在服务或布场时只更新派生计划与条目，不启动移动；最终 owner 释放时使用最新目标。

### 10.3 失败表

| 失败 | 行为 |
|---|---|
| 日程、NPC、区域或 Spawn 配置无效 | 启动/正式场景合同失败，不进入玩法。 |
| 已回归 NPC 实例尚未出现 | `UNBOUND`，等待 B1 `npc_instance_ready`。 |
| plan 条件不可判断 | 配置或状态所有者合同失败，不静默改用基础 plan。 |
| plan 条件正常不满足 | 继续求值，最终选择数组中最后一个满足 plan。 |
| 目标区域尚未注册 | `TARGET_REGION_UNREGISTERED`，不主动加载。 |
| 本地 A* 无路或目标格被占 | 原地等待 `LOCAL_ROUTE_BLOCKED`。 |
| 跨区域无完整路线 | 原地等待 `REGION_ROUTE_BLOCKED`。 |
| RegionHost 或入口暂忙 | 原地等待 `TRAVEL_BUSY`，事件或下一固定步重试。 |
| Travel 到达点无合法位置 | actor 留在源区，保持当前条目等待。 |
| 时间或条件变化发生在移动中 | 取消旧命令，从真实位置规划最终新目标。 |
| 时间或条件变化发生在服务/布场中 | 保持 owner 和位置，最终释放后执行最新目标。 |
| actor 异常退出 | B1 记录实例合同错误；B2 清理导航和 owner，不从名册删除。 |
| owner 与当前 UiState 模态失配 | 清理令牌并恢复 staging 或最新日程，写结构化技术日志。 |
| staging 目标批次预检失败 | 全批次无变化，错误返回 WT-047。 |
| 恢复位姿被新地形阻挡 | 仅尝试 B1 配置到达 Spawn 的稳定恢复计划；仍无合法位置则拒绝候选存档。 |
| 保存发生在旅行、owner 转交或布场提交区 | 拒绝当前快照，不写半状态。 |

普通等待只通过稳定 reason 供测试和未来 UI 查询，不直接写 FeedbackService。

## 11. 存档合同

### 11.1 分区

B1 保留顶层 `npcs` 分区中的回归集合。B2 新增独立顶层 `npc_schedule` 分区，避免两个控制器共同拥有同一 Dictionary：

```json
{
  "npc_schedule": {
    "actors": {
      "20001": {
        "region_id": "root_surface",
        "position": {"x": 320.0, "y": 208.0},
        "facing": {"x": 0.0, "y": 1.0}
      }
    }
  }
}
```

约束：

- key 是 B1 `returned_npc_ids` 中动态 NPC ID 的十进制字符串。
- `actors` 恰好包含快照时已有唯一运行时实例的动态 NPC；尚未实例化的已回归 NPC 不生成虚拟位姿。
- `region_id` 必须属于当前 session 已访问区域；位置和朝向必须有限，朝向非零且归一化后使用。
- 固定枝管家不得出现。
- 不保存移动速度、显示名、plan、entry、当前目标、状态、wait reason、路径、route、revision、服务 owner、staging owner 或 UI。
- `MainSaveCtrl` 分别查询 B1 roster 与 B2 schedule 数据，再做 returned/actor/session 三方交叉验证。
- 当前真实版本是 schema 18；实现时必须重新读取 `SaveService.CURRENT_SCHEMA_VERSION` 后加一，不把 19 写成跨事项永久常量。
- 项目仍处于开发期；不为旧 schema 增加兼容分支。

### 11.2 剧情布场持久化边界

- B2 不保存剧情布场意图。未来 WT-047 的 QuestCtrl 保存“当前 stage 仍要求哪些 NPC 位于哪些正式 Spawn”。
- 保存时若存在 staging owner，MainSaveCtrl 必须交叉验证存在匹配的 Quest stage 意图；不匹配则拒绝快照。
- 读档时先恢复 B2 真实位姿，再恢复 Quest 状态并由 QuestCtrl 静默重新应用 staging；在此之前不开放日程推进或玩家交互。
- Quest stage 不再要求布场时不重建 owner，NPC 按当前日程从保存位姿继续。

### 11.3 恢复顺序

```text
ConfigDb、NPC 场景目录、schedule/setting 与正式 Marker 合同校验
-> RegionHost 准备存档已访问区域
-> 恢复世界状态并建立最终导航
-> B1 恢复 returned_npc_ids 并同步动态实例
-> B2 预检并提交已实例 actor 的真实位姿
-> GameClockService 静默恢复日期和显示时间
-> 未来 QuestCtrl 恢复 stage 并静默重建 staging
-> B2 静默派生未布场 NPC 的当前 plan/entry
-> Main 完整交付后才开始 active/inactive 推进
```

恢复期间不移动 NPC、不提交旅行、不取得服务、不发送日程或 owner 普通信号。

### 11.4 几何恢复

- 文件结构、未知 NPC、非 returned NPC、未知区域、未访问区域或非有限位姿属于严格存档错误，直接拒绝。
- 文件数据合法但当前位置因当前导航阻挡失效时，可使用 B1 `unlock.region_id + unlock.spawn_id` 的正式可走到达搜索。
- 该恢复只处理版本内地形/阻挡变化，不掩盖缺失 NPC、区域、日程或 Spawn 配置。
- 恢复成功后可在既有读档调整反馈中合并一次“N名 NPC 返回到达点”，不逐 NPC 刷屏。
- 到达点也无合法位置时释放隐藏候选 Main，保留上一份可用存档。

## 12. 第二消费者审查

### 12.1 NpcScheduleCtrl

现实消费者是种子守，后续动态回归 NPC 是第二消费者。它们共享 plan 选择、唯一实例位姿、等待重试、
离屏推进和正式旅行，因此 Main 唯一日程控制器合理。

固定枝管家是明确反例：它没有动态回归、移动或个人位置存档，不进入该控制器。

### 12.2 NpcActorCtrl 与 NpcNavCtrl

种子守是首个实例，后续动态 NPC 是同领域第二消费者。二者需要相同的碰撞移动、inactive 位姿提交、A* 跟随和正式旅行，
因此抽取 NPC 专属控制器合理；NPC 不共享嫩枝的 Inventory、任务、待机整理、等级或工种，不能继承 TwiglingCtrl/TwiglingNavCtrl。

### 12.3 RegionHost 与 RegionNavigation

它们已经有嫩枝和 NPC 测试替身等多个 RegionActor 消费者。B2 直接复用公开查询、信号和旅行事务，不新增 `NpcRouteService`、
第二套 A* 或 NPC 专用 TravelComp。

### 12.4 服务占用

TALK 是当前消费者，B3 TRADE 和 WT-047 QuestPanel 是明确第二、第三消费者。共享内容仅是 owner 身份、原子转交和释放；
各面板清理与业务状态不同，因此不建立通用 NPC 服务页面、动态路由或服务注册表。

### 12.5 剧情布场

WT-047 是剧情布场 API 的明确第二领域消费者。共享边界只有 `NpcStagingTarget`、原子 apply/replace/release
和 B2 位姿提交；Quest stage、持久化、镜头、淡入淡出与剧情对白仍归 WT-047。

当前只抽取 B2 的最小原子 API，不抽取通用 Cutscene 或 StagingService。以上共享边界已随本独立任务的
玩家可见规则于 2026-07-30 获得用户确认。

### 12.6 删除测试

- 删除 `NpcScheduleCtrl`：B1 回归和 TALK 身份仍存在，但日程、位置存档和服务 owner 专项测试失败。
- 删除 `NpcNavCtrl`：日程目标仍可选择，NPC 真实位置不前进，导航专项测试失败。
- 删除 `NpcActorCtrl`：B1 名册仍有身份，但 active/inactive 位姿提交职责链失败。
- 删除 B2 服务占用：普通 TALK 可打开，但 B3 原子切换和移动暂停合同测试失败。
- 删除 B2 staging API：日程仍运行，但 WT-047 无法原子布场或释放，布场专项测试失败。
- 删除 RegionHost/RegionNavigation 复用：不得由 B2 私有路线或直线移动补齐，合同测试应直接失败。

## 13. 文件与配置边界

### 13.1 预计新增

```text
scripts/actors/npcs/npc_actor_ctrl.gd
scripts/actors/npcs/npc_nav_ctrl.gd
scripts/systems/npcs/npc_schedule_ctrl.gd
scripts/systems/npcs/npc_staging_target.gd
tests/integration/npc_navigation_test.gd
tests/integration/npc_schedule_test.gd
tests/integration/npc_schedule_save_test.gd
tests/integration/npc_service_occupancy_test.gd
tests/integration/npc_staging_test.gd
```

Godot 生成的 `.uid` 随对应脚本维护。测试场景和夹具按现有测试目录模式新增，不建立生产通用模拟夹具。

### 13.2 预计修改

```text
scripts/config/repository/npc_config_repo.gd
autoload/night_service.gd
autoload/save_service.gd
scripts/systems/save/main_save_ctrl.gd
scripts/systems/interactions/handlers/talk_handler.gd
autoload/ui_state_service.gd
scripts/ui/talk/talk_panel_ctrl.gd
scenes/app/main.tscn
scenes/actors/npcs/seed_keeper.tscn
scenes/world/root_surface/root_surface_formal.tscn
scenes/world/back_mountain/back_mountain.tscn
ConfigDb、NpcRoster、RegionNavigation、RegionHost、Talk、Save 相关测试
docs/tech/当前运行时架构.md
docs/tech/代码职责与目录导航.md
docs/planning/事项总表.md
```

实现时可按 B1 最终真实文件名调整引用，但职责不得并入 UI、WorldUnlockCtrl、TwiglingTaskCtrl 或 GameClockService。

### 13.3 用户配置门

当前 `schedule_plan`、`schedule` 与 `npc_setting/default` 已生成，用户无需为 B2 重新配置。编程任务开始时仍须只读核验：

- `seed_keeper_normal` 的结构、时间和三个稳定 Spawn 引用与本文件一致。
- `schedule.id=20001` 的第一 plan 引用无条件基础计划。
- `npc_tbnpcsetting/default.move_speed` 存在且为有限正数。
- 三个正式 Marker 存在并通过第 6.5 节完整链路可达测试。

生成结构不一致或场景门未关闭时暂停对应集成，不得修改工作簿、Luban schema、生成代码或 JSON，
也不得硬编码种子守路线、时间、速度或坐标。

### 13.4 明确不修改

- 用户配置 Excel、Luban schema、生成代码和 JSON。
- WT-043 的时间所有权、睡眠时长、日段和日期推进规则。
- B1 的回归条件、永久名册和唯一实例身份。
- B3 的交易条目、库存、价格、数量确认和背包原子事务。
- WT-047 的 Quest stage、任务状态、剧情镜头、淡入淡出和持久化。
- 固定枝管家场景和 WT-046A 的巢庭服务合同。
- TwiglingCtrl、TwiglingNavCtrl、TwiglingTaskCtrl 和小人任务存档。
- TravelComp、RegionHostCtrl 和 RegionNavigationCtrl 已冻结的公开语义；实现证据发现缺口时回到设计任务，不复制替代系统。

### 13.5 禁止新增

```text
ActorSimulationService
NpcRouteService
NpcTaskCtrl
NpcBehaviorTree
NpcScheduleService Autoload
通用 ScheduleRunner
通用 ServiceRegistry
通用 StagingService 或 CutsceneService
动态字符串到服务行为路由
离线 NPC 收益或时间补算
玩家可编辑路线和 NPC 管理 UI
```

## 14. 实施顺序

1. 重新确认 WT-046B1 已完成，读取当时真实 schema，并只读核验 schedule_plan、schedule、npc_setting。
2. 扩展现有 `NpcConfigRepo` 的 setting/schedule/plan 查询、时间解析、条件依赖索引和严格交叉校验。
3. 在两个正式区域补齐三个冻结 Marker，先通过 snake_case ID、可走格和完整日程链可达测试。
4. 实现 `NpcActorCtrl` 与 `NpcNavCtrl` 的 active/inactive 位姿提交、本地 A*、revision 重算和正式 Travel。
5. 实现 Main 唯一 `NpcScheduleCtrl` 的最后匹配计划、当前条目、条件定向刷新、等待与离屏编排。
6. 接入 B1 `npc_instance_ready` 与区域注册，不改变永久回归真相。
7. 接入 TALK 服务占用、原子转交边界和关闭恢复；B3 实施时再接 TRADE 业务与 UI。
8. 实现并测试 B2 原子 staging API；只提供 WT-047 后继入口，不在 B2 创建 Quest stage 或剧情内容。
9. 新增位姿快照、严格交叉验证、静默恢复，并按实施时真实 schema 加一。
10. 完成专项、相邻回归、手动体验和当时最新 WorldTree full quality gate。
11. B2 完成后再实施 B3；不得顺带实现交易库存、任务系统或剧情 stage。

## 15. 验收矩阵

### 15.1 配置

- 第一 plan 非无条件、后续 plan 无条件、重复/未知 plan、非法时间、缺 06:00、未知 NPC/区域/Spawn 时明确失败。
- 缺少或非法 `npc_tbnpcsetting/default.move_speed` 时明确失败；不得退回 per-NPC 值。
- 固定枝管家不被日程 Repo 返回。
- 多个 plan 同时满足时最后一项胜出；条件 false -> true -> false 可往返切换，且只重算受影响 NPC。
- 条目选择跨 23:59 -> 00:00 仍按 06:00 起的玩法分钟稳定排序。
- 调整平衡时间或速度后无需修改运行时代码。

### 15.2 日程与本地导航

- 06:00、每个时间边界和条件边界选择正确 plan/entry；重复刷新为 no-op。
- 时间或条件切换取消旧目标并从真实位置重新规划，不瞬移、不回放错过条目。
- active NPC 沿 A* 真实碰撞移动，阻挡或 revision 变化后重算。
- 到达 Spawn 后位置合法且使用 Spawn 朝向。
- 三个冻结 Marker 唯一、位于可走格，完整日程链在正式场景基线可达。

### 15.3 跨区域与离屏

- NPC 只使用当前有效且允许 RegionActor 的正式路线和 Travel 链。
- 目标区域未注册时不加载场景，注册后恢复移动。
- 入口关闭、RegionHost 忙、到达位置被占时留在源区，恢复后继续。
- inactive NPC 不运行物理/动画，按 NPC ID 稳定固定步沿正式网格推进。
- active/inactive 切换不重复步进、不丢位姿、不产生同格重复占用。

### 15.4 服务占用

- 移动中打开 TALK 后 NPC 当帧停止，重复同 owner 取得为 no-op。
- 不同 owner 不能抢占；错误 owner 不能释放。
- TALK -> TRADE -> TALK 原子转交只发布最终 owner，失败保留旧 owner 和旧模态。
- 面板关闭或 owner/UiState 失配清理后，有 staging owner 时保持剧情位置，否则按当前时间重选目标；不恢复过期路径。
- 固定枝管家 TALK 行为无回归且不进入动态 owner 存档。

### 15.5 剧情布场

- 多 NPC 预检失败时全批无变化，不留下部分 owner 或位姿。
- apply、同 owner 替换、重复调用、错误 owner 释放和异常回滚满足原子性。
- 布场期间服务释放仍保持 STAGED；最终释放后从剧情位置恢复最新日程。
- B2 存档不含布场意图；未来 Quest stage 意图与 staging owner 必须严格交叉验证。

### 15.6 存档与恢复

- `npcs` 回归集合和 `npc_schedule` 位姿分区三方严格一致。
- 导航中、等待中和服务中保存只记录真实 region/position/facing。
- 读档不从 B2 恢复 plan、entry、路径、wait reason、owner 或 UI；按恢复时钟、条件和 Quest stage 静默重建。
- 非法 ID/区域/数值严格拒绝；仅几何阻挡可回到合法 B1 到达 Spawn，并合并一次反馈。
- 到达 Spawn 也无合法位置时不交付半恢复 Main。
- 睡眠到 06:00 后切换目标但不瞬移；退出游戏期间位置不推进。

### 15.7 回归与质量门

- B1 回归、唯一实例、区域延迟实例化和 TALK 首页测试通过。
- WT-039/WT-042 区域导航、多段路线、RegionActor 旅行和嫩枝 inactive 测试通过。
- WT-043 时钟、睡眠和静默恢复测试通过。
- B3 实施后交易入口、服务转交、库存和玩家背包事务测试通过。
- 编程任务运行 NPC、Talk、RegionNavigation、RegionHost、Save 专项测试和当时最新 WorldTree full quality gate。
- 本设计任务不把尚未运行的测试写成完成证据。

### 15.8 手动体验

- 玩家能在种子守站立和行走时自然打开 TALK，NPC 不会带着面板继续走开。
- 玩家离开区域再回来时，NPC 位置与离屏推进连续，没有瞬移到日程点。
- 日程受阻时 NPC 只是晚到，不出现重复 HUD 报错或不可恢复服务锁。
- 睡醒、读档和跨区域返回后，NPC 都从真实保存位置前往当前时间目标。
- 剧情布场释放后 NPC 不回弹旧位置，而是从剧情位置正常走回当前日程。

本设计任务不运行代码测试或 full quality gate；这些验证全部归 B2 实现任务。

## 16. 决定来源

| 结论 | 来源 |
|---|---|
| 日程/条件变化不瞬移，始终从真实位置前往最后匹配计划 | 用户在当前独立任务于 2026-07-30 确认 |
| 剧情可原子布场，释放后不回弹，从剧情位置恢复日程 | 用户在当前独立任务于 2026-07-30 确认 |
| 移动中可 TALK；受阻静默等待，不弹 HUD、不使用默认点 | 用户在当前独立任务于 2026-07-30 确认 |
| `schedule_plan + schedule`、第一 plan 无条件、最后匹配胜出、临时条件可失效、删除 overrides | 继承《NPC统一配置合同设计》v1.1 |
| Quest stage 拥有布场意图，B2 只拥有原子位姿与占用 API | 继承《NPC统一配置合同设计》v1.1，并由当前用户确认恢复规则 |
| B1 独占永久回归与唯一实例；B2 以前置 B1 完成为实施门 | 继承《NPC回归与名册设计》v1.1 与事项总表当前状态 |
| `npc_tbnpcsetting/default.move_speed` 为唯一速度来源 | 当前生成合同的兼容约束及本任务明确修订要求 |
| 三个正式 Spawn ID 与完整日程链可达门 | 当前生成 schedule_plan 的稳定引用及本任务明确修订要求 |
| Main 控制器、专属 Actor/Nav、条件索引、最小 staging DTO、存档与测试边界 | 本设计任务基于现有运行时的技术判断 |

## 17. 冻结声明

WT-046B2 版本 1.1 已冻结，待确认问题为 0。权威合同是：可复用 `schedule_plan` 提供条件与条目，
`schedule` 按 NPC 引用计划并以最后匹配者胜出；全局速度只来自 `npc_tbnpcsetting/default.move_speed`；
`NpcScheduleCtrl` 独占日程、服务和剧情布场编排，`NpcNavCtrl` 复用正式 A* 与 RegionActor 旅行，`NpcActorCtrl`
独占真实位姿。条件可临时失效，移动和释放均从真实位置继续，不使用日程瞬移或剧情回弹。

实施必须保持 B1 已完成门，补齐并验证 `seed_keeper_home`、`market_stall_01`、`forage_clearing` 三个正式 Marker，
只读消费现有生成配置，不建立 `overrides`、route/staging 副本、通用模拟框架或硬编码兜底。B2 完成后才能继续 B3；
WT-047 只消费 B2 的原子布场 API 并独占 Quest stage 意图，本文不启动任何实现。
