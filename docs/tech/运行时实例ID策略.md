# 运行时实例 ID 策略

本文记录 `simple_purifier_0001` 这类运行时实例 ID 的生成规则。它解决的是“同一种对象在地图上出现多份时，存档、交互和调试如何区分具体哪一份”的问题。

## 三种 ID 的区别

- 类型 ID：表示它是什么，例如 `simple_purifier`。这个通常来自 `.tres` 定义或 `GameIds` 常量。
- 交互 ID：表示它触发哪类交互，例如 `simple_purifier` 或 `polluted_pool_01`。这个用于 `InteractionRouter` 找到 action。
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

编辑器里手动放在场景里的对象，可以先继续使用固定节点名或固定 `interaction_def_id`。等进入正式建造/存档阶段，如果这些对象也需要被存档系统逐个追踪，再给它们补稳定的实例 ID。

## 读档时怎么避免重复

未来读档有两种可选方式：

- 保存并恢复 `RuntimeInstanceIdService.get_save_data()` 里的计数器。
- 或者读入已有对象后，对每个已有实例调用 `RuntimeInstanceIdService.reserve_instance_id(existing_id)`，让服务把下一个编号推到更后面。

例如存档里已经有 `simple_purifier_0007`，读档后再建一个净化器，就应该生成 `simple_purifier_0008`，而不是重复生成 `0001`。

## 当前边界

本轮只建立 ID 生成服务和文档规则，没有开始做正式建造系统和正式存档落盘。等后续做建造时，新建筑/交互物的实例化流程应统一从这里申请实例 ID。