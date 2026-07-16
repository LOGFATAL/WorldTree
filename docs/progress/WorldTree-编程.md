# WorldTree 编程线程进度

更新日期：2026-07-16

本文只保留当前可执行状态、近期决策和下一步。2026-07-03 至 2026-07-13 的完整时间线已归档到 `docs/progress/archive/WorldTree-编程-2026-07-03至2026-07-13.md`。

## 当前实现状态

- 正式启动链为 `project.godot -> boot.tscn -> main.tscn -> root_surface_formal.tscn`。
- Luban Excel 是业务配置源，运行时通过 `ConfigDb -> Repo` 查询生成数据。
- 正式交互链为 `GameInputCtrl -> PlayerInteractor -> InteractableComp -> InteractionService -> Handler`。
- 玩家背包和设施存储统一使用 `ItemContainerComp`，跨容器操作由 `ItemUiSessionCtrl` 负责。
- `FacilityPanelCtrl + FacilityDetailView` 已支持净水器加工详情和世界树详情。
- 世界树使用 `FacilityComp.level` 作为等级唯一真相，升级在夜晚完成。
- `WorldUnlockCtrl + RegionUnlockCtrl` 已把世界树等级转化为永久地表变化和后山通路解锁。
- Main 永久壳、三个正式区域缓存、手动/自动旅行和开发者控制台已接通。
- PlayerPanel、全局 E/B/Esc 输入规则、计时采集、按住 E 连续采集和头顶进度条已接通。
- 旧资源银行、旧 Router/Dispatcher/Executor、旧 `.tres` 定义、旧世界树阶段和地图胶水控制器已退出正式运行链。

## 当前架构决策

- 新控制器统一使用 `Ctrl` 后缀，不再新增 `Controller`。
- `Comp` 保存可组合能力或领域状态；`Ctrl` 编排一个场景或有状态流程；`View` 只负责显示和 UI 事件；`Handler` 适配交互动作；`Repo` 查询配置；`Service` 协调跨场景全局流程。
- 场景目录表示“由谁组装”，脚本目录表示“代码职责属于哪一层”，两者不要求镜像。
- 静态配置通过 Luban 生成阶段保证；运行时只检查会变化的状态和事务边界。
- `can_*` 必须无副作用，`try_*` 或正式执行函数必须自行重检动态条件。
- 不为单一消费者提前抽取通用框架；出现第二个真实重复点后再评审。

## 最近完成

- WT-010 通用世界解锁与首个复苏里程碑已完成：首批三个稳定 ID、区域效果、夜晚摘要和首次访问同步均已接通。
- 枯根移除后的区域状态恢复改用实例 ID 查找，避免已释放对象作为 TypedDictionary 键导致迭代错误。
- 世界与区域稳定 ID 改为按 `StringName` 文本排序，不依赖 Godot 内部 Name 标识顺序。
- 计时采集冻结需求已经完成：单轮计时、目标锁定、移动/模态 UI/目标失效取消、原子产出和 held E 连续下一轮。
- `PlayerInteractor` 已建立静态类型边界，正式消费者不再使用字符串 `call()` 或 `has_method()`。
- 计时采集输入和取消矩阵已补齐专项集成测试。
- ARCH 清理已补齐设施来源物品在设施销毁时的安全归还，并修复即将销毁的来源容器吞物问题。
- 设施容器权限已补齐 `output -> input` 允许、`input -> output` 拒绝测试。
- 玩家移动已迁移到 `move_left/right/up/down` InputMap action 和 `Input.get_vector()`。
- 无正式消费者的 `interaction_resolved`、`interaction_rejected` 已删除；保留后续修复 UI 需要的 `interaction_request_finished`。

## 下一任务顺序

1. 按已冻结设计实现 WT-011 正式存档、版本迁移与存档入口。
2. 再进入地面掉落物、第一版正式资源经济和后山第一采集循环。
3. 通用升级系统等待工作台或储物设施成为第二消费者后再评审抽取。

## 保护边界

以下用户配置和生成结果不得由编程任务覆盖、回退、暂存或提交：

- `config/luban/__beans__.xlsx`
- `config/luban/__enums__.xlsx`
- `config/luban/__tables__.xlsx`
- `config/tables/facility.xlsx`
- `config/tables/item.xlsx`
- `config/tables/recipe.xlsx`
- `data/json/building_tbcollection.json`

以下未跟踪场景保留用户工作区状态，不代处理：

- `scenes/interactables/interaction_area.tscn`
- `scenes/interactables/purification_basin_ruin.tscn`
- `scenes/interactables/world_tree_feed_point.tscn`
- `scenes/ui/processing_panel.tscn`

## 验收入口

- 当前架构：`docs/tech/当前运行时架构.md`
- 事项总表：`docs/planning/事项总表.md`
- 架构清单：`docs/planning/当前架构严苛审视与待办清单.md`
- 职责导航：`docs/tech/代码职责与目录导航.md`
- 一键质量门：`tools/quality/run_quality_gate.ps1`
- 当前专项测试位于 `tests/integration`；本轮 full quality gate 已通过 32/32 集成测试、Godot 解析、启动 smoke 和 Luban 语义比较。
