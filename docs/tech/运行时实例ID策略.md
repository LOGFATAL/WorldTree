# 运行时实例 ID 策略

本文记录 `simple_purifier_0001` 这类运行时实例 ID 的生成规则。它解决的是“同一种对象在地图上出现多份时，存档、交互和调试如何区分具体哪一份”的问题。

## 三种 ID 的区别

- 类型 ID：表示它是什么，例如设施配置中的 `facility_id = 1001`。这个来自 Luban 配置。
- 交互配置：表示指定设施、slot 和指令对应什么动作，由 `InteractionService` 查询并交给 Handler。
- 实例 ID：表示地图上的某一个具体对象，例如 `simple_purifier_0001`、`simple_purifier_0002`。这个用于动态建造、存档和运行时定位。

## 当前规则

运行时实例 ID 不要求手写固定后缀。动态创建对象时，调用：

```gdscript
RuntimeInstanceIdService.allocate_instance_id(&"simple_purifier")
```

服务会按类型自增生成：

```text
simple_purifier_0001
simple_purifier_0002
simple_purifier_0003
```

也就是说，`0001` 不是配置表里写死的编号，而是 `RuntimeInstanceIdService` 根据当前类型的计数器生成的后缀。

## 静态摆放对象怎么处理

编辑器里手动放在场景里的对象继续通过 `FacilityComp.instance_id` 持有稳定实例 ID。后续进入正式建造和存档阶段时，动态对象统一从服务申请 ID，静态对象则保留场景中明确配置的稳定 ID。

## 读档时怎么避免重复

WT-011 当前不保存 allocator 计数器。每局创建 Main 前清空 `RuntimeInstanceIdService`，场景中稳定静态对象进入树时通过 `reserve_instance_id(existing_id)` 重建计数边界。

未来第一个需要动态持久化实例 ID 的系统必须重新评审：根据已保存实体集合调用 `reserve_instance_id()`，或升级 schema 后保存 allocator。不能在没有正式消费者时提前恢复已删除的通用计数器接口。

例如存档里已经有 `simple_purifier_0007`，读档后再建一个净化器，就应该生成 `simple_purifier_0008`，而不是重复生成 `0001`。

## 当前边界

正式存档已经落地，但首版只保存场景中的静态设施，不保存动态建造实体。后续建造系统仍应统一从本服务申请实例 ID，并在设计持久化格式时明确 allocator 的恢复来源。
