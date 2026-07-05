# World Tree 项目进度汇总

状态：新项目迁移启动页  
最后更新：2026-06-08  
旧项目根目录：`C:/Users/LOGFATAL/Documents/New project 2`

## 一句话定位

玩家扮演世界树最后枝桠化成的小树人，在干涸枯败的世界中采集污水、净化淡水、供给世界树，并逐步解锁嫩枝小人、生态建筑、NPC 聚落、天气系统、树冠空岛和后期反攻，让世界树重新接通天地循环。

项目类型：

- 2D 正交俯视角像素 RPG / 生活模拟 / 轻自动化。
- Godot 4.6。
- PC Windows / Linux，后期考虑 Steam Deck。
- 中文设计与中文引导优先。

## 当前已锁定的核心方向

### 游戏核心循环

MVP 第一闭环已经明确：

```text
从树屋醒来
-> 采集污水
-> 使用简易净化器获得淡水
-> 给世界树供水
-> 回树屋睡觉
-> 夜晚吸收结算
-> 第二天清晨：第一片苔地复苏，根下遗迹入口打开
```

长期核心循环：

```text
采污水 / 获得水源
-> 净化淡水
-> 供给世界树与生态设施
-> 世界树复苏阶段推进
-> 解锁建筑、小人、天气、NPC、区域和空岛
-> 自动化与防御能力增强
-> 获得更多资源
-> 继续复苏更大的世界
```

### 世界树复苏阶段

总进度骨架已拆为 0 到 8 阶：

| 阶段 | 名称 | 核心体验 |
| --- | --- | --- |
| 0 | 枯眠 | 孤独求生，手动采水、净水、供树 |
| 1 | 微光 | 第一片苔地复苏，根下遗迹入口打开 |
| 2 | 根醒 | 枝管家和第一个嫩枝小人出现 |
| 3 | 脉连 | 水和材料搬运开始半自动化 |
| 4 | 初雨 | 露水、小雨、生态苗圃进入循环 |
| 5 | 树居 | 树干中部聚落成型，NPC 大量入住 |
| 6 | 冠通 | 树冠通路打开，玩家以为世界树基本复苏 |
| 7 | 深根真相 | 发现深根污染仍在循环，后期危机反转 |
| 8 | 天空循环 | 空岛、水脉、天气、根系重新接通 |

关键取舍：

- 前期进阶必须简单、清楚、可预期。
- 后期允许隐藏进阶和真相反转。
- 每个阶段至少提供：视觉变化、新玩法内容、新资源或新用途。

### 世界结构

世界树不是普通基地，而是垂直主城和进度载体。

已确认五层结构：

1. 根部地表：生产、采集、复苏和前期教学。
2. 根下深层：古代设施、科技解锁和深层真相。
3. 树干中部：NPC 聚落、驿厅、居住环、工坊环、温室。
4. 树冠上层：天气、风、远征准备。
5. 天空 / 空岛：后期探索、稀有资源、敌对源头和主线终章。

### 建筑与设施系统

建筑系统已定性为：

```text
世界树身体功能的恢复
+ 古代生态技术的修复
+ NPC 社会空间的回归
```

三种建造方式已确认：

- 废墟修复：前期固定目标，清晰、低风险、适合教学。
- 世界树活体培育：中期核心特色，让世界树长出器官和根系设施。
- NPC 专业建造 / 校准：中后期服务、专业分支和生活模拟。

统一建筑状态机建议：

```text
未发现
-> 已发现 / 沉睡 / 废墟
-> 可修复 / 可培育
-> 建造中 / 生长中 / 校准中
-> 已激活
-> 可升级
-> 受压状态
```

### 嫩枝小人与自动化

嫩枝小人不是普通工人，而是世界树复苏后长出的生命分身。

已确认方向：

- 阶段 2 解锁第一个小人。
- 前期小人只做少量、明确、有感知的自动化。
- 小人自动化不能替玩家玩游戏，而是把玩家从纯搬运转向调度。
- 搬水小人已合并进搬运小人，避免职业过碎。
- 修复小人调整为工务小人，覆盖修复、维护和简单施工。

调度系统方向：

- 玩家控制类型数量、服务对象、优先级。
- 工作模式分为常驻服务、任务服务、区域服务。
- MVP 只需要做最小水循环相关自动化，不急着做复杂 AI。

### 资源经济

资源经济已经建立基础层次：

- 污水：前期主要采集对象，也是污染系统接口。
- 淡水：最核心的生命资源，不能万能化。
- 生命芽：活体设施、小人、生态建筑关键资源。
- 根须精华：根系扩展、世界树器官升级。
- 古代零件：遗迹设施、仪器和控制台。
- 树脂块：密封、交易、工具强化、NPC 服务。
- 污染沉渣 / 腐化结晶：污染研究、防御和高阶净化。
- 雨露结晶：天气建筑和高阶水循环。

当前最重要的经济压力：

- 淡水分配压力。
- 生命芽与根须精华的用途区分。
- 树脂块进入交易前不能过早万能化。

### 区域复苏

第一张主地图已拆为 8 个区域：

1. 世界树根庭区。
2. 污水池洼地。
3. 旧石径与废墟带。
4. 枯枝林地。
5. 干涸水渠。
6. 旧苗圃平地。
7. 腐化裂隙边缘。
8. 树干升降根台。

区域复苏应从“地图变绿”升级为：

```text
视觉变化
+ 资源变化
+ 路径变化
+ 建筑/互动点变化
+ 污染压力变化
```

### 天气与气候

天气不是装饰特效，而是世界树恢复水循环后的玩法系统。

已规划天气类型：

- 干晴。
- 清晨露水。
- 微风。
- 小雨。
- 稳定降雨。
- 生命雨。
- 黑雨 / 枯萎风。

MVP 不需要完整天气，只需要为后续预留接口。阶段 4 以后天气才应该真正进入资源循环。

### NPC、委托与引导

NPC 应分批回归：

- 阶段 0-1 保持孤独。
- 阶段 2 出现枝管家。
- 阶段 3 可出现第一位外部 NPC。
- 阶段 4 出现 1 到 2 位功能 NPC。
- 阶段 5 树干中部聚落正式成型。

任务与引导来源：

- 世界树意志。
- 枝管家。
- 环境提示。
- NPC 传闻。
- 树干驿厅委托。

引导原则：

- 前期用明确目标，不靠任务列表堆字。
- 中后期用传闻、环境变化和 NPC 委托引导探索。

### 昼夜与夜晚结算

昼夜系统已定调：

- 白天负责行动、采集、修复、调度和探索。
- 夜晚负责世界树吸收、建筑生长、资源生产、污染压力和清晨反馈。
- 前期夜晚偏安全，像仪式。
- 中后期夜晚逐步接入防御和污染回潮，但不能压垮生活模拟节奏。

清晨反馈优先级高于复杂报表。

## 当前美术与尺度决策

### 视角与尺度

已重新锁定（2026-06-08 尺度重置）：

```text
32px 逻辑网格 + 2048x1024 视窗目标 + 原生尺寸多格视觉模块
```

关键规格：

- 基础逻辑格：`32x32 px`。
- 逻辑视野：`2048x1024` 目标下约 `64x32 cells`，镜头是否需要裁切或拉近仍需在 Godot 中复核。
- 逻辑视口：`2048x1024 px`。
- 运行时只用整数缩放和 nearest filtering。
- 玩家站立帧目标：`32x64 px`，宽 1 格、高 2 格，bottom-center pivot / y-sort origin。
- 门 / 建筑等多格资产需要重新按 32px 网格复核，不再沿用 96px 基线推导。

重要规则：

- `32x32` 是逻辑格，不是所有美术细节的上限。
- 不把大概念图缩成 32px 瓦片。
- 不把更大 cell 缩放回 32px 作为主路线。
- 大地图俯瞰要做专门 LOD/概览图，不直接缩 gameplay art。

### 基础地表分层

已确认地表责任：

- 基础苔藓 / 泥土：1-2px 微小像素簇，安静铺底。
- 小叶片 / 微点缀：2-4px，小概率出现。
- 叶簇 decal：4-8px，单独图层。
- 大草团 / 小灌木：作为 prop/decal，不进基础地表。

### 当前美术生产状态

已验证 / 已产出：

- 当前玩家小树人生产目标：`32x64 px`。`assets/characters/player_sapling_v2_map_readable/preview_player_sapling_v2_96x160_temp_nearest.png` 现仅作为历史比例参考；`64x96` 文件仅作为身份/风格参考，不再代表生产尺寸。
- 角色与门尺度验证：`assets/validation/world_tree_door_player_scale_v1/`。
- 门资产工作台：`assets/validation/world_tree_door_asset_workbench_v1/`。
- 当前 32px 苔藓 fill / mask 验证：`assets/tiles/world_tree_moss_32/`，恢复为当前生产技术路线。
- 原 96px 苔藓双网格候选：已移入 `assets/回收站/已替代/苔藓地表/九十六像素路线/苔藓双网格候选/`。
- 原 96px 泥土地表候选：已移入 `assets/回收站/已替代/泥土地表/九十六像素路线/泥土地表候选/`。
- 旧分层风格验证路线：`assets/validation/world_tree_10x8_layered_style_v2/`，保留构图/分层经验，需按 32px 规格重建。
- 旧根墙组合验证路线：`assets/validation/world_tree_10x8_layered_style_v2/root_wall_combo_v1/`，保留方向判断，需按 32px 规格重建。

当前结论：

- 单个地表 cell 无法承载概念图精美度。
- 正确路线是基础地表 + transition edges + tall modules + decals + lighting。
- ImageGen 生成可作为真实资产来源，但当前内置 imagegen 被 TooManyRequests 限流严重，不能作为主线程阻塞项。
- 代码可用于裁剪、模板、mask、manifest、preview、validation、Godot 集成；不能用代码画图并称为候选美术。

## 当前 Godot 原型

已有最小 Godot 4 原型：

- `project.godot`
- `scenes/mvp_blockout.tscn`
- `scripts/world_tree_mvp_blockout.gd`
- `scripts/player_controller.gd`

已实现行为：

- WASD / 方向键移动。
- E / Space 互动。
- 采集污水。
- 净化器将污水转为淡水。
- 世界树接收淡水。
- 树屋床推进昼夜。
- 成功供水后触发复苏 / 根下遗迹反馈。
- F1 debug overlay。
- F2 HUD。

当前原型仍使用概念图 underlay，不是最终 TileMap。

MVP 地图蓝图：

- `WORLD_TREE_MVP_MAP_BLOCKOUT.md`
- 地图格：旧 underlay 为 `48x32`，新生产地图改回 `32px` cell。
- 像素尺寸：旧 underlay 为 `1536x1024`，当前逻辑视窗目标仍为 `2048x1024`，但镜头 framing 需要重新确认。
- 首个路线：树屋 -> 世界树 -> 污水池 -> 净化器 -> 世界树 -> 睡觉 -> 清晨复苏。

## 重要已否决路线

这些不要回头反复试：

- 大图缩小成 32px 生产瓦片。
- 代码程序化画草/石/悬崖并当作候选美术。
- 把单张地表 cell 当成项目视觉质量判断。
- 45 度等距 / 菱形网格。
- 普通奇幻草地、通用 RPG 地形风格。
- 更大 cell 再缩放回 32px 作为常规 gameplay 方案。
- magenta key 残边资产。
- 让美术生成限流阻塞系统和原型推进。

## 已存在的核心设计文档

启动新线程或新项目时优先阅读：

1. `WORLD_TREE_PROJECT_PROGRESS_SUMMARY.md`
2. `WORLD_TREE_THREAD_HANDOFF.md`
3. `WORLD_TREE_PROJECT_PROPOSAL.md`
4. `WORLD_TREE_MVP_MAP_BLOCKOUT.md`
5. `WORLD_TREE_TILE_SCALE_SPEC.md`
6. `WORLD_TREE_PLAYER_CHARACTER_DIRECTION.md`
7. `WORLD_TREE_PIXEL_ART_SYSTEM_BRIEF.md`
8. `docs/systems/WORLD_TREE_PROGRESSION.md`
9. `docs/systems/AREA_RESTORATION_SYSTEM.md`
10. `docs/systems/RESOURCE_ECONOMY.md`
11. `docs/systems/TWIGLING_SYSTEM.md`
12. `docs/systems/TWIGLING_DISPATCH_AUTOMATION_SYSTEM.md`
13. `docs/systems/DAY_NIGHT_SETTLEMENT_SYSTEM.md`
14. `docs/systems/WEATHER_AND_CLIMATE_SYSTEM.md`
15. `docs/systems/NPC_SYSTEM.md`
16. `docs/systems/NPC_SERVICE_AND_COMMISSION_SYSTEM.md`
17. `docs/systems/GUIDANCE_RUMOR_TASK_SYSTEM.md`
18. `docs/systems/PLAYER_TOOLS_AND_INTERACTION_SYSTEM.md`
19. `docs/systems/UI_INFORMATION_PRESENTATION_SYSTEM.md`
20. `docs/systems/POLLUTION_PRESSURE_SYSTEM.md`
21. `docs/systems/POLLUTION_PRESSURE_RULES.md`
22. `docs/systems/VERTICAL_WORLD_TREE_SYSTEM.md`
23. `docs/buildings/BUILDING_AND_FACILITY_SYSTEM.md`
24. `docs/buildings/data/building_catalog.tsv`
25. `docs/buildings/data/building_levels.tsv`

## 建议的新项目下一步

不要先继续卡在单张草地瓦片。建议新项目按这个顺序推进：

1. 先把 Godot 原型从概念图 underlay 推进到数据驱动的 `32px` cell MVP 地图。
2. 把核心交互拆成系统数据：水、库存、世界树供水、夜晚结算、复苏状态。
3. 做第一个可玩的 10 分钟闭环：采污水、净水、供树、睡觉、第二天地块变化和入口开启。
4. 再接入第一个建筑修复：古代工作台或破损蓄水池。
5. 再接入第一个嫩枝小人：只做搬运或供水辅助。
6. 美术方面并行保留分层验证路线，不让 ImageGen 限流阻塞工程和玩法。

我个人建议新项目的第一张工作票是：

```text
把 MVP 水循环从 blockout 脚本整理成可扩展的 Godot 系统骨架。
```

目标不是做大系统，而是让后续资源、建筑、小人、区域复苏都能挂到同一个干净骨架上。

