# Godot 版本适配记录

本文记录 WorldTree 在不同 Godot 版本中的编辑器界面、GDScript、节点行为和工程迁移差异。它不绑定某个永久版本；项目升级引擎时，应保留旧版本结论并新增版本记录，避免把历史经验误当成当前操作方式。

## 当前版本

- 当前正式开发版本：Godot 4.7 stable。
- `project.godot` 的 `config/features` 应与当前正式版本一致。
- 自动测试默认使用 `D:/Godot/Godot_v4.7-stable_win64_console.exe`。

## 回答与教学规则

1. 涉及编辑器菜单、Inspector 属性、节点行为或 GDScript API 时，先查询对应版本的官方文档。
2. 官方教程截图可能晚于或早于实际编辑器改版；用户当前编辑器截图和本机验证具有更高的操作参考价值。
3. 场景教学必须写明节点类型、作用、选择理由、父子关系、属性位置、设置值和预期结果。
4. 不沿用旧版本的菜单名称猜测新版操作入口。
5. 确认版本差异后，把差异补充到本文，而不是只保存在聊天上下文中。

## Godot 4.7 已确认差异

### Control 布局 Inspector

当前项目使用的 Godot 4.7 Inspector 中，Control 布局主要显示：

```text
Layout
├── Layout Mode
├── Anchors Preset
├── Transform
│   ├── Size
│   └── Position
└── Offset Transform
```

旧教程截图中单独显示的 `Anchor Points` 和 `Anchor Offsets`，在当前 4.7 Inspector 中可能不再以同名字段出现。调整普通 Control 矩形时使用：

- `Anchors Preset`：决定相对父控件的锚点规则。
- `Transform.Size`：当前矩形尺寸。
- `Transform.Position`：当前矩形左上角位置。

底层 `.tscn` 仍可能保存 `anchor_*` 与 `offset_*` 属性，Inspector 只是改变了编辑方式。

不要把下面的 `Offset Transform` 当成普通 Control 布局尺寸。它是额外变换能力，不用于本项目当前的基础 UI 排版步骤。

### Anchor 工具栏

- 锚点预设位于 2D 视口工具栏。
- 工具栏较窄时只显示锚点图标和下拉箭头，不显示 `Anchor` 文字。
- `Full Rect` 位于 4×4 预设网格右下角。
- `Bottom Right` 位于第三行第三列。

### Container 布局

- Container 的直接子 Control 由 Container 决定位置和尺寸。
- 这类子节点不应通过手动 Position/Size 完成常规排版。
- 使用 Container Sizing、Stretch Ratio、Theme Overrides 中的 Separation 和 Margin 等属性。
- `Expand` 只会在父 Container 支持的轴上出现，不是所有子节点都能同时设置横向和纵向 Expand。
- `VBoxContainer` 的主轴是纵向：直接子节点可设置 Vertical Expand，横向通常只有 Fill。
- `HBoxContainer` 的主轴是横向：直接子节点可设置 Horizontal Expand，纵向通常只有 Fill。
- `MarginContainer`、`PanelContainer` 等负责分配单个内容区域的父容器，可能隐藏没有意义的 Expand；子节点使用 Fill 接受父容器分配的区域即可。

### Control 子类的 Mouse Filter 默认值

Godot 4.7 官方类参考确认，不同 Control 子类可以覆盖 `mouse_filter` 默认值：

- `Control.mouse_filter` 默认是 `MOUSE_FILTER_STOP = 0`。
- `Label.mouse_filter` 默认覆盖为 `MOUSE_FILTER_IGNORE = 2`。
- `TextureRect.mouse_filter` 默认覆盖为 `MOUSE_FILTER_PASS = 1`。

因此 `.tscn` 的序列化表现会不同：

- Label 选择 Ignore 时等于 Label 类默认值，通常不会写出 `mouse_filter = 2`。
- Label 改成 Stop 或 Pass 时偏离默认值，场景文件会写出对应属性。
- TextureRect 选择 Ignore 时偏离其默认 Pass，场景文件会写出 `mouse_filter = 2`。

这不是从父 Control 继承普通属性值。`mouse_filter` 保留每个节点自身的值；父节点的 `mouse_behavior_recursive` 可以影响子节点最终是否接收鼠标输入，但不会把父节点的 `mouse_filter` 复制成子节点默认值。

### Autoload 与 class_name

- Autoload 名称与 `class_name` 都进入全局名称空间。
- Autoload 脚本不要声明与 Autoload 注册名相同的 `class_name`。

### GDScript 全局 get_stack 名称冲突

Godot 4.7 的 `@GDScript` 全局作用域提供无参数函数 `get_stack() -> Array`，用于读取当前调用栈。项目中的 `ItemContainerComp` 同时定义了 `get_stack(slot_id)` 查询槽位内容。

在 `ItemContainerComp` 自身脚本内直接写：

```gdscript
var stack := get_stack(slot_id)
```

解析器可能优先匹配全局无参数 `get_stack()`，产生“Expected at most 0 but received 1”错误。在类内部调用同名成员方法时应明确限定：

```gdscript
var stack := self.get_stack(slot_id)
```

外部通过 `container.get_stack(slot_id)` 调用不受影响。后续新增成员函数时，应留意与 `@GDScript` 全局函数重名的情况。

## 升级 Godot 时的检查清单

1. 新建升级分支，不直接在唯一可运行版本上覆盖引擎基线。
2. 阅读目标版本发布说明、迁移指南和破坏性变更。
3. 更新 `project.godot` feature 标记。
4. 使用新版本执行 headless editor 扫描。
5. 检查所有 Autoload、`class_name` 和 GDScript 解析错误。
6. 检查 Control、Container、TileMapLayer、输入和资源导入界面变化。
7. 运行聚焦集成测试与主场景 smoke check。
8. 手动验证玩家移动、交互、设施面板和像素显示。
9. 更新本文件中的当前版本和差异记录。
10. 验证通过后再提交版本升级。

## 新增版本记录模板

```text
## Godot X.Y

### 升级日期

### 编辑器界面变化

### API 或 GDScript 变化

### 场景和资源迁移

### 测试结果

### 保留问题
```
