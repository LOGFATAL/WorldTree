# WT-051 Storage 预检与修复原子性

对应事项：WT-051
状态：已完成；完整预检和三类非法非空配置回归测试均已通过
权威状态入口：[事项总表](../../planning/事项总表.md)

## 这是什么问题

通俗地说，修复设施像先验收施工图再扣款。不能因为仓库目前是空的，就跳过“槽位编号是否连续、配置中是否有空条目”等图纸检查；否则钱扣完后，真正施工才发现图纸非法。

相关链路：

```text
FacilityRepairComp.can_repair()
-> FacilityStorageBinder.can_apply_level()
-> ItemContainerComp.can_reconfigure_slots()
-> 全部通过后 FacilityRepairComp.try_repair() 扣料并提交
```

真实路径包括：

- `res://scripts/components/facility_repair_comp.gd`
- `res://scripts/components/facility_storage_binder.gd`
- `res://scripts/components/item_container_comp.gd`

## 为什么普通手测很难发现

正式 Luban 表通常有效，而且 Lv0 设施的 input/output 容器通常为空。旧 `FacilityStorageBinder.can_apply_level()` 看到空容器就直接返回 true，导致测试只要使用正常配置就无法发现绕过。

真正触发问题需要同时满足：

- 设施处于 Lv0，玩家材料刚好够修复。
- Storage 配置数组非空，但内部包含 `null`、首槽不是 0，或 `slot_id` 中断。
- 容器当前没有物品，刚好走到错误的空容器快捷路径。

## 真实触发顺序

```mermaid
sequenceDiagram
    participant UI as RepairOverlay
    participant Repair as FacilityRepairComp
    participant Binder as FacilityStorageBinder
    participant Bag as 玩家背包
    participant Storage as ItemContainerComp
    UI->>Repair: try_repair(player_items)
    Repair->>Binder: can_apply_level(1)
    Binder-->>Repair: 错误地返回 true
    Repair->>Bag: try_remove_items(costs)
    Bag-->>Repair: 材料已扣除并发信号
    Repair->>Binder: apply_level(1)
    Binder->>Storage: reconfigure_slots(invalid config)
    Storage-->>Repair: assert 失败
```

## 错误实现的后果

- 玩家材料已经扣除，设施仍停留在 Lv0。
- input/output 容器可能只有部分完成配置。
- 视觉、交互 slot、等级和背包之间出现不一致。
- assert 终止了流程，但 assert 不是事务回滚机制。

## 当前项目采用的修复原则

`FacilityRepairComp.can_repair()` 先检查材料，再遍历全部 `storage_binders`。只有所有 Binder 都通过，`try_repair()` 才开始扣料。

当前共享工作区已删除 Binder 的空容器快捷返回。`can_apply_level()` 现在无论容器是否为空，都把配置交给 `ItemContainerComp.can_reconfigure_slots()` 做完整的无副作用模拟。

这符合正确原则。`res://tests/integration/facility_repair_flow_test.gd` 的正式修复事务矩阵分别注入数组中的 `null`、首槽非 0 和 `0 -> 2` 中间断档。三种配置都在扣料前失败，玩家材料、全部容器、等级、视觉和交互路由保持不变。

## 什么测试可以稳定发现它

建立 Lv0 修复 fixture，让玩家材料刚好满足，并分别注入：

- 数组中含 `null` 的 `StorageSlotInfo`。
- 第一个 `slot_id` 不为 0。
- `slot_id` 从 0 跳到 2。

每个案例调用正式 `try_repair()`，而不是只测试私有校验。失败后断言：

- 玩家背包数量完全不变，且没有数量变化信号。
- input/output 的槽位和物品不变。
- `FacilityComp.level` 仍为 0。
- broken/active 视觉不变。
- `InteractableComp.slot`、`action_target` 不变。
- `repair_completed` 没有发送。

## 可迁移判断规则

> “当前数据为空”只能减少兼容性检查，不能跳过结构合法性检查。所有可能失败的步骤必须先在副本上完整预演；第一次真实写入之后，剩余步骤应当由预检保证不会失败。
