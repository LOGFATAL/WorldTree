# WT-049 AUTO 入口物理安全

对应事项：WT-049
状态：已完成
权威状态入口：[事项总表](../../planning/事项总表.md)

## 这是什么问题

通俗地说，Godot 正在清点“谁进入了哪个碰撞区域”时，代码不能立刻搬动整套区域和碰撞节点。否则就像点名尚未结束便拆教室，点名册会与现场同时变化。

正式链路位于：

- `res://scripts/components/interactable_comp.gd`
- `res://scripts/world/regions/region_host_ctrl.gd`
- `res://tests/integration/region_travel_test.gd`

AUTO 入口的 `body_entered` 是物理服务器在刷新查询结果时发出的。旧实现会在 `_on_body_entered()` 中同步调用 `request_interaction()`，最终进入 `RegionHostCtrl.request_travel()`。旅行准备会关闭 `PlayerInteractor.monitoring`，后续还会修改区域内的 `Area2D`、`CollisionShape2D` 和地图物理状态。

## 为什么普通手测很难发现

玩家看到的结果可能只是“成功传送”，但控制台已经打印：

```text
Can't change this state while flushing queries
Function blocked during in/out signal
```

如果测试直接调用 `_on_body_entered(player)`，调用栈并不处在真实物理查询刷新期间，因此即使错误实现存在，测试也会通过。低帧率、不同碰撞顺序或入口附近还有其他 Area2D 时，问题才更容易暴露。

## 真实触发顺序

```mermaid
sequenceDiagram
    participant Physics as Godot 物理服务器
    participant Area as InteractableComp
    participant Tree as SceneTree deferred 队列
    participant Host as RegionHostCtrl
    Physics->>Area: body_entered(player)
    Area->>Area: 保存 pending actor
    Area->>Tree: call_deferred(commit)
    Physics-->>Physics: 完成本轮查询刷新
    Tree->>Area: _commit_pending_auto_interaction()
    Area->>Area: 复验 actor、enabled、overlap、can_interact
    Area->>Host: 提交 AUTO 旅行
```

## 错误实现的后果

- Godot 拒绝修改 monitoring 或碰撞状态，运行时输出引擎错误。
- 自动入口可能一次进入触发多次旅行。
- 玩家已经离开入口、入口被禁用或玩家已释放，旧请求仍可能继续执行。
- 测试显示绿色，但真实物理运行路径仍不安全。

## 当前项目采用的修复原则

`InteractableComp._on_body_entered()` 现在只登记一次待处理请求，并通过 `call_deferred()` 延迟提交。`_commit_pending_auto_interaction()` 提交前重新检查：

1. 触发模式仍为 `AUTO_BODY_ENTER`，入口仍然 `enabled`。
2. Actor 仍是有效实例，交互区域仍在场景树中。
3. `overlaps_body(actor)` 仍为真。
4. `can_interact(actor)` 仍然通过。

`_auto_request_pending` 同时保证同一轮物理进入只排队一次。这不是简单“延迟一帧”，而是“延迟后必须重新验证事实”。

## 什么测试可以稳定发现它

`res://tests/integration/region_travel_test.tscn` 使用正式 Main、InputMap 和玩家的 `move_and_slide()`，让 `CharacterBody2D` 真正进入 `Area2D`，而不是直接调用私有回调。验收至少覆盖：

- 禁用入口产生真实 `body_entered`，但不开始旅行。
- 离开后再次进入只新增一次事件并完成一次旅行。
- deferred 提交前玩家已经离开。
- deferred 提交前 Actor 已经释放。
- 地表到后山、后山到地表的双向 AUTO 旅行。

`res://tools/quality/run_quality_gate.ps1` 还会扫描测试输出，专门拒绝 `flushing queries` 和 `in/out signal` 错误，避免业务测试退出码为 0 时漏报。

## 可迁移判断规则

凡是处于 `body_entered`、`area_entered`、`body_exited`、`area_exited` 回调中，并准备修改碰撞、monitoring、场景树或区域激活状态时，使用同一规则：

> 物理回调只记录意图；在安全时点提交；提交前重新验证对象、范围和业务条件。
