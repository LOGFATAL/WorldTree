# WT-053 ProcessingComp 停机重入

对应事项：WT-053
状态：已完成；停机顺序、同步回调重入测试和 full quality gate 均已通过
权威状态入口：[事项总表](../../planning/事项总表.md)

## 这是什么问题

通俗地说，信号不是“稍后通知”，而是在当前函数中立刻打电话给所有监听者。监听者可以在电话尚未挂断时重新启动机器；旧停机函数如果回来后继续关电源，就会把新一轮加工一起关闭。

核心代码是 `res://scripts/components/processing_comp.gd`：

- `_stop_processing()` 清理旧加工轮次。
- `_set_state(State.IDLE)` 同步发送 `state_changed(previous_state, current_state)`。
- UI 或其他监听者可以在该信号回调中调用 `try_start()`。

## 为什么普通手测很难发现

当前 UI 通常不会在收到 IDLE 的同一调用栈里立刻补料并重启，所以鼠标手测很难构造重入。阅读代码时，人也容易把 `emit()` 当成异步事件，忽略 Godot 信号默认同步调用连接的回调。

正常的“停止，再下一帧点击开始”不会触发；只有监听者在 `state_changed(IDLE)` 回调内同步调用 `try_start()` 才会触发。

## 真实触发顺序

```mermaid
sequenceDiagram
    participant Old as 旧 _stop_processing()
    participant Signal as state_changed(IDLE)
    participant Listener as 监听者
    participant New as 新 try_start()
    Old->>Old: 清理旧轮次并设为 IDLE
    Old->>Signal: 同步 emit
    Signal->>Listener: 回调
    Listener->>New: 补料并 try_start()
    New->>New: state=RUNNING，set_process(true)
    New-->>Old: 回到旧调用栈
    Note over Old: 旧栈若此时 set_process(false)，新轮次被冻结
```

## 错误实现的后果

- 状态显示为 RUNNING，但 `_process()` 已关闭，倒计时永远不动。
- 新一轮原料已经扣除，却永远没有产物。
- UI 看起来像随机卡住，重新打开面板也无法恢复计时。
- `processing_stopped` 可能在新一轮已经启动后发出，使监听者看到语义混乱的状态。

## 当前项目采用的修复原则

当前共享工作区把 `_stop_processing()` 中的 `set_process(false)` 移到了 `_set_state(State.IDLE)` 之前。这样 IDLE 信号回调若启动新一轮，新的 `set_process(true)` 不会再被旧调用栈覆盖。

当前 `res://tests/integration/processing_comp_test.gd` 已新增 `_test_idle_signal_reentrant_restart()`：它在 `state_changed(IDLE)` 回调中立即补料并调用 `try_start()`，随后等待计时器并断言新一轮 `remaining_time` 继续下降。这直接覆盖了旧栈关闭新 `_process()` 的核心回归。

旧调用栈仍会在 `_set_state()` 返回后发送 `processing_stopped(stopped_recipe_id, reason)`，其中参数来自停机前快照，只描述旧轮次。专项测试在 IDLE 回调内立即补料并重启，确认最终保持 RUNNING、逐帧处理开启且剩余时间继续下降。

## 什么测试可以稳定发现它

为 `ProcessingComp.state_changed` 连接同步回调：

1. 收到 `current_state == IDLE` 时立即补足原料。
2. 在同一个回调中调用 `try_start(RECIPE_ID)`。
3. 返回旧 `_stop_processing()` 调用栈。

随后断言：

- 最终状态为 `RUNNING`。
- `is_processing()` 或节点 process 状态为启用。
- `remaining_time` 在下一次 `_process(delta)` 后真实下降。
- 新轮次只扣一次原料。
- `processing_stopped` 只描述刚结束的旧轮次，不触发对新轮次的清理。

这个测试必须通过信号回调重入，不能写成“先停止，函数返回后再启动”，后者无法复现旧调用栈覆盖问题。

## 可迁移判断规则

> 发信号前，先把发布者的内部状态整理到任何监听者都可以安全重入的稳定点；信号发出后的旧调用栈不得再执行会覆盖新状态的破坏性操作。
