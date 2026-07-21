# WT-089 可交互静态 ID 段与 ObjectKind 唯一映射设计

## 1. 文档状态

| 字段 | 内容 |
|---|---|
| 事项编号 | WT-089 |
| 设计状态 | 已冻结 |
| 文档版本 | 1.0 |
| 更新日期 | 2026-07-21 |
| 冻结日期 | 2026-07-21 |
| 待确认问题 | 0 |
| 实现状态 | 未开始 |
| Godot 版本 | 4.7 stable |

本文是 WT-089 的唯一权威实现依据，冻结可交互对象身份、ID 段解析、交互上下文、配置失败、生成保护、旧身份清理、存档断开和测试合同。

配置工作簿的具体表结构、生成类型名、工作表位置和单元格填写方式由用户按现有 Luban 习惯维护。本文只规定运行时需要的语义字段和验证结果，不规定用户如何配表。

## 2. 冻结结论

1. __ids__.xlsx 是 object_id 到 ObjectKind 的唯一权威映射来源。
2. Interaction 配置不增加 object_kind；身份组件不保存或返回硬编码的 object_kind。
3. InteractionCtx 不保存可独立修改的 object_kind，需要时根据 object_id 查询 ConfigDb.ids。
4. 当前正式映射为 10000 -> FACILITY、20000 -> NPC、30000 -> TWIGLING、40000 -> RESOURCE_POINT、100000 -> SPECIAL。
5. 建筑和设施只是 FACILITY 内的人为子分类，代码不区分 10000-10999 与 11000-11999。
6. item、recipe 等非交互业务 ID 继续使用各自原有编号。
7. TwiglingType.id 直接进入 30000 段；运行时 type_id 和未来交互 object_id 使用同一个数值。
8. 不新增 interaction_object_id，不增加类型到交互 ID 的映射表，也不根据 work_kind 计算 ID。
9. 旅行点使用 StaticInteractionSourceComp、InteractableComp 和 TravelComp，不再伪装成 Facility。
10. FacilityType 和 facility catalog 的 type 字段退出正式合同。
11. ID 配置只在重新生成并重启游戏后生效，不支持运行时热切换。
12. 本次身份体系迁移把存档 schema 从 7 提升到 8，不实现旧 ID 迁移。
13. 世界树是用户明确冻结的稳定例外：WorldTreeCtrl.WORLD_TREE_FACILITY_ID 改为 10000，后续不再调整世界树 ID。

## 3. 目标与非目标

### 3.1 目标

- 让任意可交互对象只凭 object_id 得到唯一 ObjectKind。
- 消除 Interaction 表、组件、上下文和 Handler 之间重复保存类型造成的冲突。
- 让设施、NPC、小人、资源点和特殊对象使用不重叠且醒目的静态 ID 段。
- 在配置生成、ConfigDb 启动和场景装配三个边界暴露错误 ID。
- 用旅行点验证 SPECIAL 的真实消费者。
- 保证 item、recipe 等非交互 ID 不被误改。
- 为未来新增可交互对象提供固定套路，不建立通用对象注册中心。

### 3.2 非目标

- 不改变 OPEN、TALK、COLLECT、REPAIR、SLEEP 或 TRAVEL 的玩法语义。
- 不给当前小人场景提前增加尚无需求的交互节点。
- 不新增 SaveService 兼容迁移器。
- 不建立热更新 ID、在线内容版本或万能 WorldObject 业务表。
- 不规定用户如何填写或生成 Excel/JSON。
- 不修改 item、recipe 和其他非交互领域的编号规则。

## 4. 身份模型

| 名称 | 含义 | 示例 |
|---|---|---|
| object_id | 可交互对象类型的稳定配置 ID | 世界树 10000、采集小人 30000 |
| ObjectKind | 对象所属交互大类 | FACILITY、TWIGLING |
| instance_id | 地图或存档中某个具体实例的稳定 ID | facility_10000_0001、twigling_0001 |

object_id 允许多个实例共用。两个净水器可以使用同一个设施 ID，但必须拥有不同 instance_id。

世界树与净水器可以拥有不同 object_id，但都解析为 FACILITY。

### 4.1 小人的同值身份

小人配置字段 id 已经是类型 ID，不再保留另一套四位数编号：

~~~
catalog.id = 30000
-> TwiglingCtrl.type_id = 30000
-> InteractionCtx.object_id = 30000
-> IdsConfigRepo = TWIGLING
~~~

制作小人同理使用 30001。即使 30000 和 30001 当前配置出相同的交互动作，它们仍是两个合法的小人类型 ID，未来可以独立演化。

work_kind 只决定工作能力，不负责产生 ID。

### 4.2 FACILITY 内的人为分类

~~~
10000-10999  建筑
11000-11999  设施
~~~

这只是设计者识别编号的习惯。运行时代码只看到 FACILITY，不保留 FacilityType，也不检查对象是否落在设计者认为的子段。

## 5. ID 段与解析算法

### 5.1 当前映射

| 规范段 ID | ObjectKind | 当前消费者 |
|---:|---|---|
| 10000 | FACILITY | 世界树、巢庭、净水器、床、储物箱 |
| 20000 | NPC | 枝管家及未来 NPC |
| 30000 | TWIGLING | 采集、制作及未来其他工种小人 |
| 40000 | RESOURCE_POINT | 污水池、枯木、石块、生命芽等资源点 |
| 100000 | SPECIAL | 手动门、自动地图边缘入口 |

### 5.2 规范段计算

查询时根据 object_id 的十进制位数取得最高位权重：

~~~
divisor = 10 ^ (object_id 的位数 - 1)
lookup_id = object_id 整除 divisor 再乘 divisor
~~~

示例：

~~~
10000、10001、11000、11999 -> 10000 -> FACILITY
20000                     -> 20000 -> NPC
30000、30001              -> 30000 -> TWIGLING
40003                     -> 40000 -> RESOURCE_POINT
100000、100001            -> 100000 -> SPECIAL
~~~

实现必须使用整数计算，不依赖浮点 log10。

ID 配置的语义字段为：

~~~
id: int
object_kind: ObjectKind
desc: string
~~~

验证规则：

- id 必须为正整数。
- id 必须是自身的规范段，例如 30000 合法，31000 不能作为段定义。
- 同一个规范段 ID 只能出现一次。
- object_kind 必须是有效枚举值。
- 未来可以为同一个 ObjectKind 增加不重叠的第二规范段，但每个 object_id 只能得到一个结果。
- 查不到映射时返回无效，不默认回退到 FACILITY。

## 6. IdsConfigRepo 与 ConfigDb

IdsConfigRepo 是 ConfigDb 持有的普通仓库，不是 Autoload，不发送玩法信号，也不管理场景实例。

最小 API：

~~~
get_info(object_id: int) -> Variant
get_object_kind(object_id: int) -> int
~~~

get_info 失败返回 null，get_object_kind 失败返回 0 或 NONE。查询方法没有日志副作用，日志由配置加载、场景 ready 或命令边界发送一次。

ConfigDb 顺序：

~~~
Luban 数据加载成功
-> 创建 IdsConfigRepo
-> 验证 ID 段自身
-> 创建其他 Repo
-> 执行跨表对象 ID 验证
-> 全部通过后进入 READY
~~~

跨表验证至少包括：

- Interaction 中每个 object_id 都能解析。
- facility 业务对象解析为 FACILITY。
- ResourcePoint 业务对象解析为 RESOURCE_POINT。
- Twigling catalog ID 解析为 TWIGLING。
- NPC ID 解析为 NPC。
- 旅行点 ID 解析为 SPECIAL。

配置验证失败时 ConfigDb 进入 FAILED，Main 不继续启动。

## 7. 交互运行时合同

领域组件只提供自己的 object_id：

~~~
FacilityComp                -> facility_id
ResourcePointComp           -> resource_point_id
NpcInteractionSourceComp    -> npc_id
StaticInteractionSourceComp -> object_id
~~~

公共基类根据该 ID 查询 ConfigDb.ids。子类不得直接返回硬编码的 FACILITY、RESOURCE_POINT 或 NPC。

组件可以检查解析结果是否符合自身职责。例如 FacilityComp 的 ID 如果解析成 RESOURCE_POINT，必须报告装配错误。这是校验，不是第二个类型来源。

InteractionCtx 保存：

~~~
actor
target
action_target
source_comp
object_id
instance_id
slot
cmd
act
~~~

删除公开可写的 object_kind 字段和构造参数。需要类型时调用 ctx.get_object_kind()。日志字典可以包含查询结果，但不得把它变成第二份状态。

InteractionConfigRepo 查询只接收：

~~~
get_interact_info(object_id, slot, cmd)
~~~

删除 supported_kinds 白名单。

完整链路：

~~~
InteractableComp
-> source_comp.get_interaction_object_id()
-> InteractionCtx(object_id, instance_id, slot, cmd)
-> InteractionService
-> InteractionConfigRepo(object_id, slot, cmd)
-> Handler
-> Handler 必要时调用 ctx.get_object_kind()
~~~

## 8. 旅行点退出 Facility

旅行点场景使用：

~~~
TravelPassage
|- StaticInteractionSourceComp
|- TravelComp
|- TravelPoint
+- MainInteractable
~~~

StaticInteractionSourceComp 只保存静态 object_id 和 instance_id。TravelComp 继续保存 destination_region、destination_spawn、region_actor_travel_point 和 allow_region_actors。

配置分工：

~~~
ID 配置          -> 100000 属于 SPECIAL
Interaction 配置 -> 100000 的 PRIMARY/AUTO 执行 TRAVEL
场景 SourceComp   -> 当前实例使用 object_id 100000
场景 TravelComp   -> 当前实例通往哪个 region/spawn
~~~

旅行点不需要 facility catalog、FacilityComp、level、upgrade、storage、repair 或 facility save。

手动门和自动地图边缘入口共用 InteractionService、TravelHandler 和 RegionHostCtrl，差别只在 PRIMARY 与 AUTO 的触发方式。

## 9. 迁移与覆盖合同

### 9.1 迁移对象

需要迁移：

- facility catalog、能力配置、正式设施场景和代码常量中的设施 ID。
- NPC 场景和 Interaction 中的 NPC ID。
- Twigling catalog、nest、breeding、测试和存档中的小人类型 ID。
- ResourcePoint 配置、投放配置、场景和测试中的资源点 ID。
- 旅行点场景、Interaction、实例 ID 和测试中的旧 facility 旅行身份。
- WorldUnlock 的 BUILDING_LEVEL 条件所引用的世界树 ID。

不迁移：

- item ID。
- recipe ID。
- 明确属于 ITEM 的 target_id。
- region_id、spawn_id、unlock_id、WorkKind 和实例递增索引。

禁止对数字 1000、1001 等执行全项目文本替换，必须按字段语义迁移。

### 9.2 实例 ID

- 设施实例中仍编码旧类型数字的前缀改为当前设施 ID，例如世界树使用 facility_10000_*。
- 旅行点的 facility_2000_* 改为 travel_point_*。
- 动态 ResourcePoint 新实例按新资源类型 ID 分配前缀。
- twigling_0001 等不编码类型的实例 ID 无需因 type_id 迁移而改名。

### 9.3 世界树稳定例外

用户明确冻结世界树 ID 为 10000。本事项只把 WorldTreeCtrl.WORLD_TREE_FACILITY_ID 从 1000 改为 10000，WorldUnlockCtrl、FacilitySaveComp 和测试继续复用该稳定常量，不在 WT-089 重构世界树身份所有权。

### 9.4 旧文档覆盖

以下旧文档中的数值身份改由本文和当前生成配置解释：

- WT-019 的 facility 2000 和 FacilityType.TRAVEL_POINT。
- 世界树设计中的 facility 1000。
- 净水器设计中的 facility 1001。
- 资源点设计中的旧 5000 段。
- 小人设计中的旧 1000/1001 类型 ID。

旧文档的玩法、事务、UI 和生命周期语义继续有效。数值身份或 ObjectKind 冲突时，以 WT-089 和当前生成配置为准。

## 10. 生成保护

顺序：

~~~
Luban 生成到 config/gen staging
-> 结构化读取 staging JSON
-> 验证 ID 段和跨表引用
-> 全部通过后替换正式 config.gd 与 data/json
~~~

使用结构化 JSON 解析，不使用字符串搜索模拟表校验。

- Luban 失败：保留正式生成物。
- ID 语义验证失败：保留正式生成物，命令返回失败。
- 验证完成前不得删除正式 config.gd 或正式 JSON。
- ConfigDb 启动时执行第二次验证。
- config/gen.bat 可以调用验证脚本，但验证脚本不修改 Excel、JSON 或业务代码。

## 11. 运行时失败语义

| 失败 | Debug | Release |
|---|---|---|
| ID 配置自身无效 | ConfigDb FAILED，阻止启动 | ConfigDb FAILED，阻止启动 |
| 业务表 ID 与领域不符 | ConfigDb FAILED，阻止启动 | ConfigDb FAILED，阻止启动 |
| 场景 SourceComp ID 无映射 | 日志和断言 | 记录错误并禁用对象交互 |
| 组件领域与解析 Kind 冲突 | 日志和断言 | 记录错误并禁用对象交互 |
| Interaction 缺少 object_id/slot/cmd | 现有请求失败语义 | 现有玩家反馈语义 |

禁止默认回退 FACILITY、SourceComp 覆盖 ObjectKind、InteractionCtx 缓存可写 ObjectKind 或保留旧 ID 兼容分支。

## 12. 存档合同

当前 SaveService.CURRENT_SCHEMA_VERSION 为 7，本事项提升为 8。

原因是多个存档字段和实例身份中的 ID 语义整体迁移。旧数据即使结构合法，也不再具有当前含义。

- 不实现 schema 7 到 8 的 ID 翻译。
- schema 7 按不支持的开发存档拒绝。
- 更新存档测试和夹具为 schema 8。
- 普通未来数值调参不要求每次增加 schema。
- 发布前正式兼容仍归 WT-080。

## 13. 文件边界

### 13.1 新增

~~~
scripts/config/repository/ids_config_repo.gd
scripts/components/static_interaction_source_comp.gd
tools/validate_generated_object_ids.ps1
tests/integration/object_id_mapping_test.gd
~~~

### 13.2 修改

~~~
autoload/config_db.gd
autoload/interaction_service.gd
scripts/components/interaction_source_comp.gd
scripts/components/facility_comp.gd
scripts/components/resource_point_comp.gd
scripts/components/npc_interaction_source_comp.gd
scripts/components/interactable_comp.gd
scripts/config/repository/interaction_config_repo.gd
scripts/systems/interactions/interaction_ctx.gd
scripts/systems/interactions/handlers/collect_handler.gd
scripts/actors/player/player_collect_ctrl.gd
config/gen.bat
scripts/systems/world_tree/world_tree_ctrl.gd
scripts/systems/world_unlock/world_unlock_ctrl.gd
scripts/components/facility_save_comp.gd
autoload/save_service.gd
scenes/interactables/travel_passage.tscn
受迁移影响的正式场景、资源点场景、NPC 场景和测试夹具
~~~

配置表和生成物由用户维护，编程任务只读取、生成和验证，不手工编辑或覆盖。

### 13.3 明确不新增

~~~
TwiglingInteractionSourceComp
ObjectKindService
ObjectRegistryService
WorldObject 通用业务表
旧 ID 兼容映射器
第二套 Interaction Router
~~~

## 14. 实施顺序

1. 只读核验用户当前 ID、facility、interaction、resource、twigling、world unlock 配置和生成合同。
2. 配置合同不一致时暂停并向用户报告，不自行改表。
3. 增加 staging ID 验证。
4. 增加 IdsConfigRepo，接入 ConfigDb.ids 和 READY 前验证。
5. 改造 InteractionSourceComp、InteractionCtx、InteractionConfigRepo 和调用点。
6. 迁移 Facility、ResourcePoint、NPC 和 Twigling 的对象 ID 引用。
7. 把旅行点从 FacilityComp 迁移到 StaticInteractionSourceComp。
8. 删除 FacilityType、catalog type、旧 kind 白名单和旧硬编码 kind 来源。
9. 把世界树稳定常量改为 10000，同步 WorldUnlock 和测试。
10. 把存档 schema 提升到 8，不写迁移逻辑。
11. 完成专项测试、旧引用搜索、Godot parse/boot 和 full quality gate。

若必须改变 Interaction 行为、存档字段结构或已冻结旅行事务，重新进入设计评审。

## 15. 测试与验收矩阵

### 15.1 ID 算法

- 10000、10001、11000、19999 解析为 FACILITY。
- 20000 解析为 NPC。
- 30000、30001 解析为 TWIGLING。
- 40000、40003 解析为 RESOURCE_POINT。
- 100000、100001 解析为 SPECIAL。
- 0、负数、旧四位对象 ID 和未配置段无效。
- 31000 不能作为规范段定义。
- 两个 object_id 使用相同 Interaction 动作合法。

### 15.2 配置与生成

- ID 表缺失、非法 kind、重复规范段时生成失败。
- Interaction ID 无映射时失败。
- facility ID 解析成 ResourcePoint 或 ResourcePoint ID 解析成 Facility 时失败。
- Twigling catalog ID 未落入 TWIGLING 时失败。
- staging 失败后正式 config.gd 和 JSON 内容保持不变。
- ConfigDb 仅在全部验证通过后进入 READY。

### 15.3 交互和旅行

- Facility、ResourcePoint、NPC 从同一个 IdsConfigRepo 取得 kind。
- InteractionCtx 没有可写 object_kind 状态。
- OPEN、REPAIR、SLEEP、COLLECT、TALK、TRAVEL 回归。
- travel_passage 不包含 FacilityComp。
- 手动门 PRIMARY 和自动入口 AUTO 均正常旅行。
- 正式通道 instance_id 唯一且不再使用 facility_2000 前缀。
- 旅行点不依赖 facility catalog、level 或 facility save。

### 15.4 内容和物品回归

- 世界树 ID 10000，升级、中央水库、夜晚结算和解锁正常。
- 两台净水器共用新设施类型 ID，修复和连续加工正常。
- 床、储物箱、巢庭继续使用 FACILITY。
- 枝管家使用 NPC 段并能 TALK。
- 污水池、枯木、石块、生命芽使用 RESOURCE_POINT。
- 采集小人 30000、制作小人 30001 的 catalog、nest、breeding、创建和保存引用一致。
- item 1000、1001、1003 等旧编号仍按物品语义工作。

### 15.5 存档和删除

- schema 7 被拒绝，schema 8 可保存和读取。
- 不存在旧 ID 翻译分支。
- 活动代码不再引用 FacilityType。
- InteractionCtx 不再拥有 object_kind 字段或构造参数。
- InteractionConfigRepo 不再拥有 supported_kinds。
- 三类身份组件不再硬编码返回 kind。
- 活动场景和测试中的旧对象 ID 已迁移。
- 搜索旧数字时按字段语义检查，不误删 item/recipe 合法引用。

## 16. 第二消费者压力测试

当前实例：

- 世界树、净水器、床、储物箱、巢庭共同验证 FACILITY。
- 污水池、枯木、石块、生命芽共同验证 RESOURCE_POINT。
- 手动门和自动地图边缘入口共同验证 SPECIAL 与 StaticInteractionSourceComp。

相似实例：

- 新设施只需取得 FACILITY 段 ID 并提供 FacilityComp。
- 新 NPC 只需取得 NPC 段 ID 并使用 NPC 身份组件。
- 新工种小人直接使用新的 TwiglingType.id，不增加交互 ID 映射字段。
- 新资源点直接使用 RESOURCE_POINT 段，不伪装成 Facility。

边界异类：

- 没有 facility 能力的旅行点使用 StaticInteractionSourceComp。
- 未来动态 SPECIAL 如果需要独立生命周期，应新增领域组件，不能强行复用静态场景职责。
- 同一个 ObjectKind 可以有第二规范段，但同一个 object_id 只能命中一个段。
- ObjectKind 数量增长时继续分配规范段，不修改查询算法。

第二消费者结论：当前已有足够真实消费者验证公共 ID 查询和 StaticInteractionSourceComp，不新增更大的对象框架。

## 17. 冻结记录

用户于 2026-07-21 逐轮确认：

- ID 段算法和当前 ObjectKind 映射。
- __ids__.xlsx 为唯一类型映射来源。
- Interaction 不增加 object_kind。
- FacilityType 删除。
- TwiglingType.id 与运行时 type_id、交互 object_id 同值复用。
- 旅行点退出 facility catalog。
- IdsConfigRepo API、失败语义和 staging 生成保护。
- ID 迁移、旧文档覆盖、schema 8 和测试边界。
- 世界树 ID 固定为 10000，保留稳定常量方案。
