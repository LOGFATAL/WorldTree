# Godot 4.7 与 Luban 开发避坑手册

本文是 WorldTree 当前编程与配置工作的长期约束文档，用于避免聊天上下文变长后重复踩坑。它记录 Godot 4.7 的版本规则、Luban 正式配置流程、当前架构边界、验证方法和已经发生过的真实问题。

本文不是历史进度记录。已经迁移到 Luban 的系统，以本文、当前代码和 `WorldTree-Luban正式配置源方案.md` 为准；旧进度文档与旧 `.tres + DefinitionDb + Router` 说明只用于理解迁移历史。

## 一、权威来源与版本规则

### 1. Godot 版本固定为 4.7

- 当前工程以 Godot 4.7 stable 为开发和验证基线。
- 涉及编辑器菜单、Inspector 属性、节点行为、GDScript API 或引擎限制时，优先查阅官方 `en/4.7` 文档。
- 不使用 `latest` 文档替代 4.7 文档，因为 `latest` 可能已经指向后续开发版本。
- 不凭 Godot 3.x、4.0 至 4.6 的旧菜单记忆指导操作。
- 当官方文档、编辑器实际界面和旧项目文档不一致时，以 4.7 官方文档与当前编辑器行为为准。

常用官方文档：

- [Control 锚点与偏移](https://docs.godotengine.org/en/4.7/tutorials/ui/size_and_anchors.html)
- [GUI Container](https://docs.godotengine.org/en/4.7/tutorials/ui/gui_containers.html)
- [Control 类参考](https://docs.godotengine.org/en/4.7/classes/class_control.html)
- [Autoload](https://docs.godotengine.org/en/4.7/tutorials/scripting/singletons_autoload.html)
- [信号](https://docs.godotengine.org/en/4.7/getting_started/step_by_step/signals.html)

### 2. 教学时的描述规则

- 优先给出节点类型、属性英文名和代码写法，减少对中文翻译菜单路径的依赖。
- 必须描述编辑器操作时，先核对 Godot 4.7 的实际入口。
- 若某个界面名称可能受语言或布局影响，应同时说明它控制的属性，而不是只写“点击某菜单”。
- 对不确定的 4.7 行为先验证，再给出结论，不把推测写成操作步骤。

### 4. 编程执行纪律

WorldTree 编程任务同时遵循本机 `karpathy-guidelines` skill：

- **Think Before Coding**：实现前明确关键假设、歧义和取舍，不静默替用户作出影响行为的决定。
- **Simplicity First**：只实现当前验收需要的最小生产化改动，不提前堆叠未被需求使用的通用框架。
- **Surgical Changes**：只修改与当前目标直接相关的文件；无关问题只记录，不顺手格式化、重构或清理。
- **Goal-Driven Execution**：先定义可验证目标，完成后执行对应 Godot、测试、文档引用和 Git diff 检查。

该 skill 是工程纪律增强，不覆盖项目技术基线。发生冲突时按以下优先级判断：

```text
当前用户确认的需求
→ 当前代码和正式技术基线
→ 当前需求文档
→ 历史进度记录或旧线程同步
```

物品、设施、配方、存储和加工系统统一使用 `Luban + ConfigDb + 领域 Repo`。旧 `.tres + DefinitionDb` 业务定义路线已经完全退役，只能在历史进度和冻结设计的删除记录中出现，不得重新用于新功能。

### 3. 场景编辑教学规范

用户具备一定代码基础，但仍在学习 Godot 场景树、Control 和各种 Container。以后指导创建或修改场景时，不能只给节点树和最终属性，必须逐个说明：

1. **节点名称**：场景树中建议使用的名称，例如 `PanelMargin`。
2. **节点类型**：明确它是 `Control`、`PanelContainer`、`MarginContainer`、`VBoxContainer`、`Label` 或其他具体类型。
3. **节点作用**：说明它在当前场景中承担背景、边距、排版、输入、显示还是运行时逻辑。
4. **选择理由**：说明为什么选这个节点，而不是功能相近的另一个节点。
5. **父子关系**：说明为什么挂在这个父节点下，以及父 Container 会怎样影响它的位置和尺寸。
6. **创建方法**：说明是在场景树中添加子节点、实例化已有场景，还是给现有节点挂脚本。
7. **设置位置**：按照 Godot 4.7 当前界面说明属性位于 Inspector 的哪个分组，或位于 2D 视口的哪个工具菜单。
8. **具体设置值**：列出需要修改的属性名、目标值和保持默认的关键选项。
9. **操作结果**：说明正确设置后，场景树、2D 视口或运行画面应出现什么变化。
10. **常见误区**：特别说明 Container 自动布局、锚点与 offsets、尺寸标志、鼠标过滤和继承场景限制。

场景步骤推荐使用以下格式：

```text
节点名称：ContentMargin
节点类型：MarginContainer
父节点：FacilityPanel
作用：给面板内容提供统一内边距。
选择理由：MarginContainer 使用主题常量管理四周边距，比添加空白 Control 更稳定。
创建位置：场景树选中 FacilityPanel，添加子节点 MarginContainer。
设置位置：Inspector -> Theme Overrides -> Constants。
设置内容：Margin Left/Top/Right/Bottom = 16。
预期结果：内部内容与面板边缘保持 16 像素距离。
```

若一个步骤包含多个子节点，还必须先给出完整节点树，再按照从父到子的顺序逐个解释，不能省略“它是什么类型”和“为什么存在”。

## 二、Godot 4.7 UI 规则

### 1. Control 的布局由锚点和偏移共同决定

- `anchor_left/top/right/bottom` 决定控件边缘相对父 `Control` 的比例位置。
- `offset_left/top/right/bottom` 表示相对锚点的像素偏移。
- Godot 4.7 的锚点预设位于 2D 视口工具栏的 Anchor 菜单中。工具栏较窄时通常只显示一个锚点图标和下拉箭头，不显示 `Anchor` 文字。
- `Full Rect` 位于锚点预设 4×4 图标网格的右下角；`Bottom Right` 位于第三行第三列。
- 当前项目使用的 Godot 4.7 Inspector 已把旧版单独显示的 `Anchor Points/Anchor Offsets` 收进统一布局编辑方式。界面只显示 `Layout Mode`、`Anchors Preset` 和 `Layout -> Transform` 的 `Position/Size` 时，直接通过 Position 与 Size 调整矩形；底层 `.tscn` 仍会保存 anchors 与 offsets。
- 例如父控件为 `64x64`，子控件使用 `Full Rect` 并需要四周留 6 像素时，设置 `Transform.Position = (6, 6)`、`Transform.Size = (52, 52)`。
- Inspector 搜索框匹配当前编辑器语言显示的属性名，但某个旧版属性即使出现在官方教程截图中，也可能已经不再以同名字段出现在 4.7 Inspector。遇到这种情况以当前 4.7 编辑器实际界面为准。
- 全屏 UI 根节点通常使用铺满父节点的锚点预设；具体内容再交给 Container 排版。

### 2. Container 子节点不能手动摆放

只要一个 `Control` 是 `Container` 的直接子节点，它的位置和尺寸就由父 Container 负责：

- 手动修改位置、尺寸或 offsets 可能立即被覆盖。
- 窗口尺寸变化或布局刷新时，Container 会重新计算子节点布局。
- 这不是编辑器故障，而是 Container 的设计行为。

因此：

- 需要自动排版的内容放入 `VBoxContainer`、`HBoxContainer`、`GridContainer` 等节点。
- 需要自由定位的控件不要作为 Container 的直接子节点。
- 不要一边使用 Container，一边试图用拖拽坐标精确摆放它的直接子节点。

### 3. Container 子节点使用尺寸标志

Container 子节点的主要布局工具是水平和垂直 sizing flags：

- `Fill`：填满父 Container 分配的区域。
- `Expand`：参与分配剩余空间。
- `Shrink Begin/Center/End`：不填满时向指定方向收缩。
- `Stretch Ratio`：多个 Expand 子节点分配剩余空间时的比例。

常见节点职责：

- `PanelContainer`：绘制一个 `StyleBox` 背景，并扩展内部子控件。
- `MarginContainer`：通过主题常量提供内边距，不靠手动空白节点撑开。
- `VBoxContainer` / `HBoxContainer`：纵向或横向排列。
- `GridContainer`：按 `columns` 列数排列子节点。
- `CenterContainer`：将子节点居中。

### 4. 鼠标过滤需要主动检查

`Control.mouse_filter` 会影响鼠标事件是否被控件接收、拦截或穿透。出现“按钮点不到”“透明面板挡住场景输入”时，应先检查：

- `MOUSE_FILTER_STOP`：接收并阻止事件继续传递。
- `MOUSE_FILTER_PASS`：接收后允许按规则继续传播。
- `MOUSE_FILTER_IGNORE`：忽略鼠标事件。

纯装饰 Control 通常不应无意中挡住下层交互。

## 三、Autoload 与信号

### 1. Autoload 的实际工作方式

- Autoload 脚本若继承 `Node`，Godot 会在普通场景之前实例化它。
- 实例会被加入根 Viewport 下，顺序与 `project.godot` 中的 Autoload 顺序一致。
- Autoload 适合跨场景、全局唯一、需要持续存在的有状态服务。
- Autoload 并不是语言层面不可创建第二份实例的严格单例。
- 不应对 Autoload 调用 `free()` 或 `queue_free()`。

适合放入 Autoload 的内容：

- `ConfigDb`：全局配置加载与领域 Repo 入口。
- `InteractionService`：全局交互解析与分发。
- `UiStateService`：跨世界场景与 UI 层传递当前面板状态。
- `GameLog`：统一日志入口。

不适合直接放入 Autoload 的内容：

- 某个具体净水器节点。
- 某张地图专属的视觉节点。
- `ProcessingPanel` 这类需要参与当前 UI 树布局的实际界面。

具体面板应放在 `Main/UiRoot` 一类 UI 场景树下，由 Autoload 服务保存状态并发出打开或关闭通知。

### 2. Autoload 名称与 class_name 不要重名

Godot 4.7 会把 Autoload 名称与 `class_name` 都放入全局命名空间。已经注册为 `ConfigDb` 的 Autoload 脚本，不要再写 `class_name ConfigDb`，否则会出现全局名称冲突。

### 3. 信号必须存在明确连接关系

Godot 4 中信号是一等对象，推荐显式连接：

```gdscript
some_node.some_signal.connect(_on_some_signal)
```

发出信号：

```gdscript
some_signal.emit(argument)
```

信号不会自动寻找名字相似的函数。排查“信号发了但没反应”时，按顺序确认：

1. 信号是否真的执行了 `emit()`。
2. `.connect()` 是否执行成功。
3. 接收节点是否仍在场景树中。
4. 回调形参与信号形参是否匹配。
5. 是否重复连接或连接到了错误实例。

外部编辑器不一定能可靠生成编辑器连接信号时自动创建的回调代码，因此关键连接应能在脚本或场景连接信息中明确追踪。

### 4. UiStateService 保存完整 InteractionCtx

设施面板不仅需要设施节点，还需要本次交互的完整上下文：

- `actor`：谁发起了交互，后续需要访问玩家背包。
- `facility_comp`：设施 ID、等级和实例身份。
- `action_target`：本次动作真正操作的运行时组件或控制器。
- `slot/cmd`：本次交互入口。

因此 `UiStateService` 应传递完整 `InteractionCtx`，不能只保存一个 target 节点。

## 四、Luban 正式配置流程

### 1. 当前目录职责

```text
config/
├── tables/                  # 人工维护的业务 Excel
├── luban/                   # Luban Schema 元表与 luban.conf
│   ├── __tables__.xlsx
│   ├── __beans__.xlsx
│   └── __enums__.xlsx
├── sync.bat                 # 刷新 Excel 枚举下拉
└── gen.bat                  # 校验并生成正式配置

scripts/config/config.gd     # Luban 生成的 GDScript 类型与读取代码
data/json/*.json             # Luban 生成的运行时配置数据
```

标准操作顺序：

1. 在 `config/tables/*.xlsx` 修改业务数据。
2. 修改枚举或下拉标记后，保存并关闭相关 Excel，再运行 `config/sync.bat`。
3. 保存配置表，运行 `config/gen.bat`。
4. Luban 完成 Schema 解析、引用检查、validator 校验和生成。
5. Godot 通过 `ConfigDb` 加载 `scripts/config/config.gd` 与 `data/json/*.json`。

### 2. 生成文件不能手改

以下内容属于生成物：

- `scripts/config/config.gd`
- `data/json/*.json`

规则：

- 不直接修复生成代码中的类型、缩进或字段。
- 需要改变生成结构时，修改 Luban Schema、模板或业务源表后重新生成。
- 生成文件被下一次 `gen.bat` 覆盖是正常行为。
- 业务代码通过 Repo 查询，不依赖生成文件内部的冗长类型细节。

### 2.1 设计评审的配表边界

功能设计评审只冻结业务数据合同：是否需要配置、每条记录表达什么、必须有哪些字段、字段语义和业务约束。设计文档可以给出示例数据，但不负责规定 Luban Bean、表名、sheet、列布局、分组标题、`read_schema_from_file`、生成类型或具体 Excel 录入步骤。

Luban 的实际落地方式由用户按项目现有业务表惯例配置。实现阶段以已保存且能够成功生成的磁盘配置为准，再由编程任务适配生成类型、Repo 和测试。只有实际生成合同与已冻结的业务字段语义冲突时，才重新进入设计评审；纯配表形式差异不修改功能设计。

### 3. 为什么 JSON 生成物仍进入 Git

虽然 Excel 是人工源，但生成 JSON 具有 Git 可读差异：

- 代码评审可以看到数值和结构变化。
- 能发现误生成、漏表或大范围异常改动。
- 新机器拉取项目后拥有与提交一致的运行时数据。

Excel、Schema 元表、生成 GDScript 和生成 JSON 应在同一个通过验证的提交中保持一致。

## 五、Luban 已遇到的真实问题

### 1. 新表必须注册到 __tables__.xlsx

只在业务工作簿中新增 sheet 不够。新表必须在 `config/luban/__tables__.xlsx` 注册，否则可能出现：

- Luban 本身执行成功。
- 生成代码里没有对应 `Tb*`。
- `data/json` 中也没有对应文件。

曾经遗漏 `TbProcessing` 注册，结果加工表完全没有进入生成结果。

### 2. Bean 字段名与业务表嵌套字段必须一致

Luban 依赖 Schema 名称匹配。重命名 bean 字段后，所有引用该 bean 的业务表头也要同步修改。只改一侧会导致解析失败或生成结构与预期不一致。

### 3. read_schema_from_file 的边界

当前业务表使用从文件读取 Schema 的方式时：

- 业务 sheet 表头定义该行记录本身。
- 多处复用的嵌套结构放在 `__beans__.xlsx`。
- 枚举放在 `__enums__.xlsx`。
- 表的注册与索引信息放在 `__tables__.xlsx`。

不要把所有结构都塞进业务 sheet，也不要为每个只有一次使用的简单字段过度创建 bean。

### 4. __beans__.xlsx 的表头结构不能随意破坏

`*fields` 等分组表头依赖正确的合并单元格与列结构。视觉上相似但没有正确合并的表头，可能导致 Luban 无法识别字段组。

修改元表前应保留其结构样式，并在修改后立刻运行生成验证。

### 5. Excel 嵌套 map 与 array 不一定能直接组合

直接配置 `map<string,array<Bean>>` 时，曾出现 `$key` 污染嵌套数据的问题。当前设施存储使用包装 bean：

```text
StorageLevelInfo
└── storages: map<string, StorageGroupInfo>
    └── StorageGroupInfo.slots: array<StorageSlotInfo>
```

包装层不是为了增加业务复杂度，而是为了：

- 适配 Luban Excel 的多行数组录入。
- 避免 map key 混入数组元素。
- 给存储组未来的访问规则等字段保留扩展位置。

### 6. 生成类型名会随表全名变化

修改表命名空间、完整表名或顶层模块后，生成类型和访问入口可能改变，例如：

- `CommonTbItem`
- `CommonItem`
- `_tables.TbItem`

Repo 是隔离变化的边界。生成后必须检查并更新 Repo，业务组件不应散落使用这些生成类型入口。

### 7. Excel 辅助公式不能作为 Luban 运行时依赖

跨工作簿 `XLOOKUP` 曾在脚本处理或兼容环境中产生 `#NAME?`。被忽略的中文说明列可以服务人工阅读，但：

- Luban 需要的正式字段不能依赖不稳定的外部工作簿公式。
- 用于生成的 ID、枚举和引用必须保存在 Luban 可直接读取的列中。
- 辅助公式失效不应改变正式配置含义。

### 8. Excel 文件占用

Excel 打开工作簿时，脚本可能无法替换或保存文件，并产生 `~$*.xlsx` 锁文件。运行会修改工作簿的脚本前：

1. 保存工作簿。
2. 关闭相关 Excel 窗口。
3. 确认临时锁文件消失。
4. 再执行同步或生成脚本。

### 9. 中文编码

曾使用不恰当的 PowerShell 文本管线处理含中文文件，结果实际内容被写成了 `?`。注意：

- 不要只看控制台显示判断文件是否损坏。
- PowerShell 读取中文文本时明确使用 `-Encoding utf8`。
- 修改 XLSX 应使用支持工作簿格式与 Unicode 的库，不把二进制工作簿当文本处理。
- 控制台乱码可能只是显示编码问题；先用 UTF-8 方式重新读取文件确认。

### 10. 不按文件名主观精简 Luban 工具

Luban 运行时会通过依赖和扫描注册模块。看似属于 C++、Python、Lua 的 DLL 不一定能仅凭名字判断为无用。精简工具包必须：

- 从可运行的固定版本开始。
- 每轮只删一组并完整执行生成验证。
- 检查 Schema、CodeTarget、DataTarget 和 validator 是否仍能加载。
- 最终若要极简发布包，优先从 Luban 源码构建专用版本。

### 11. 不直接魔改生成类型

Luban 当前的 GDScript JSON 生成代码中，部分嵌套容器会表现为普通 `Dictionary`，`Dictionary.get()` 因而返回 `Variant`。业务边界可以使用 `as GlobalConfig.SomeType` 明确取回类型，但不要直接在生成文件中把所有容器替换成强类型 Dictionary。

若要让生成容器、`get()` 返回值和反序列化逻辑都具备完整静态类型，需要同时保证：

- Schema 能表达目标键值类型。
- GDScript 模板生成正确的类型声明。
- JSON 反序列化阶段把 Variant 转换为对应 bean。
- 所有表和嵌套容器都通过回归验证。

这通常不只是改一行 `schema.sbn`。在没有建立并维护自定义 CodeTarget 前，通过 Repo 隔离生成代码更可靠。

同理，不要全局把 Luban 生成的 `String` 替换成 `StringName`。配置加载边界使用 String，运行时高频稳定标识可由 Repo 或组件转换成 StringName。

## 六、ConfigDb 与运行时架构约束

### 1. ConfigDb 只负责加载和提供领域入口

当前结构：

```text
ConfigDb
├── _tables                 # Luban 生成的完整表，仅内部持有
├── item: ItemConfigRepo
├── recipe: RecipeConfigRepo
└── facility: FacilityConfigRepo
```

业务代码通过领域 Repo 查询配置：

```gdscript
var recipe := ConfigDb.recipe.get_recipe(recipe_id)
var slots := ConfigDb.facility.get_storage_slots(facility_id, level, &"input")
```

不要让每个组件直接理解 `_tables.TbXxx.get_item()`、生成类名和嵌套 Dictionary 的细节。

### 2. 静态配置与动态状态分开校验

Luban 和配置加载阶段负责静态错误：

- ID 引用是否存在。
- 数值范围是否合法。
- 必填字段是否缺失。
- 数组或 bean 结构是否完整。

运行时负责动态状态：

- 玩家当前是否有足够物品。
- 输出槽当前是否有空间。
- 设施是否正在运行。
- 当前交互者是否具备所需组件。

不要在每次运行时操作中重新完整验证一份已经由 Luban 验证的静态表。

### 3. assert 的使用边界

`assert(condition, message)` 的含义是：条件成立时继续，条件不成立时报告断言失败。

导出 Release 构建可能移除断言及其条件表达式，因此 `assert()` 内部严禁执行扣除物品、写入状态、发放产出、连接信号等具有副作用的操作。

错误写法：

```gdscript
assert(container.try_remove_item(item_id, amount), "物品扣除失败。")
```

正确写法：

```gdscript
var removed := container.try_remove_item(item_id, amount)
assert(removed, "物品扣除失败。")
```

第一行负责正式业务行为，在 Debug 和 Release 中都会执行；断言只负责验证这个已经发生的行为是否符合事务不变量。

适合断言：

- 配置引用了不存在的配方。
- 组件被错误装配，必需依赖为 null。
- `can_*` 预检通过后，同一事务内的写入却失败。

不适合断言：

- 玩家背包已满。
- 玩家原料不足。
- 设施正忙。

这些都是正常业务拒绝，应返回 `SystemResult.failure()`。断言不能替代导出版本中的业务错误处理。

### 4. can_execute 与 execute

- `can_execute(ctx)`：无副作用预检，用于靠近提示、按钮状态和正式执行前检查。
- `execute(ctx)`：真正执行，并再次检查可能在两次调用之间变化的动态状态。

预检不能扣物品、改状态或发放产出。重复检查动态状态不是浪费，而是防止预检后状态发生变化。

### 5. 显式依赖，不遍历场景树猜测

- `InteractableComp.action_target` 明确指定动作服务对象。
- `ProcessingComp` 显式持有 `FacilityComp`、input 容器和 output 容器。
- 不使用“向父节点一直查找某类型”作为常规依赖注入方式。
- 场景结构变化时，显式引用更容易在 Inspector 和断言中发现错误。

### 6. GameLog 与 SystemResult 不能合并

- `SystemResult`：把一次操作成功或失败及数据返回给调用者。
- `GameLog`：记录开发、诊断和运行观察信息。

它们职责不同，但也不应机械地重复同一条信息。例如：

```gdscript
GameLog.info(..., "采集完成。", changes)
return SystemResult.success("采集完成。", changes)
```

若没有额外诊断价值，就只返回结果；需要记录跨系统故障、异常配置或重要状态时再写日志。

### 7. ItemContainerComp 是统一运行时容器

玩家、设施和嫩枝小人可以共用 `ItemContainerComp`，差异由配置出的 `ItemSlot` 决定：

- 玩家槽位通常使用物品 `max_stack`。
- 设施槽位可通过 `max_stack > 0` 覆盖该槽容量。
- `max_stack == 0` 表示使用物品默认堆叠上限。
- 固定输入、输出或燃料槽通过稳定 `slot_id` 和存储组表达。
- 当前不再使用抽象 `StorageMode`；槽位数组本身就是设施布局。

### 8. ProcessingComp 的边界

`ProcessingComp` 负责一次加工周期：

- 查询设施等级支持的配方参数。
- 检查并扣除输入。
- 推进加工时间。
- 写入输出。
- 处理 `IDLE`、`RUNNING`、`BLOCKED_OUTPUT` 状态。

`batch_size` 表示设施每个周期同时处理多少份配方，不是 UI 的 `x1/x5/x10/无限` 重复次数。重复生产属于未来的队列或控制器层。

设施的 `PRIMARY` 交互统一用于 `OPEN` 面板。选择配方和开始生产发生在面板内，不把世界交互直接映射成 `PROCESS`。

### 9. Handler、Dispatcher 与旧 Router 的边界

- Handler 实现某一类动作的 `can_execute(ctx)` 与 `execute(ctx)`。
- Dispatcher 根据配置中的动作枚举选择对应 Handler。
- Dispatcher 应按领域维持清晰职责，不建立一个容纳游戏所有消息的巨型 Dispatcher。
- 已迁移的新交互直接由 Luban 配置动作，不再先把 `interaction_id` 翻译成另一个 `action_id`。
- 旧 `InteractionRouter` 已随历史交互链删除；当前交互只能通过 `InteractableComp -> InteractionService -> Dispatcher -> Handler` 进入。

### 10. 代码实现审查规则

- 不为每个公开成员机械增加无业务价值的 getter；需要只读、校验、延迟计算或隐藏实现时再封装。
- 不为一行返回值反复创建 `_fail()`、`_make_failure()` 等同义辅助函数。
- 不同时写入完全相同的 `GameLog` 和 `SystemResult`，除非日志包含调用者拿不到的诊断上下文。
- 不为了“看起来通用”提前增加没有消费者的抽象层。
- 不对 Luban 已保证的静态数据在每次运行时执行中重复完整扫描。
- 对需要原子性的多物品事务，可以先构建执行计划；简单单项操作不强制套用计划对象。
- 避免为了检查一次、执行一次而无条件遍历大型数组两遍；静态合法性放到生成期，运行时只计算真正需要的容量与数量。
- `can_execute()` 应尽早发现玩家缺少容器、背包已满等可预见拒绝，让提示和按钮状态准确；`execute()` 仍需复查动态状态。
- 文件名、类名和领域术语优先采用行业常见、项目一致且足够短的命名，例如 `InteractableComp`、`ProcessingComp`、`CollectHandler`。
- 手写 GDScript 的信号、成员、函数和形参都使用简短中文注释。
- 完整语句按制表符展开为四个空格后不超过 120 字符时保持单行，不保留仅用于换行的括号和缩进。
- 结构化字典、数组和匿名函数体可以为层次清晰而保留多行；Luban 生成脚本不执行手工格式整理。

## 七、场景与继承场景常见问题

### 1. 继承场景的节点不能随意删除

继承自旧场景的节点属于父场景结构：

- 子场景通常不能删除或重新挂载这些继承节点。
- `Editable Children` 允许编辑实例内部的部分属性，不等于可以破坏继承结构。
- 根节点类型或组件架构已经改变时，继续改继承场景通常比重建更麻烦。

推荐做法：

1. 新建符合当前架构的场景。
2. 重新挂载脚本和显式节点引用。
3. 保存并覆盖目标场景路径，或在引用方完成迁移后替换。
4. 全局检查旧场景引用。
5. 确认无消费者后再删除旧场景。

### 2. 父节点忙于增删子节点

在 `_ready()` 等场景树正在变更的时机直接 `remove_child()`，可能出现：

```text
Parent node is busy adding/removing children
```

需要延迟执行：

```gdscript
remove_child.call_deferred(child)
```

或将整个场景切换操作安排到 deferred 调用中。

## 八、Godot 类缓存与 VS Code

### 1. 新 class_name 的缓存延迟

新建 `class_name` 后可能出现：

- Godot 编辑器已经能识别。
- VS Code Godot Tools 仍提示类型不存在。
- `.godot/global_script_class_cache.cfg` 尚未刷新。

可在项目根目录运行一次编辑器扫描：

```powershell
D:\Godot\Godot_v4.7-stable_win64_console.exe --headless --editor --path . --quit
```

然后在 VS Code 中：

1. 保存全部文件。
2. 执行 `Godot Tools: Start Language Server`。
3. 执行 `Developer: Reload Window`。

若希望合并为一个快捷键，可用 VS Code `runCommands` 依次执行保存、启动语言服务器和重载窗口。

### 2. .uid 文件

- `.uid` 是 Godot 4 的资源身份辅助文件，应与对应资源或脚本一起提交。
- 不要移动到单独目录，也不要为了文件列表整洁而删除。
- `.tres` 引用可以显示路径或 UID；UID 能帮助 Godot 在资源移动后维持引用。
- 可在 VS Code 的 `.vscode/settings.json` 中隐藏：

```json
{
  "files.exclude": {
    "**/*.uid": true
  },
  "search.exclude": {
    "**/*.uid": true
  }
}
```

`.godot/` 是本地编辑器缓存，应由 `.gitignore` 忽略。

### 3. 项目内临时 GDScript 必须使用 .gdignore

Godot 会扫描项目树中的 GDScript，即使目录已经被 Git 忽略。若临时生成代码声明了正式 `class_name`，仍可能覆盖 `.godot/global_script_class_cache.cfg` 中的正式路径。

本项目的 Luban 质量门会在 `tmp/quality-gate/.gdignore` 写入忽略标记，避免临时 `schema.gd` 把 `GlobalConfig` 指向历史质量门目录。若缓存已经被污染，先确认 `.gdignore` 存在，再执行一次 Godot 4.7 headless editor scan 刷新类缓存。

## 九、测试与命令行验证

### 1. 使用 console 可执行文件

自动验证使用：

```text
D:\Godot\Godot_v4.7-stable_win64_console.exe
```

不要用 GUI 版进程的退出码代替测试结果。GUI 进程返回 `0` 不代表脚本真的按预期执行。

### 2. 退出码为 0 仍要检查错误文本

Godot 使用 `--quit-after` 时，即使输出中出现脚本解析错误，也可能最终返回退出码 `0`。因此验证脚本必须同时检查：

- `SCRIPT ERROR:`
- `ERROR:`
- `[ERROR]`
- 测试成功 marker

当前 smoke check 已包含错误文本扫描：

```powershell
powershell -ExecutionPolicy Bypass -File tools/debug/run_headless_smoke_check.ps1
```

### 3. 测试分层

每个完整小链路完成后，按风险运行：

1. 当前功能的聚焦集成测试。
2. 与其共享容器、交互或配置层的回归测试。
3. 主场景 smoke check。

不要每写一个小函数就启动完整 Godot，但也不要把多个未验证架构层堆到最后一起排错。

### 4. Schema 改动必须同步测试

修改 Luban 枚举、bean 或表结构后：

1. 重新运行 `config/gen.bat`。
2. 更新 Repo 对生成类型的适配。
3. 搜索被删除或改名的旧类型。
4. 更新测试夹具。
5. 再运行相关集成测试。

曾有旧测试继续引用已删除的 `StorageMode/StorageInfo`，说明生成成功并不代表测试代码已经迁移完成。

## 十、Git 与工作区纪律

### 1. 提交时机

在一个可描述、可运行、通过相关测试的里程碑提交，例如：

- 一条 FLOW 子链路闭环完成。
- Luban Schema、源表、生成物和运行时 Repo 同步完成。
- 一个集中修复批次完成且没有留下半迁移状态。

不要因为修改文件数量多就提交，也不要让多个彼此无关的系统长期混在一个提交中。

### 2. 提交信息

- 使用中文标题。
- 正文说明“做了什么、为什么这样做、验证了什么”。
- 不只写“更新”“修复问题”这类无法追踪含义的描述。
- 未经用户要求不主动 push。

### 3. 不提交的内容

- `.godot/`
- Excel 的 `~$*.xlsx` 锁文件
- `config/gen/` 中转目录
- 导出包、exe、日志和崩溃文件

### 4. 不覆盖用户改动

工作区允许存在用户正在编辑的文件。修改前先查看 `git status` 和目标文件内容；不回滚、不覆盖与当前任务无关的用户改动。

## 十一、每次新增配置表的检查清单

1. 在 `config/luban/__tables__.xlsx` 注册表。
2. 在 `__beans__.xlsx` 或 `__enums__.xlsx` 定义需要复用的类型。
3. 在业务工作簿中配置字段与数据。
4. 保存并关闭 Excel。
5. 需要时运行 `config/sync.bat` 刷新下拉。
6. 运行 `config/gen.bat`。
7. 确认 `scripts/config/config.gd` 出现对应类型与 `Tb*` 入口。
8. 确认 `data/json` 出现对应 JSON，且不是空表或异常大改。
9. 在对应领域 Repo 中增加查询方法。
10. 业务组件只调用 Repo，不直接穿透生成表。
11. 增加或更新聚焦测试 marker。
12. 运行回归测试和主场景 smoke check。
13. 检查 Git diff，确保 Excel、Schema、生成物、Repo 和测试保持同一版本。

## 十二、后续维护规则

- 遇到新的 Godot 4.7 行为差异，先查官方 4.7 文档，再把结论补进本文。
- 遇到新的 Luban 表达限制、生成陷阱或可靠工作方式，验证后补进本文。
- 架构决策发生变化时，修改本文中的当前规则，并在进度文档记录迁移原因。
- 历史文档可以保留旧方案，但必须标注其适用范围，不能与当前基线并列为两个默认答案。
- FLOW-05 以及后续 UI 教学，必须依据 Godot 4.7 的 Control、Container 和场景实际结构重新给出步骤。
