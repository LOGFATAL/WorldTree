# WT-055 WorldTreeCtrl 等级信号合同

对应事项：WT-055
状态：已完成；等级提交顺序、回调可见状态测试和 full quality gate 均已通过
权威状态入口：[事项总表](../../planning/事项总表.md)

## 这是什么问题

通俗地说，`FacilityComp.level` 不只是一个数字，它还有一份“改完后通知所有人”的合同。直接写字段等于换了门锁却不通知住户，依赖 `level_changed` 的系统仍以为等级没变。

相关代码：

- `res://scripts/components/facility_comp.gd`
- `res://scripts/systems/world_tree/world_tree_ctrl.gd`
- `res://tests/integration/world_tree_ctrl_test.gd`

`FacilityComp.set_level()` 会先写入新等级，再发送 `level_changed(previous_level, current_level)`。世界树还会发送更具体的 `upgrade_completed(previous_level, current_level)`。

## 为什么普通手测很难发现

直接赋值后，查询 `facility_comp.level` 仍会得到新值，容量也可能已经重配，所以画面看起来正常。只有真正依赖 `level_changed` 的监听者才会漏更新。

整改前的世界树测试只验证等级、容量和 `upgrade_completed`，没有连接 `FacilityComp.level_changed`。因此即使实现绕过 `set_level()`，常规测试仍可能通过。

## 真实触发顺序

```mermaid
sequenceDiagram
    participant Tree as WorldTreeCtrl
    participant Water as Water ItemContainerComp
    participant Facility as FacilityComp
    participant Listener as 等级监听者
    Tree->>Water: reconfigure_slots(target config)
    Tree->>Tree: pending_upgrade_level = 0
    Tree->>Facility: set_level(target_level)
    Facility->>Listener: level_changed(previous, current)
    Note over Listener: 此时容量和 pending 已是最终状态
    Tree->>Listener: upgrade_completed(previous, current)
```

## 错误实现的后果

- 监听等级变化的 UI、解锁或派生状态不刷新。
- 有的消费者收到 `upgrade_completed`，有的只听 `level_changed`，系统观察结果不一致。
- 监听者在回调中看到旧容量或尚未清空的 pending。
- 后续开发者误以为 `level` 是普通公开字段，继续绕过领域入口。

## 当前项目采用的修复原则

正确提交顺序是：

1. 应用目标等级的水槽配置。
2. 清空 `pending_upgrade_level`。
3. 调用 `facility_comp.set_level(target_level)`。
4. 最后发送 `upgrade_completed`。

当前磁盘中的 `complete_pending_upgrade()` 已经采用这套顺序，而不是直接写 `facility_comp.level`。`res://tests/integration/world_tree_ctrl_test.gd` 也已连接两个信号，验证顺序为 `level_changed -> upgrade_completed`，并在等级回调中检查 pending 已清空且水槽已扩容。

专项测试确认 `level_changed` 先于 `upgrade_completed`，且等级回调中已经能观察到新水槽容量、目标等级和清零后的 pending。

## 什么测试可以稳定发现它

同时连接 `facility_comp.level_changed` 和 `ctrl.upgrade_completed`，记录事件顺序与回调内快照。完成升级后断言：

- 两个信号各发送一次。
- 顺序固定为 `level_changed`，然后 `upgrade_completed`。
- `level_changed` 回调读到新等级、新水槽容量。
- 回调读到 `pending_upgrade_level == 0`。
- 再次调用无 pending 的完成操作不会重复发信号。

## 可迁移判断规则

> 当一个字段存在专用 setter 和变化信号时，业务代码不能直接赋值。发布领域变化前先完成所有监听者应该看见的派生状态，再通过唯一入口写入并发信号。
