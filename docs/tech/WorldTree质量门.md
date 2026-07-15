# WorldTree 质量门

WorldTree Quality Gate 是提交前使用的本地确定性检查工具。它不修改配置表、不覆盖 Luban 正式生成物，也不执行 Git 暂存、恢复或提交。

## 运行方式

日常开发使用 quick：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/quality/run_quality_gate.ps1 -Mode quick
```

提交前使用 full：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/quality/run_quality_gate.ps1 -Mode full
```

提交包含新增文件时，应在暂存后再运行一次 full，使新增文件进入暂存区空白检查。

只运行指定测试时：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/quality/run_quality_gate.ps1 -Mode quick -TestPattern "collect*_test.tscn"
```

focused quick 只代表局部通过，不能替代提交前 full。

## 检查内容

quick 执行：

- 受保护路径暂存与运行前后完整性检查。
- 工作区和暂存区 `git diff --check`。
- 自动发现并串行执行 `tests/integration/*_test.tscn`。

full 额外执行：

- Godot 4.7 editor parse。
- `boot.tscn` smoke check。
- Luban 直接生成到本次日志目录。
- 临时生成的 GDScript 与 JSON 对正式生成物进行只读比较。

## 结果与日志

退出码：

- `0`：检查通过。
- `1`：测试、生成差异、保护边界等质量问题。
- `2`：Godot、Luban、Python或配置缺失等环境问题。

控制台只输出摘要。完整日志位于：

```text
tmp/quality-gate/<UTC时间>-<进程ID>/
```

质量门会在 `tmp/quality-gate/.gdignore` 写入 Godot 忽略标记。Luban 临时生成的 `schema.gd` 含有 `class_name GlobalConfig`，若被 Godot 扫描，会污染全局类缓存并让运行时错误引用旧临时文件。

Codex 应优先读取 `summary.json`；只有失败时才读取对应步骤日志尾部。

单个集成测试默认限时 30 秒，其他 Godot、Luban 和 Python 子进程默认限时 120 秒。超时会终止对应进程树并返回质量失败，防止门禁永久阻塞。

editor parse 验证 Godot 编辑器启动期间实际加载和导入的资源；完全未引用、未被编辑器加载的脚本不保证在这一步被解析，仍需由对应场景或专项测试覆盖。

## Luban 边界

Quality Gate 直接调用 `tools/luban/Luban.exe` 并把结果写入临时目录，禁止调用会覆盖正式生成物的 `config/gen.bat`。

它能确认当前已保存的 Excel 可以通过 Luban Schema、引用和内建 validator，并能比较临时生成物与运行时文件。它不能读取尚未保存的 Excel 内存修改，不能强制公式重算，也不能判断玩法数值是否合理。
