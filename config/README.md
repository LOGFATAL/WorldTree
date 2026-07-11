# WorldTree Config

本目录存放 WorldTree 的人工配置源与 Luban 配置工程。

## 目录职责

- `tables/`：人工维护的业务配置源目录，例如 `building.xlsx`、`item.xlsx`。
- `gen.bat`：执行 Luban 校验与当前生成。
- `luban/`：WorldTree 的 Luban 工程配置与 Schema 元表。

`tools/luban` 只保留 Luban 工具本体，不放业务配置源。未来正式生成物应放到独立生成目录，不能和本目录的人工源文件混放。

## 当前边界

- 当前 `gen.bat` 使用 `gdscript-json + json`。
- Luban 先输出到中转目录 `config/gen/code` 与 `config/gen/json`。
- `gen.bat` 会将 `config.gd` 移动到 `scripts/config/config.gd`。
- `gen.bat` 会将所有 JSON 移动到 `data/json/*.json`。
- Luban 内置 GDScript target 会先生成默认 `schema.gd`，`gen.bat` 会按 `GENERATED_GDSCRIPT_FILE` 变量重命名并移动到最终目录；当前为 `config.gd`。
- 当前 GDScript 模板类名已改为 `GlobalConfig`。
- 当前 Godot 运行时方向采用 Luban 内置 `gdscript-json + json`：`config.gd` 负责类型与读取逻辑，`json/` 保存实际配置数据。

## 编辑期下拉同步

- `sync.bat`：刷新业务表中的枚举下拉列表，适合编辑配置时手动运行。
- `sync.py`：读取 `luban/__enums__.xlsx`，识别业务表合法 `##` 注释行里的 `enum=枚举名` 标记，并在同一工作簿的隐藏 `_dropdown` sheet 中生成下拉源。
- 下拉范围从当前 sheet 的 A 列第一个空白行开始，例如 `upgrade_cond!D8:D1000`。
- 示例：在 `##` 行某列写 `条件类型 enum=CondType`，脚本会给该列数据区设置 `CondType` 下拉。
- 修改表头或枚举后，先保存工作簿，再运行 `sync.bat`。
