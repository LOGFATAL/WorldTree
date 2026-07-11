# WorldTree 总控进度

最后更新：2026-07-07

## 总控职责

- 统筹 WorldTree 当前项目进度、优先级、跨线程同步与风险控制。
- 维护项目主线：先稳住新的 Godot MVP 工程基线，再逐步接入正式美术、建筑修复、嫩枝小人和更完整的水循环。
- 避免项目重新卡在旧 blockout、旧比例测试、ImageGen 限流或过早系统膨胀上。

## 当前项目状态

- 新项目目录：`C:/Users/LOGFATAL/Documents/WorldTree`
- 当前引擎基线：Godot 4.7
- 当前启动入口：`project.godot`
- 当前主场景：`scenes/app/boot.tscn`
- 当前主场景加载目标：`scenes/app/main.tscn`
- 当前根部地表场景：`scenes/world/root_surface/root_surface.tscn`
- 当前地图层骨架：`scenes/world/root_surface/root_surface_layers.tscn`
- 当前玩家场景：`scenes/actors/player/player.tscn`
- 当前建筑定义：`data/definitions/buildings/purification_basin_ruin_01.tres`
- 当前工程占位资产：`assets/art/placeholder/`

## 当前基线文档

- `docs/tech/项目目录结构蓝图.md`
- `docs/tech/摄像机与显示基线.md`
- `docs/tech/脚底基准与Y排序规范.md`
- `docs/art_direction/MVP首批正式资产规格.md`
- `docs/art_direction/资产接入检查表.md`
- `docs/art_direction/给资产线程的交付说明.md`

## 分工线程

| 线程 | Thread ID | 职责 | 进度文档 |
| --- | --- | --- | --- |
| WorldTree-资产 | `019e9e82-7a15-7a70-b323-7ecae4b62c96` | 美术风格、资产生成、资产规格、导入与验收标准 | `docs/progress/WorldTree-资产.md` |
| WorldTree-玩法 | `019e9e82-9101-71f2-9be2-a1ca44ca7242` | 玩法系统、经济、关卡、MVP 边界、利弊判断 | `docs/progress/WorldTree-玩法.md` |
| WorldTree-编程 | `019e9e82-a7a1-7773-b6b3-5366d1703abf` | Godot 工程、系统骨架、数据结构、验证与集成 | `docs/progress/WorldTree-编程.md` |

## 2026-07-04 历史内容清理

本次按用户确认执行了保守清理：只移动历史内容，不删除文件，并保留根目录图片 `413bf9bf-0238-4177-964a-68b140170f14.png`。

已移动到 `archive/legacy_mvp_blockout/`：

- `scenes/mvp_blockout.tscn`
- `scenes/moss_fill_mask_validation.tscn`
- `scripts/world_tree_mvp_blockout.gd`
- `scripts/player_controller.gd`
- `scripts/moss_fill_mask_validation.gd`
- 对应 `.uid`

已移动到 `archive/legacy_docs/`：

- 根目录旧 `WORLD_TREE_*` 文档
- `WORLD_TREE_BUILDING_SYSTEM_MATRIX.xlsx`
- `MIGRATION_FROM_OLD_PROJECT.md`
- 旧英文 `systems` 文档目录
- 旧英文 `buildings` 文档目录
- 旧 `docs/superpowers/`

已移动到 `assets/回收站/已替代/`：

- 旧概念图：`assets/concepts/`
- 旧角色比例资产：`assets/characters/player_sapling_v2_map_readable/`
- 历史验证包：`assets/validation/`

暂时保留：

- `assets/tiles/world_tree_moss_32/`：仍可能作为苔藓技术路线参考，等待资产线程裁定。
- `assets/vertical_slice/treehouse_slice_v2_art/`：仍可能作为高质量风格靶子，等待资产线程裁定。
- `tools/`：等待编程线程确认哪些工具仍有用。

## 当前主线优先级

1. 编程线程继续稳住新 MVP 基线：相机、Y-sort、地图层、交互、水循环和建筑状态。
2. 资产线程按 `docs/art_direction/给资产线程的交付说明.md` 生产第一批正式替换资产。
3. 玩法线程继续收敛 MVP 第一闭环，避免天气、NPC、空岛和复杂自动化过早进入实现。
4. 总控线程负责跨线程确认：哪些旧资料归档后还需要被引用，哪些可以进一步清理。

## 同步规则

- 子线程修改核心设计、代码或资产前，应先在各自进度文档记录意图和验收标准。
- 跨职责事项先回到总控线程定优先级。
- 玩法规格优先服务 MVP 闭环，后续系统先保留接口。
- 美术资产必须注明 source、draft/final 状态、尺寸、pivot、导入建议和是否可用于 Godot。
- 编程改动必须给出验证方式，优先保持可运行原型。


## 2026-07-05 文档中文命名整理

根据 `WorldTree-编程` 线程的首次 GitHub 私密仓库提交前整理请求，已将当前主线下用户需要经常查阅的英文 Markdown 文件名改为中文文件名，并同步更新 `docs/` 内引用。

处理范围：

- `docs/tech/`：技术文档中文命名。
- `docs/art_direction/`：美术方向与资产接入文档中文命名。
- `docs/requirements/`：正式生产需求池中文命名。

未处理范围：

- `docs/progress/WorldTree-*.md`：线程进度文档本身已带中文线程名，保留原文件名。
- `archive/`：历史资料保持迁移后的原貌，不参与当前主线命名整理。
- 代码、场景、资源文件：本次未修改玩法代码或 Godot 场景逻辑。

## 2026-07-07 玩法与建筑文档命名整理

根据用户进一步确认，`docs/` 下新增的玩法系统与建筑系统文档库采用“目录名保持英文、文件名改为中文”的命名方式，方便路径稳定，也方便在资源管理器中直接阅读文件名。

最终状态：

- `docs/systems/` 保留英文目录名，内部 Markdown 使用中文文件名。
- `docs/buildings/` 保留英文目录名，内部 Markdown 使用中文文件名。
- `docs/buildings/categories/` 保留英文目录名，分类 Markdown 使用中文文件名。
- `docs/buildings/data/` 保留英文目录名，TSV 数据表使用中文文件名。
- `README.md` 类入口文档改为更明确的中文索引名：`玩法系统索引.md`、`建筑系统索引.md`。
- 建筑 TSV 数据表改名为 `建筑目录.tsv` 与 `建筑等级.tsv`。
- `docs/README.md` 已补充“玩法与建筑设计”入口。

本次只整理文档命名与引用，未修改玩法代码、Godot 场景或资源文件，也未执行 Git commit / push。
