# WT-052 ConfigDb 启动 Gate

对应事项：WT-052
状态：已完成；失败状态测试、正常 Main boot smoke 和 full quality gate 均已通过
权威状态入口：[事项总表](../../planning/事项总表.md)

## 这是什么问题

通俗地说，`ConfigDb` 是开机自检，`Boot` 是启动闸门。自检失败后不能仍然打开闸门，让 Main 带着空配置运行。

项目启动顺序是：

```text
Autoload ConfigDb
-> res://scenes/app/boot.tscn
-> res://scripts/core/boot.gd
-> res://scenes/app/main.tscn
```

`ConfigDb.reload_config()` 读取 `res://data/json/*.json`。任意必要 JSON 缺失或解析失败时，它会把 Repo 清空并进入 `LoadState.FAILED`。

## 为什么普通手测很难发现

开发仓库中的生成 JSON 通常完整，正常启动永远走成功路径。即使代码阅读发现 `ConfigDb` 会记录错误，也很容易误以为“记录错误等于停止启动”。实际上旧 Boot 无条件执行 `change_scene_to_file(main_scene_path)`。

Main 中正式设施会在 `_ready()` 期间访问 `ConfigDb.facility`。错误因此不是发生在配置加载点，而是稍后以 null 访问、assert 或级联日志的形式出现，根因被埋没。

## 真实触发顺序

```mermaid
sequenceDiagram
    participant DB as ConfigDb Autoload
    participant Boot as Boot
    participant Main as Main/正式世界
    DB->>DB: 读取必要 JSON
    DB->>DB: 失败，Repos=null，state=FAILED
    Boot->>Boot: _ready() 后 deferred 切场景
    alt 有启动 Gate
        Boot->>DB: is_loaded()
        Boot-->>Boot: 保留在 Boot 并记录明确错误
    else 无启动 Gate
        Boot->>Main: change_scene_to_file(main.tscn)
        Main->>DB: 访问空 facility/item/recipe
    end
```

## 错误实现的后果

- Main 被实例化后才在多个组件中连续报错。
- 玩家可能看到半初始化世界、空面板或直接崩溃。
- 首个错误日志与最终故障距离太远，难以诊断。
- 不同组件各自补 null 判断，掩盖“配置是启动不变量”的事实。

## 当前项目采用的修复原则

当前 `res://scripts/core/boot.gd` 已在 `_change_to_main_scene()` 中检查 `ConfigDb.is_loaded()`：失败时记录 `GameLog.CONFIG` 并返回，不实例化 Main；成功时才调用 `change_scene_to_file()`。

这是最小 Gate，不等于已经设计完整错误界面，也不负责 Debug/Release 的统一配置错误策略。更广泛的策略仍归 WT-008；WT-052 只保证“配置失败不能进入正式世界”。

`res://tests/integration/boot_config_gate_test.gd` 不改写正式 JSON，而是把 `ConfigDb._load_state` 隔离设置为 `FAILED`，分别代表“文件缺失”和“解析失败”，然后验证 Boot 不会改变当前场景，测试结束再恢复 ConfigDb 状态。正常配置进入 Main 由 full gate 的 boot smoke 覆盖；解析器自身的文件识别仍属于 ConfigDb 的独立职责。

## 什么测试可以稳定发现它

测试必须隔离配置源，不能删除或改写仓库中的正式生成 JSON。Boot gate 测试可以注入 `LoadState.FAILED`；ConfigDb 解析器测试再负责构造隔离的缺失/非法输入。至少覆盖：

1. 必要 JSON 缺失：`ConfigDb.is_loaded()` 为 false，Boot 仍是当前场景，Main 节点不存在。
2. JSON 语法非法：同样阻止 Main，并输出明确的解析失败和启动失败日志。
3. 正常配置：只创建一个 Main，不重复换场景。

测试除了检查日志，还要检查场景树。只断言“出现了错误日志”无法证明 Main 没有继续启动。

## 可迁移判断规则

> 对启动必需资源采用 fail-closed：加载成功是进入下一阶段的显式条件。日志、返回值和状态字段不是 Gate；真正的 Gate 必须阻止后续对象被创建。
