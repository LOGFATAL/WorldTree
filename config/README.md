# WorldTree Config

本目录存放 WorldTree 的人工配置源与 Luban 配置工程。

## 目录职责

- `tables/`：人工维护的业务配置源目录，例如 `facility.xlsx`、`item.xlsx`。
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
- `sync.py`：递归扫描 `tables/` 下全部 `.xlsx`，读取 `luban/__enums__.xlsx`，并识别合法 `##` 注释行里的 `enum=枚举名` 标记。
- 脚本在每个有标记的工作簿内创建或复用隐藏 `_dropdown` sheet，并生成下拉源与数据验证。
- 表头允许包含空白分隔行；数据范围从当前 sheet 最后一个 `##` 表头行的下一行开始，例如 `catalog!F8:F1000`。
- 示例：在 `##` 行某列写 `条件类型 enum=CondType`，脚本会给该列数据区设置 `CondType` 下拉。
- 修改表头或枚举后，先保存工作簿，再运行 `sync.bat`。成功后脚本会验证 `_dropdown`、命名区域和数据验证是否已经落盘。
- `_dropdown` 被设计为隐藏 sheet，不会显示普通工作表标签；需要检查时可在 WPS 的工作表菜单中执行“取消隐藏”。
