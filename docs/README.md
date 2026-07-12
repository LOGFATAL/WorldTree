# WorldTree 文档入口

本文是正式生产阶段的文档索引。日常查阅优先从这里进入，不需要回翻历史聊天记录。

## 项目教程

- [WorldTree 项目教程](tutorial/WorldTree_项目教程.md)：从新手视角讲解当前项目的启动链、交互链、资源系统、数据配置、UI 更新、编程思维和设计思维。

## 需求与生产范围

- [项目需求总纲](requirements/WorldTree_项目需求总纲.md)：基于系统设计库和建筑设计库整理的长期产品需求、系统需求和建筑需求路线。
- [正式生产需求池](requirements/WorldTree_正式生产需求池.md)：后续可直接按 `PROD-*` 编号选择要做的需求。
- [第一正式生产切片](requirements/第一正式生产切片.md)：定义第一张正式地图、第一批正式内容范围和完成标准。
- [物品与设施水循环链路开发需求](requirements/物品与设施水循环链路开发需求.md)：按 `FLOW-01` 至 `FLOW-07` 推进格子背包、设施储存、生产、供水与旧系统清理。

## 玩法与建筑设计

- [玩法系统索引](systems/玩法系统索引.md)：世界树复苏、资源经济、昼夜结算、天气、NPC、嫩枝小人等系统设计。
- [建筑系统索引](buildings/建筑系统索引.md)：建筑与设施系统、分类文档和建筑数据表入口。

## 技术基线

- [Godot 版本适配记录](tech/Godot版本适配记录.md)：跨 Godot 版本保存编辑器、API、节点行为和工程升级差异。
- [Godot 4.7 与 Luban 开发避坑手册](tech/Godot4.7与Luban开发避坑手册.md)：当前引擎版本规则、Luban 正式流程、架构约束、测试方法和已遇到问题的长期记录。
- [当前运行时架构](tech/当前运行时架构.md)：Autoload、主场景、地图局部系统、数据定义之间的关系。
- [当前架构严苛审视与待办清单](tech/当前架构严苛审视与待办清单.md)：新旧架构并行期的问题、优先级、删除门槛和后续验收标准。
- [根部地表正式场景入口](tech/根部地表正式场景入口.md)：正式根部地表场景与原型验证场景的关系。
- [正式 TileMapLayer 工作流](tech/正式TileMapLayer工作流.md)：正式地表 TileSet、TileMapLayer 分层和占位生成流程。
- [启动链说明](tech/启动链说明.md)：`project.godot -> boot.tscn -> main.tscn -> root_surface.tscn`。
- [数据定义基线](tech/数据定义基线.md)：旧 `.tres + DefinitionDb` 系统与 Luban 迁移边界；已迁移系统以 `ConfigDb + Repo` 为准。
- [复苏规则数据化](tech/复苏规则数据化.md)：首次复苏条件、奖励、解锁标记和反馈文本的 `.tres` 配置方式。
- [世界树阶段系统第一版](tech/世界树阶段系统第一版.md)：世界树阶段定义、运行时状态、阶段推进和 HUD 显示。
- [第一座正式建筑修复链](tech/第一座正式建筑修复链.md)：净化池废墟修复、消耗、反馈模板和净化器等级解锁。
- [正式目标面板第一版](tech/正式目标面板第一版.md)：当前目标 UI 的状态推导和 HUD 接入方式。
- [正式存档 MVP](tech/正式存档MVP.md)：`SaveService`、存档内容、读取流程和当前边界。
- [嫩枝小人占位第一版](tech/嫩枝小人占位第一版.md)：首个嫩枝小人的占位场景、解锁条件和后续扩展方向。
- [系统拆分路线图](tech/系统拆分路线图.md)：哪些逻辑已经拆出，哪些仍留在当前系统里。
- [运行时实例ID策略](tech/运行时实例ID策略.md)：动态对象如何生成 `simple_purifier_0001` 这类实例 ID。
- [交互物场景模式](tech/交互物场景模式.md)：可交互物应如何拆成独立场景。
- [摄像机与显示基线](tech/摄像机与显示基线.md)：像素画面、窗口大小和摄像机策略。
- [脚底基准与Y排序规范](tech/脚底基准与Y排序规范.md)：角色、建筑和场景物的排序基准。
- [命名策略](tech/命名策略.md)：正式生产阶段的文件和系统命名倾向。
- [注释风格审计](tech/注释风格审计.md)：中文注释和函数形参说明要求。
- [Git 版本节奏](tech/Git版本节奏.md)：commit / push / tag 的正式生产规则。

## 资产与美术

- [资产接入检查表](art_direction/资产接入检查表.md)：贴图导入、尺寸、pivot、YSort、碰撞和遮挡检查。
- [资产替换映射表](art_direction/资产替换映射表.md)：占位资源到正式资源的替换关系。
- [PROD-ART-01 工程占位接入](art_direction/PROD-ART-01工程占位接入.md)：缺少正式美术资源时的工程侧接入状态和替换原则。
- [MVP首批正式资产规格](art_direction/MVP首批正式资产规格.md)：早期正式资产规格记录，后续可由第一正式切片资产规格替代。
- [给资产线程的交付说明](art_direction/给资产线程的交付说明.md)：资产线程协作说明。

## 进度记录

- [编程线程进度](progress/WorldTree-编程.md)
- [总控线程进度](progress/WorldTree-总控.md)
- [玩法线程进度](progress/WorldTree-玩法.md)
- [资产线程进度](progress/WorldTree-资产.md)

进度文档是历史时间线，允许保留旧的 MVP 表述；当前决策以需求文档和技术基线文档为准。涉及 Godot 操作时，以 Godot 4.7 官方文档和《Godot 4.7 与 Luban 开发避坑手册》为优先依据。

## 验证命令

正式生产阶段提交前优先运行：

```powershell
powershell -ExecutionPolicy Bypass -File tools/debug/run_headless_smoke_check.ps1
```

该脚本使用 Godot 4.7 无头模式加载启动场景，确认工程能正常进入主场景。
