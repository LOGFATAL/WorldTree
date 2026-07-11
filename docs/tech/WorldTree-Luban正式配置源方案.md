# WorldTree Luban 正式配置源方案

状态：待用户确认  
最后更新：2026-07-08

## 方案目标

本方案从 `config/tables/building.xlsx` 重新建立 WorldTree 的正式 Luban 配置源，不恢复已经清理的 JSON + Schema、XLSX -> TSV -> TRES、Luban -> JSON 三套试验管线。

正式管线必须同时满足：

- 业务工作簿适合策划直接阅读、评审和维护。
- Luban Schema、类型、索引、引用和 validator 能在提交前发现数据错误。
- 运行时数据与策划备注分组，Godot 不携带无用编辑信息。
- 生成目录只放生成物，允许 Luban 安全清理，不与手写代码混放。
- 当前 CodeTarget 与 DataTarget 采用 Luban 内置 `gdscript-json + json`，由生成的 GDScript 读取生成 JSON。

## 推荐目录

```text
WorldTree/
├── config/
│   ├── README.md
│   ├── gen.bat                             # 校验与生成入口
│   ├── gen/                                # Luban 中转输出目录
│   ├── tables/                             # 人工业务配置源
│   │   ├── building.xlsx
│   │   └── item.xlsx
│   └── luban/                              # WorldTree 自己的 Luban 工程
│       ├── luban.conf
│       ├── __tables__.xlsx
│       ├── __beans__.xlsx
│       └── __enums__.xlsx
│
├── tools/luban/
│   └── bin/                                # 已精简的 Luban 4.10.1 工具
│
├── scripts/config/                         # 最终生成 GDScript
│   └── config.gd
└── data/json/                              # 最终生成 JSON 数据
```

目录职责如下：

- `config/tables/*.xlsx` 是人工维护的业务源数据。
- `config/luban` 是导表工程，只保存 Luban 配置和 Schema 元表。
- `config/gen.bat` 是当前校验与生成入口。
- `scripts/config/config.gd` 与 `data/json/*.json` 是最终生成物，不能手写修改。
- 不重新使用已经删除的 `data/luban`、`data/generated`、`scripts/generated` 等旧路径。

`luban.conf` 的 `dataDir` 指向 `config` 目录，使 `__tables__.xlsx` 可以使用简洁输入路径，例如：

```text
catalog@tables/building.xlsx
upgrade_info@tables/building.xlsx
```

具体相对路径需要在创建工程时用最小生成实验确认，不能只依赖示例项目推断。

## 首批正式表

| Luban 表 | 来源 | 模式与索引 | 作用 |
| --- | --- | --- | --- |
| `building.TbBuilding` | `config/tables/building.xlsx/catalog` | `list`；独立索引 `id,building_key` | 建筑目录，支持数字 ID 与语义键查询 |
| `building.TbBuildingLevel` | `config/tables/building.xlsx/upgrade_info` | `list`；联合主键 `building_id+level` | 每座建筑的等级与升级入口 |
| `building.TbUpgradeCostGroup` | `config/tables/building.xlsx/upgrade_cost_group` | `map`；主键 `group_id` | 升级消耗唯一组表，供升级主表引用 |
| `building.TbUpgradeCost` | `config/tables/building.xlsx/upgrade_cost` | `list`；联合主键 `group_id+item_id` | 升级消耗组明细 |
| `building.TbUpgradeConditionGroup` | `config/tables/building.xlsx/upgrade_cond_group` | `map`；主键 `group_id` | 升级条件唯一组表，供升级主表引用 |
| `building.TbUpgradeCondition` | `config/tables/building.xlsx/upgrade_cond` | `list`；联合主键 `group_id+sequence` | 升级条件组明细 |
| `item.TbItem` | `config/tables/item.xlsx/catalog` | `map`；主键 `id` | 为升级消耗提供正式物品外键 |

不建议把现有 sheet 名直接当成最终类型名。Excel sheet 保持短而易读，Luban 表名使用命名空间表达所属系统。

## 字段调整建议

### catalog

当前 `catalog.id` 是建筑数字 ID，`catalog.building_id` 是字符串语义 ID。两者都需要保留，但名称应消除歧义：

| 当前字段 | 建议字段 | 分组 | 说明 |
| --- | --- | --- | --- |
| `id` | `id` | `client,editor` | 建筑领域数字 ID，从 1000 开始，供表间引用 |
| `building_id` | `building_key` | `client,editor` | 稳定语义键，如 `water_filter`，供 Godot 查询与存档迁移 |
| `category_id` | `category_key` | `client,editor` | 建筑分类语义键；是否升级为独立表由分类玩法决定 |
| `category_name` | 保留原名 | `editor` | 评审辅助，不进入运行时；正式显示文本以后走本地化 |
| `display_name` | 保留原名 | `client,editor` | 当前中文显示名，后续可替换为本地化键 |
| `design_status` | 保留原名 | `editor` | 设计制作状态，不进入运行时 |
| `scene_path` | 保留原名但暂列 `editor` | `editor` | 当前运行时未按配置动态加载建筑场景，接入前不导出 |
| `system_interfaces` | 保留原名 | `editor` | 系统接口规划信息，不直接作为运行时能力列表 |
| `extension_sheet_ids` | 保留原名 | `editor` | 策划扩展表索引，不进入运行时 |
| `notes` | 保留原名 | `editor` | 备注，不进入运行时 |

`building_key` 与现有 Godot 字符串建筑 ID 对应，数字 `id` 负责 Luban 外键。是否让存档长期保存数字 ID，需要与 WorldTree-编程线程单独确认；在确认前不删除语义键。

### upgrade_info

| 当前字段 | 建议字段 | 类型与校验 |
| --- | --- | --- |
| `id` | `building_id` | `int`，引用 `building.TbBuilding.id` |
| `level` | 保留原名 | `int`，`range` 限制为正整数 |
| `upgrade_days` | 保留原名 | `int`，`range` 限制为非负数 |
| `upgrade_cost` | `cost_group_id` | 可空组 ID，引用 `building.TbUpgradeCostGroup` |
| `upgrade_cond` | `condition_group_id` | 可空组 ID，引用 `building.TbUpgradeConditionGroup` |
| `capability_ids` | 暂不进入首批运行时 | 先设计正式 capability 表或类型，再建立引用 |
| `ui_desc` | 保留原名 | `client,editor`；当前为 UI 文本，后续可本地化 |

不继续使用含义模糊的 `id`、`upgrade_cost`、`upgrade_cond` 字段名。字段名应直接说明它保存的是建筑 ID 还是组 ID。

### upgrade_cost

建议分成唯一组表与明细表。

`upgrade_cost_group` 字段为：

- `group_id`：消耗组 ID，唯一。
- `building_id`：所属建筑 ID，用于人工检查组号区间。
- `notes`：备注，`editor` 分组。

`upgrade_cost` 明细字段为：

- `group_id`：消耗组 ID。
- `item_id`：`int#ref=item.TbItem`，必须引用正式物品表。
- `amount`：正整数，使用 `range` 与 `notDefault` 校验。

联合主键 `group_id+item_id` 可以阻止同一消耗组重复填写同一物品。若未来确实需要同物品分多行表达，应先增加明确的阶段或来源字段，不以重复行隐式表达。

### upgrade_cond

现有 `condition_type + target + operator` 可读，但 `target` 的类型和引用由 `condition_type` 动态决定，Luban 无法对所有分支做强类型外键校验。正式方向建议使用共享的多态 `common.Condition` bean：

- `WorldTreeLevelCondition`：明确保存世界树等级和比较运算符。
- `EventCondition`：明确保存 `event_id`，并引用正式事件表。
- 后续任务、成就、科技树复用同一条件类型体系。

建议同样分成唯一组表与明细表。

`upgrade_cond_group` 字段为：

- `group_id`：条件组 ID，唯一。
- `building_id`：所属建筑 ID，用于人工检查组号区间。
- `notes`：备注，`editor` 分组。

`TbUpgradeCondition` 推荐保留 `group_id`、`sequence`、`condition` 三个字段，其中 `condition` 为多态 bean。已通过 Luban 4.10.1 最小链路验证，`condition` 可以写成 `world_tree,gte,1`、`event,has,1001` 这类紧凑表达。

如果该实验的 Excel 可读性不足，再采用“按条件族拆分明细表”的方案；不直接把现有弱类型三字段结构定为长期正式结构。

## Schema 元表职责

### __tables__.xlsx

只负责表注册与输入位置：

- `full_name`
- `value_type`
- `read_schema_from_file`
- `input`
- `index`
- `mode`
- `group`
- `comment`
- `output`

普通业务表优先使用 `read_schema_from_file=true`，字段定义直接写在业务 sheet 的 `##var`、`##type`、`##group`、`##` 标题行中。

### __beans__.xlsx

只放跨表复用且确实需要类型约束的复合结构。首批预计至少评估：

- `common.Condition`
- `common.WorldTreeLevelCondition`
- `common.EventCondition`

不为 `catalog`、`upgrade_info` 等普通业务表机械复制 bean 定义。

### __enums__.xlsx

首批预计包含：

- `common.ECompareOperator`
- 多态 bean 仍需要显式类型标识时使用的条件类型枚举

建筑分类、设计状态是否进入 enum，要看它们是否参与运行时逻辑。纯编辑状态不应为了“看起来规范”进入运行时枚举。

## 分组与导出边界

推荐在 `luban.conf` 中至少定义：

- `client`：Godot 正式运行时字段。
- `editor`：策划说明、制作状态和评审字段。

业务表每个正式字段显式填写 `##group`，避免留空后被所有 target 无条件导出。校验阶段可以读取完整源数据；正式生成只选择 `client`。

## Validator 基线

首批正式生成至少检查：

- 建筑 `id` 唯一，且从 1000 开始。
- `building_key` 唯一且非空。
- `building_id+level` 唯一；同一建筑等级连续性另做数据完整性检查。
- `building_id` 必须引用建筑目录。
- `item_id` 必须引用正式物品表。
- 消耗数量必须大于 0。
- 升级天数不得为负数。
- `cost_group_id`、`condition_group_id` 若非空，必须存在对应唯一组表。
- 组号遵循建筑预留区间，例如建筑 1000 从 1000100 开始。
- 条件里的世界树等级、事件 ID 等由具体条件 bean 分别校验。

Luban 内建 `ref`、`range`、`size`、`notDefault` 优先承担字段级校验；“等级连续”“组号属于建筑预留段”等跨行规则通过专门的校验脚本或自定义 validator 补齐。

## 生成契约

当前正式输出暂采用 Luban 内置 `gdscript-json + json`，并确定以下契约：

- CodeTarget 与 DataTarget 必须匹配。
- 代码由 Luban 先生成默认 `schema.gd`，再由 bat 重命名为 `config.gd`。
- 当前 GDScript 模板类名为 `GlobalConfig`。
- Luban 中转输出到 `config/gen/code` 与 `config/gen/json`。
- 最终代码移动到 `scripts/config/config.gd`。
- 最终数据移动到 `data/json/*.json`。
- `scripts/config/config.gd` 与 `data/json/*.json` 都是生成物。

当前 `config/gen.bat` 同时承担校验与生成入口。

## 推荐实施顺序

1. 确认本方案中的目录、双 ID 命名与多态条件方向。
2. 创建 `config`、`config/luban`、`luban.conf`、三个 Schema 元工作簿和 `gen.bat`。
3. 新建最小 `config/tables/item.xlsx`，为 `upgrade_cost.item_id` 提供真实外键目标。
4. 修改 `building.xlsx` 的 Luban 内嵌标题、字段名、分组和现有数据。
5. 用系统临时目录执行首轮生成与校验，报告行数、索引、引用和所有错误。
6. 与 WorldTree-编程线程确定 Godot CodeTarget + DataTarget。
7. 运行 `config/gen.bat`，输出到 `scripts/config/config.gd` 与 `data/json/*.json`。
8. 正式输出与当前手写 Resource 数据核对一致后，再讨论运行时切换与旧手写定义清理。

## 本轮待确认

推荐按本方案继续，重点确认以下三项：

1. 配置源统一放在项目根目录 `config`，Luban 元工程放在 `config/luban`。
2. 建筑同时保留数字 `id` 与字符串 `building_key`，并把升级表外键统一命名为 `building_id`。
3. 升级条件以共享多态 `common.Condition` 为正式方向，先做最小实验再修改业务工作簿。
