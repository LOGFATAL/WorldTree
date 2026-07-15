# WorldTree 文档入口

本文是正式生产阶段的文档索引。日常查阅优先从这里进入，不需要回翻历史聊天记录。

## 项目教程

- [WorldTree 项目教程](tutorial/WorldTree_项目教程.md)：从新手视角讲解当前项目的启动链、交互链、容器、设施、Luban 配置、UI 和夜晚事务。

## 产品与长期需求

- [项目需求总纲](requirements/WorldTree_项目需求总纲.md)：基于系统设计库和建筑设计库整理的长期产品需求、系统需求和建筑需求路线。

## 规划与事项

- [事项总表](planning/事项总表.md)：当前需求、架构事项和后续设计任务的统一排期入口。
- [当前架构严苛审视与待办清单](planning/当前架构严苛审视与待办清单.md)：当前仍有效的架构待办与独立重构需求。
- [正式生产检查清单](planning/正式生产检查清单.md)：每次生产化提交需要验证的场景、配置、交互、容器、世界树和 UI 条目。

## 已冻结功能设计

- [背包快捷入口与全局 UI 输入规则](design/features/背包快捷入口与全局UI输入规则设计.md)：PlayerPanel、公共物品会话、模态状态和输入传播规则。
- [计时采集与按住 E 连续采集](design/features/计时采集与按住E连续采集设计.md)：下一项实现需求，定义计时、取消、连续采集和进度显示。
- [破损设施修复与 Level 0 激活](design/features/破损设施修复与Level0激活设计.md)：已冻结但暂缓实现的设施修复规则。
- [通用设施面板与世界树中央储水升级](design/features/通用设施面板与世界树中央储水升级设计.md)：通用详情视图、世界树中央水槽和夜晚升级。
- [夜晚结算迁移与旧世界树链路清理](design/features/夜晚结算迁移与旧世界树链路清理设计.md)：当前夜晚边界和旧运行链删除依据。

## 历史需求与迁移记录

- [正式生产需求池](requirements/WorldTree_正式生产需求池.md)：保留早期 `PROD-*` 需求演化，不再作为当前排期入口。
- [第一正式生产切片](requirements/第一正式生产切片.md)：保留第一切片最初目标，旧复苏、供水、修复和存档实现已经退役。
- [物品与设施水循环链路开发需求](requirements/物品与设施水循环链路开发需求.md)：记录 `FLOW-01` 至 `FLOW-07` 的迁移过程，当前实现以冻结设计和运行时架构为准。

## 玩法与建筑设计

- [玩法系统索引](systems/玩法系统索引.md)：世界树复苏、资源经济、昼夜结算、天气、NPC、嫩枝小人等系统设计。
- [建筑系统索引](buildings/建筑系统索引.md)：建筑与设施系统、分类文档和建筑数据表入口。

## 技术基线

- [Godot 版本适配记录](tech/Godot版本适配记录.md)：跨 Godot 版本保存编辑器、API、节点行为和工程升级差异。
- [Godot 4.7 与 Luban 开发避坑手册](tech/Godot4.7与Luban开发避坑手册.md)：当前引擎版本规则、Luban 正式流程、架构约束、测试方法和已遇到问题的长期记录。
- [当前运行时架构](tech/当前运行时架构.md)：当前七个 Autoload、新交互、设施组件、通用面板和夜晚链路。
- [根部地表正式场景入口](tech/根部地表正式场景入口.md)：唯一正式根部地表场景的节点结构和装配规则。
- [正式 TileMapLayer 工作流](tech/正式TileMapLayer工作流.md)：正式地表 TileSet、TileMapLayer 分层和占位生成流程。
- [启动链说明](tech/启动链说明.md)：`project.godot -> boot.tscn -> main.tscn -> root_surface_formal.tscn`。
- [数据定义基线](tech/数据定义基线.md)：Luban Excel、生成代码和 JSON、ConfigDb 与 Repository 的当前边界。
- [运行时实例ID策略](tech/运行时实例ID策略.md)：动态对象如何生成 `simple_purifier_0001` 这类实例 ID。
- [摄像机与显示基线](tech/摄像机与显示基线.md)：像素画面、窗口大小和摄像机策略。
- [脚底基准与Y排序规范](tech/脚底基准与Y排序规范.md)：角色、建筑和场景物的排序基准。
- [命名策略](tech/命名策略.md)：正式生产阶段的文件和系统命名倾向。
- [注释风格审计](tech/注释风格审计.md)：中文注释和函数形参说明要求。
- [Git 版本节奏](tech/Git版本节奏.md)：commit / push / tag 的正式生产规则。
- [WorldTree 质量门](tech/WorldTree质量门.md)：受保护文件、集成测试、Godot、Luban 和 Git 的提交前自动检查。

退役实现的细节保留在 `docs/progress/` 历史记录和冻结设计的删除清单中，不再作为当前技术入口。

## 资产与美术

- [资产接入检查表](art_direction/资产接入检查表.md)：贴图导入、尺寸、pivot、YSort、碰撞和遮挡检查。
- [资产替换映射表](art_direction/资产替换映射表.md)：占位资源到正式资源的替换关系。

## 进度记录

- [编程线程进度](progress/WorldTree-编程.md)
- [总控线程进度](progress/WorldTree-总控.md)
- [玩法线程进度](progress/WorldTree-玩法.md)
- [资产线程进度](progress/WorldTree-资产.md)

进度文档是历史时间线，允许保留旧的 MVP 表述；当前实现决策以冻结设计和技术基线文档为准，长期需求文档不替代功能设计评审。涉及 Godot 操作时，以 Godot 4.7 官方文档和《Godot 4.7 与 Luban 开发避坑手册》为优先依据。

## 验证命令

正式生产阶段提交前优先运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/quality/run_quality_gate.ps1 -Mode full
```

该质量门串行运行集成测试、Godot 解析与启动检查，并验证 Luban 生成物和受保护路径。
