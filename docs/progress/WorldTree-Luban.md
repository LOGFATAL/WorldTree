# WorldTree-Luban 进度文档

线程名：WorldTree-Luban  
角色：Luban 配置架构 / 游戏配置策划 / 数值策划 / Excel 配表设计  
最后更新：2026-07-08

## 当前职责边界

- 负责 WorldTree 的配置表结构、字段设计、ID 规划、引用关系、校验规则、数值关系与配表可维护性。
- 理解 Godot 运行时如何消费配置，但不擅自改造 Godot 玩法代码或自定义 Luban CodeTarget/DataTarget 实现。
- 对 Luban 工具目录的调整，以“可验证、可回退、与最终正式管线兼容”为优先，不做拍脑袋式文件删除。

## 当前仓库基线

- 当前业务配置源目录：`config`
- 当前建筑工作簿：`config/tables/building.xlsx`
- 当前物品工作簿：`config/tables/item.xlsx`
- 当前不存在旧 `data/luban`、旧 TSV/TRES/JSON 试验文件、旧 Schema/旧导表脚本
- 当前保留的 Luban 工具目录：`tools/luban`
- 当前正式配置源与最终 Godot 运行时 DataTarget 尚未拍板

## 2026-07-08：Luban 工具目录精简评估

### 用户诉求

- `tools/luban` 中保留了完整 Luban 发布包
- 希望清理 `cpp`、`lua` 等明显与 WorldTree 当前方向无关的模块
- 当前只考虑 Godot / GDScript 方向

### 本次调查结论

1. `tools/luban/bin` 当前是完整发布包，不只是一个简单的 `gdscript` 生成器。
2. Luban 启动时会扫描同目录下的 `Luban*.dll` 并注册行为模块，不能只凭文件名主观删除。
3. `Luban.DataLoader.Builtin.dll` 在反射扫描过程中仍会触及部分非当前业务格式依赖。
4. 其中 `Neo.Lua.dll` 虽然看上去像 Lua 专用依赖，但直接删除后会导致启动失败，因此当前仍应保留。
5. 反过来，多数其他语言 CodeTarget DLL 与对应模板目录，确实可以通过验证后裁掉。

### 本次验证方式

- 未直接修改项目内 `tools/luban/bin`
- 先复制到系统临时目录做裁剪实验
- 使用 `D:/github/luban_examples/Projects/GDScript_json` 对应链路做实际生成验证
- 验证命令链路为：`gdscript-json + json`

### 已验证可行的“当前链路裁剪”

- 完整包体积约：`5,492,881` 字节
- 激进裁剪后体积约：`3,958,409` 字节
- 体积下降约：`1.53 MB`
- 在该裁剪结果下，`gdscript-json + json` 仍能正常完成：
  - schema/code 生成
  - data 导出
  - 内建 validator 执行

### 当前链路下应保留的关键部分

- Luban 主程序与核心：
  - `Luban.exe`
  - `Luban.dll`
  - `Luban.deps.json`
  - `Luban.runtimeconfig.json`
  - `Luban.Core.*`
- Schema / Loader / Validator / Builtin DataTarget：
  - `Luban.Schema.Builtin.*`
  - `Luban.DataLoader.Builtin.*`
  - `Luban.DataValidator.Builtin.*`
  - `Luban.DataTarget.Builtin.*`
- GDScript 相关：
  - `Luban.Gdscript.*`
  - `Templates/gdscript-json/`
- 运行依赖：
  - `CommandLine.dll`
  - `ExcelDataReader.dll`
  - `Neo.Lua.dll`
  - `Newtonsoft.Json.dll`
  - `Scriban.dll`
  - `NLog.dll`
  - `Ude.NetStandard.dll`
  - `YamlDotNet.NetCore.dll`
  - 以及本次验证中仍保留且未继续下探删除的若干通用运行库

### 当前链路下可优先裁掉的部分

- 多语言 CodeTarget DLL：
  - `Luban.Cpp.*`
  - `Luban.CSharp.*`
  - `Luban.Dart.*`
  - `Luban.Golang.*`
  - `Luban.Java.*`
  - `Luban.Javascript.*`
  - `Luban.Lua.*`
  - `Luban.PHP.*`
  - `Luban.Python.*`
  - `Luban.Rust.*`
  - `Luban.Typescript.*`
- 对应模板目录：
  - `Templates/cpp-*`
  - `Templates/cs-*`
  - `Templates/dart-*`
  - `Templates/go-*`
  - `Templates/java-*`
  - `Templates/javascript-*`
  - `Templates/lua-*`
  - `Templates/php-*`
  - `Templates/python-*`
  - `Templates/rust-*`
  - `Templates/typescript-*`
- 额外可裁掉的非当前链路目录：
  - `de/`

### 本次已实际执行

- 已对项目内 `tools/luban/bin` 执行当前链路精简
- 当前保留：
  - 核心主程序与 Core / Schema / Loader / Validator / Builtin DataTarget
  - `Luban.Gdscript.*`
  - `Templates/gdscript-json/`
  - 经过验证仍需要的运行依赖，如 `Neo.Lua.dll`
- 当前已删除：
  - 其他语言 CodeTarget DLL
  - 对应非 GDScript 模板目录
  - `de/`

### 清理后验证结果

- 使用项目内已清理后的 `tools/luban/bin/Luban.exe` 执行官方 `gdscript-json + json` 示例链路
- 结果：
  - 进程退出码：`0`
  - 生成 code 文件：`1`
  - 生成 json 文件：`52`
- 示例中的若干 validator 错误仍然存在，但它们来自官方示例数据本身，与本次目录精简无关，不影响“工具链仍可正常启动、扫描、校验、生成”的结论

## 当前建议

### 建议分两阶段处理

1. 现在如果只是想让工具目录不那么杂，可以做一次“当前验证链路裁剪”。
2. 等 WorldTree 最终确认正式 `CodeTarget + DataTarget` 后，再从 `D:/github/luban` 源码产出真正的 WorldTree 定制精简包。

### 为什么不建议现在把现有包当成最终形态

- 当前验证通过的是 `gdscript-json + json`
- 但项目已明确：最终运行时不希望使用 JSON 作为正式配置数据
- 如果后续改为自定义 `gdscript-resource`、`godot-resource`、`.tres` 或其他方案，最终保留集还会变化
- 因此现在直接把项目内 `tools/luban/bin` 永久删成只剩当前实验链路，不适合作为最终定版方案

## 下一步待确认

- 若用户只想先做“临时瘦身”，我可以按已验证名单清理项目内 `tools/luban/bin`
- 若用户想要“最终正式版精简包”，应先等待 WorldTree-编程线程确认最终 Godot 输出方案，再从 Luban 源码构建发布

## 2026-07-08：正式配置源方案设计

### 已完成

- 复核当前唯一业务工作簿 `docs/buildings/data/building.xlsx`。
- 确认现有 sheet：`readme`、`catalog`、`upgrade_info`、`upgrade_cost`、`upgrade_cond`。
- 对照当前 `DefinitionDb`、建筑定义、第一座正式建筑修复链和数据定义基线，梳理运行时字段与编辑字段边界。
- 新增 `docs/tech/WorldTree-Luban正式配置源方案.md`，形成待确认的正式配置源设计。

### 推荐结论

- 新 Luban 工程放在 `tools/luban/worldtree`，不恢复旧 `data/luban`。
- 人工业务工作簿继续按系统放在 `docs/**/data`。
- 机器生成物统一隔离到新的 `generated/luban/code` 与 `generated/luban/data`。
- 建筑目录同时保留数字 `id` 与字符串 `building_key`；升级表使用明确的 `building_id` 外键。
- `catalog` 中设计状态、备注、系统接口规划等字段归入 `editor`，不进入 Godot 正式运行时。
- `upgrade_cost.item_id` 必须引用新建的正式物品表，不能继续使用未校验的临时值。
- 升级条件正式方向为共享多态 `common.Condition` bean，落盘前先做 Luban 4.x 最小表达实验。
- 正式输出不使用 JSON；目标未确认前，仅允许在系统临时目录做验证输出。

### 当前未执行

- 未修改 `building.xlsx`。
- 未创建 `luban.conf`、`gen.bat`、`check.bat` 或三个 Schema 元工作簿。
- 未创建 `item.xlsx`。
- 未创建任何项目内生成目录或运行时数据。

### 下一步

等待用户确认正式配置源方案。确认后按“元工程 -> 最小物品表 -> 建筑工作簿 -> 校验”的顺序实施，并在修改 XLSX 前逐项说明涉及的 sheet、字段和数据。

## 2026-07-08：首轮正式 Luban 源工程实施

### 已创建

- `tools/luban/worldtree/luban.conf`
- `tools/luban/worldtree/check.bat`
- `tools/luban/worldtree/Datas/__tables__.xlsx`
- `tools/luban/worldtree/Datas/__beans__.xlsx`
- `tools/luban/worldtree/Datas/__enums__.xlsx`
- `docs/items/data/item.xlsx`

### 已修改

- `docs/buildings/data/building.xlsx`

### 本次表结构

- `item.TbItem`：4 行，正式物品/资源 ID 从 1000 开始。
- `building.TbBuilding`：7 行。
- `building.TbBuildingLevel`：8 行，联合主键 `building_id+level`。
- `building.TbUpgradeCostGroup`：3 行，唯一消耗组。
- `building.TbUpgradeCost`：6 行，联合主键 `group_id+item_id`。
- `building.TbUpgradeConditionGroup`：2 行，唯一条件组。
- `building.TbUpgradeCondition`：3 行，联合主键 `group_id+sequence`。

### 重要实现结论

- Luban `list` 表的索引需要唯一，不能把重复的 `group_id` 作为普通可重复索引用于 `ref`。
- 因此正式结构增加 `upgrade_cost_group` 与 `upgrade_cond_group` 两张唯一组表。
- 升级主表引用唯一组表，消耗/条件明细表再用联合主键表达组内明细。
- `common.Condition` 多态 bean 已通过最小链路验证；当前业务表内写法为 `world_tree,gte,1`、`event,has,1001`。
- 旧临时 `item_id` 100/101/200/300 已映射为正式物品 ID 1000/1001/1002/1003。

### 校验结果

- 执行入口：`tools/luban/worldtree/check.bat`
- 临时输出目录：`%TEMP%/worldtree-luban-check`
- Luban 进程退出码：`0`
- 临时 code 文件：1 个
- 临时 JSON 文件：7 个
- 项目内未生成 JSON、GDScript 或旧管线目录。

### 唯一性检查

- `item.id`：无重复。
- `building.id`：无重复。
- `building.building_key`：无重复。
- `building_id+level`：无重复。
- `upgrade_cost_group.group_id`：无重复。
- `upgrade_cost.group_id+item_id`：无重复。
- `upgrade_cond_group.group_id`：无重复。
- `upgrade_cond.group_id+sequence`：无重复。

### 当前 ref 错误

这些错误来自当前验证数据尚未补齐，不是 Luban 工程结构错误。

- `upgrade_info.cost_group_id` 缺少对应消耗组：`1000103`、`1000104`、`1000105`、`1001100`、`1002100`。
- `upgrade_info.condition_group_id` 缺少对应条件组：`1000102`、`1000103`、`1000104`、`1000105`、`1001100`、`1002100`。

### 下一步

- 由用户决定是先补齐这些升级消耗/条件组，还是把尚未设计的 `cost_group_id` / `condition_group_id` 暂时置为 0。
- 正式运行时输出仍等待 Godot CodeTarget + DataTarget 决策；当前 `check.bat` 只用于临时校验。

## 2026-07-08：配置源迁移到根目录 config

### 用户决策

- `docs` 应专注保存文档，不再混放可被 Luban 消费的业务配置源。
- 项目根目录新增 `config`，统一保存人工配置源与 WorldTree Luban 工程。

### 当前结构

```text
config/
├── README.md
├── check.bat
├── building.xlsx
├── item.xlsx
└── luban/
    ├── luban.conf
    ├── __tables__.xlsx
    ├── __beans__.xlsx
    └── __enums__.xlsx
```

### 已同步

- `config/luban/luban.conf` 的 `dataDir` 改为 `..`。
- `config/luban/__tables__.xlsx` 的输入路径改为 `building.xlsx` 与 `item.xlsx`。
- `config/check.bat` 改为从 `config` 入口执行。
- 当前文档入口更新为 `config/building.xlsx` 与 `config/item.xlsx`。

## 2026-07-08：XLSX 中文问号修复

### 问题原因

- 首轮写入 XLSX 时，Python 脚本通过 PowerShell 管道接收中文源码。
- 当前 PowerShell 管道编码导致中文字面量被降级成 `?` 后再写入 Excel。
- 因此问题不是 Excel 显示字体，也不是 Luban 格式要求，而是文件内容实际写成了问号。

### 修复结果

- 已用 UTF-8 管道重新写入所有受影响的 XLSX 中文单元格。
- 已扫描以下工作簿，连续问号残留数均为 `0`：
  - `docs/items/data/item.xlsx`
  - `docs/buildings/data/building.xlsx`
  - `tools/luban/worldtree/Datas/__tables__.xlsx`
  - `tools/luban/worldtree/Datas/__beans__.xlsx`
  - `tools/luban/worldtree/Datas/__enums__.xlsx`
- 已重新执行 `tools/luban/worldtree/check.bat`，Luban 链路仍可运行。
- 当前剩余错误仍是升级主表引用未补齐的消耗/条件组，与中文修复无关。

## 2026-07-08：XLSX 视图与格式复原

### 问题原因

- 首轮生成工作簿时，为了让标题区更醒目，设置了冻结窗格、标题底色、加粗和换行。
- 这些格式影响用户手工配表体验，尤其是冻结列和网格线观感。

### 修复结果

- 已取消所有配置 XLSX 的冻结窗格。
- 已打开所有 sheet 的网格线显示。
- 已移除首轮写入的底色、边框、加粗和换行格式，恢复普通表格观感。
- 已重新执行 `config/check.bat`，Luban 链路仍可运行。
- 当前剩余错误仍是升级主表引用未补齐的消耗/条件组，与视图修复无关。

## 2026-07-08：生成 GDScript 文件名改为可配置

### 结论

- 当前继续使用 Luban 内置 `gdscript-json + json` 链路。
- Luban 内置 GDScript target 会先生成默认 `schema.gd`。
- `config/check.bat` 现在通过 `GENERATED_GDSCRIPT_FILE` 变量在生成后执行重命名。
- 当前变量值为 `config.gd`。

### 验证结果

- 执行 `config/check.bat` 后，临时代码目录中最终保留：`%TEMP%/worldtree-luban-check/code/config.gd`。
- Luban 日志仍会出现 `[new] .../schema.gd`，这是重命名前的内置生成行为。
- 当前剩余错误仍是升级主表引用未补齐的消耗/条件组，与文件名重命名无关。

## 2026-07-08：生成输出迁移到 scripts/config

### 用户决策

- 生成的 GDScript 与 JSON 放到项目脚本目录下的 `scripts/config`。
- 目录结构为 `scripts/config/config.gd` 与 `scripts/config/json/*.json`。
- Luban 工具本体已从 `tools/luban/bin` 上移到 `tools/luban`。
- GDScript 模板类名使用 `GlobalConfig`。

### 已同步

- `config/check.bat` 的 `LUBAN_EXE` 改为 `tools/luban/Luban.exe`。
- `config/check.bat` 的输出根目录改为 `scripts/config`。
- 为避免 Luban 清理 code 输出目录时误删 JSON，实际 code 临时输出到 `scripts/config/_code`，再由 bat 移动为 `scripts/config/config.gd` 并删除 `_code`。
- `tools/luban/Templates/gdscript-json/schema.sbn` 的 `class_name` 改为 `GlobalConfig`。

### 验证结果

- 执行 `config/check.bat` 后生成：
  - `scripts/config/config.gd`
  - `scripts/config/json/building_tbbuilding.json`
  - `scripts/config/json/building_tbbuildinglevel.json`
  - `scripts/config/json/building_tbupgradecost.json`
  - `scripts/config/json/building_tbupgradecostgroup.json`
  - `scripts/config/json/building_tbupgradecondition.json`
  - `scripts/config/json/building_tbupgradeconditiongroup.json`
  - `scripts/config/json/item_tbitem.json`
- `scripts/config/config.gd` 当前包含 `class_name GlobalConfig`。
- 当前剩余错误仍是升级主表引用未补齐的消耗/条件组，与输出目录调整无关。

## 2026-07-08：生成总表类名改为 ConfigTables

### 问题原因

- GDScript 模板中的总表类名来自 Luban target 的 `topModule + manager`。
- 原配置为 `topModule=world_tree`、`manager=WorldTreeAllTables`，因此生成了 `WorldTreeWorldTreeAllTables`。

### 修复结果

- `config/luban/luban.conf` 中 `all` target 改为 `manager=ConfigTables`、`topModule=""`。
- 同步调整 `client` target 为 `ConfigTables`，`editor` target 为 `EditorConfigTables`。
- 重新执行 `config/check.bat` 后，`scripts/config/config.gd` 中生成 `class ConfigTables`。
- 当前调用方式应使用 `GlobalConfig.ConfigTables.new(loader)`。

## 2026-07-08：gen.bat、tables 目录与 ConfigDb Autoload

### 用户决策

- `check.bat` 改名为 `gen.bat`。
- 人工配置源统一放入 `config/tables`。
- Luban 中转输出放入 `config/gen/code` 与 `config/gen/json`。
- 最终 GDScript 放入 `scripts/config/config.gd`。
- 最终 JSON 放入 `data/json/*.json`。
- 新增独立 `ConfigDb` Autoload，不直接并入 `DefinitionDb`。

### 已执行

- `config/check.bat` 已重命名为 `config/gen.bat`。
- `config/building.xlsx` 已移动到 `config/tables/building.xlsx`。
- `config/item.xlsx` 已移动到 `config/tables/item.xlsx`。
- `config/luban/__tables__.xlsx` 的输入路径已改为 `tables/building.xlsx` 与 `tables/item.xlsx`。
- `config/gen.bat` 已改为调用 `tools/luban/Luban.exe`。
- `config/gen.bat` 会先生成到 `config/gen/code` 与 `config/gen/json`，再移动到最终目录。
- 新增 `autoload/config_db.gd`。
- `project.godot` 已注册 Autoload：`ConfigDb="*res://autoload/config_db.gd"`。

### 当前生成结果

- `scripts/config/config.gd`
- `data/json/building_tbbuilding.json`
- `data/json/building_tbbuildinglevel.json`
- `data/json/building_tbupgradecost.json`
- `data/json/building_tbupgradecostgroup.json`
- `data/json/building_tbupgradecondition.json`
- `data/json/building_tbupgradeconditiongroup.json`
- `data/json/item_tbitem.json`

### ConfigDb 行为

- `ConfigDb` 在 `_ready()` 中默认调用 `reload_config()`。
- `reload_config()` 创建 `GlobalConfig.ConfigTables.new(Callable(self, "_load_json_table"))`。
- `_load_json_table()` 从 `res://data/json/<table>.json` 读取 JSON。
- 当前 `DefinitionDb` 未改动，后续逐表迁移时再决定是否由 `DefinitionDb` 调用 `ConfigDb` 或合并职责。

### 验证结果

- 已执行 `config/gen.bat`，退出码为 `0`。
- 生成文件位置符合预期。
- 当前剩余错误仍是升级主表引用未补齐的消耗/条件组，与目录和 Autoload 调整无关。

## 2026-07-09：新增编辑期枚举下拉同步工具

### 决策

- 下拉同步属于编辑期工具，不绑定到 `gen.bat`。
- 使用 `config/sync.bat` 手动刷新业务表下拉。
- 使用 `config/sync.py` 读取 `config/luban/__enums__.xlsx`，并识别业务表合法 `##` 注释行中的 `enum=枚举名` 标记。
- 下拉源写入业务工作簿内部隐藏 sheet `_dropdown`，避免 WPS 对跨工作簿数据有效性的限制。
- 下拉范围从当前 sheet 的 A 列第一个空白行开始，例如 `upgrade_cond!D8:D1000`。

### 当前验证

- `config/tables/building.xlsx` 的 `upgrade_cond` sheet 已识别：
  - `D8:D1000 <- CondType`
  - `E8:E1000 <- CondOpt`
- 已通过 WPS COM 写入下拉验证，可在工作簿打开时同步。
- 修改 `enum=` 标记或 `__enums__.xlsx` 后，应先保存工作簿，再运行 `config/sync.bat`。
