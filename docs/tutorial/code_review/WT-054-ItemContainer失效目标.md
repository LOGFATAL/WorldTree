# WT-054 ItemContainerComp 失效目标生命周期

对应事项：WT-054
状态：已完成；四个生命周期边界 API 和释放后回归测试均已通过
权威状态入口：[事项总表](../../planning/事项总表.md)

## 这是什么问题

通俗地说，变量里还留着门牌号，不代表房子仍然存在。在 Godot 中，一个节点被 `queue_free()` 后，GDScript 变量可能仍不是 `null`，但它指向的实例已经失效。

相关公开 API 位于 `res://scripts/components/item_container_comp.gd`：

- `can_transfer_items_to()`
- `try_transfer_items_to()`
- `can_transfer_item_to()`
- `try_transfer_item_to()`

单物品 API 会包装参数后转交批量 API，因此四个入口必须共享同一生命周期规则。

## 为什么普通手测很难发现

正常 UI 会在面板关闭时解绑容器，玩家很少能在一次转移调用的前一帧正好销毁目标设施。普通 null 测试也不够：

```gdscript
target.queue_free()
await get_tree().process_frame
```

此时 `target == null` 可能仍为 false，但 `is_instance_valid(target)` 为 false。只有测试真实经过销毁帧，才能覆盖 freed instance。

## 真实触发顺序

```mermaid
sequenceDiagram
    participant UI as ItemContainerView/会话
    participant Target as 目标 ItemContainerComp
    participant Tree as SceneTree
    participant Source as 源 ItemContainerComp
    UI->>Target: 保留引用
    Target->>Tree: queue_free()
    Tree->>Target: 帧末销毁实例
    UI->>Source: try_transfer_items_to(target, items)
    alt 只检查 target == null
        Source->>Target: 调用已释放实例的方法
    else 检查 is_instance_valid(target)
        Source-->>UI: false，无副作用
    end
```

## 错误实现的后果

- 访问 `previously freed instance`，当前物品操作中断。
- 源容器可能已经完成部分准备，但调用方拿不到正常失败结果。
- UI 会话关闭、设施退出区域或区域切换时出现偶发崩溃。
- 单物品和批量 API 行为不一致，调用者必须重复防御。

## 当前项目采用的修复原则

只把 `is_instance_valid()` 写在函数体内仍不够。若参数声明为 `target: ItemContainerComp`，已释放对象会在进入函数体前因类型绑定失败而报错。因此四个公开生命周期边界接受 `Variant`，再在函数体内验证：

```gdscript
if not is_instance_valid(target) or not target is ItemContainerComp:
    return false
var target_container := target as ItemContainerComp
```

验证后立即恢复强类型局部变量，内部事务仍保持 `ItemContainerComp` 类型。两个单物品入口继续委托批量入口。`res://tests/integration/item_slot_transfer_test.gd` 在目标 `queue_free()` 并等待一帧后调用四个 API，确认全部返回 false、源容器不变且不发信号。

## 什么测试可以稳定发现它

1. 创建源、目标两个 `ItemContainerComp`，在源中放入物品。
2. 连接源、目标的 `slot_changed` 和 `item_amount_changed`，记录次数。
3. 对目标调用 `queue_free()`，等待至少一个 `process_frame`。
4. 分别调用四个公开 API。

四个调用都应安全返回 false；源物品、槽位快照和所有信号计数保持不变。测试不能只传 `null`，因为那不是本事项的生命周期边界。

## 可迁移判断规则

> 对场景树对象，`null` 检查只回答“变量是否为空”，`is_instance_valid()` 才回答“实例是否仍能调用”。凡是引用可能跨帧、跨信号或跨场景保存，都要按后者判断。
