# WorldTree 旧项目迁移记录

迁移日期：2026-06-07

旧项目来源：`C:/Users/LOGFATAL/Documents/New project 2`

## 已迁移

- Godot 原型入口：`project.godot`
- Godot 场景：`scenes/`
- Godot 脚本：`scripts/`
- 当前生产面向资产：`assets/characters/`、`assets/concepts/`、`assets/tiles/`、`assets/validation/`、`assets/vertical_slice/`
- 系统与建筑文档：`docs/`
- 根目录 WorldTree 设计文档：`WORLD_TREE_*.md`
- 建筑系统表与预览：`WORLD_TREE_BUILDING_SYSTEM_MATRIX*`
- 精选验证和重建工具：`tools/`

## 有意未迁移

- `.godot/`：Godot 本地导入缓存，可由编辑器重新生成。
- `node_modules/`：依赖目录，不应直接迁移。
- `.superpowers/`：旧线程本地状态。
- `assets/_asset_trash/`：已归档或弃用资产。
- `tools/_script_trash/` 与 `tools/__pycache__/`：旧脚本垃圾桶和 Python 缓存。
- 旧项目根目录散落的历史 JPG/PNG 概念源图：当前 MVP 场景只依赖 `assets/concepts/world_tree_mvp_opening_area_v2.png`。
- `review_assets/`：保留在旧项目中作为候选复查资料，暂不进入新项目主干。

## 下一步建议

先验证 Godot 原型可打开，再把 MVP 水循环从 `scripts/world_tree_mvp_blockout.gd` 拆成可扩展系统骨架。
