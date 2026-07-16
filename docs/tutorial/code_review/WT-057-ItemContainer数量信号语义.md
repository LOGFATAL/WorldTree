# WT-057 ItemContainerComp 数量信号语义

对应事项：WT-057
状态：已完成；no-op 过滤、同容器信号测试和 full quality gate 均已通过
权威状态入口：[事项总表](../../planning/事项总表.md)

## 这是什么问题

通俗地说，把 10 个苹果从背包左格挪到右格，格子变了，但苹果总数没有变。`slot_changed` 应该发送，`item_amount_changed` 不应该发送“10 变成 10”的假变化。

当前逻辑位于 `res://scripts/components/item_container_comp.gd` 的 `_emit_slot_changes()`：

```gdscript
for item_id: int in previous_amounts:
    item_amount_changed.emit(item_id, previous_amounts[item_id], get_amount(item_id))
```

它对所有 affected item 无条件发送数量信号。

## 为什么普通手测很难发现

容器最终物品数量完全正确，UI 格子也会正常刷新，所以玩家看不到明显错误。问题只影响监听信号的消费者，例如任务计数、统计、音效、保存脏标记或未来成就系统。

如果测试只断言最终槽位和总量，就无法发现多余信号；必须记录信号次数和参数。

## 真实触发顺序

```mermaid
sequenceDiagram
    participant User as 玩家拖动物品
    participant Container as ItemContainerComp
    participant Slot as slot_changed 监听者
    participant Amount as item_amount_changed 监听者
    User->>Container: 同容器移动或交换
    Container->>Container: 提交新槽位，总量不变
    Container->>Slot: 槽 A、槽 B 已变化
    Container->>Amount: 错误发送 10 -> 10
```

## 错误实现的后果

- 任务或统计把移动物品误判为获得/失去物品。
- UI、存档或音效执行不必要刷新。
- 消费者被迫额外判断 `previous_amount == current_amount`。
- 信号名称失去可信语义，后续代码无法把它当成真正的变化事件。

## 当前项目采用的修复原则

当前 `_emit_slot_changes()` 仍先比较每个槽位，真实槽位变化继续发送 `slot_changed`。对每个 affected item 计算当前总量，仅当它与 `previous_amounts[item_id]` 不同时才发送 `item_amount_changed`。

该修改不改变物品事务、槽位顺序或跨容器原子提交，只收紧信号语义。`res://tests/integration/item_slot_transfer_test.gd` 记录数量信号次数，验证同容器合并、移动和不同物品交换都不会发 no-op；原有跨容器测试继续验证真实数量变化。

## 什么测试可以稳定发现它

记录两个信号的次数和参数，分别验证：

- 同容器移动同一种物品：有 `slot_changed`，没有 `item_amount_changed`。
- 同容器交换不同物品：相关槽位变化，但两种物品总量信号都不发送。
- 加入或移除物品：数量信号按真实变化各发送一次。
- 跨容器转移：源容器和目标容器分别发送一次真实数量变化。
- 失败事务：两个信号都不发送。

不要只检查数量信号参数是否为 `10 -> 10`；正确合同是这条信号根本不存在。

## 可迁移判断规则

> “操作涉及了某对象”不等于“对象的某个属性发生了变化”。事件名称若声明 changed，就只在 before 与 after 不同的时候发送，让消费者无需重复过滤 no-op。
