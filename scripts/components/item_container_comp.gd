extends Node
class_name ItemContainerComp


# 指定格子的内容发生变化时发出。
# slot_id：发生变化的格子下标。
# previous_stack：变化前的格子副本；原本为空时是 null。
# current_stack：变化后的格子副本；现在为空时是 null。
signal slot_changed(slot_id: int, previous_stack: ItemStack, current_stack: ItemStack)

# 某种物品的总数量发生变化时发出。
# item_id：发生变化的物品配置 ID。
# previous_amount：变化前的总数量。
# current_amount：变化后的总数量。
signal item_amount_changed(item_id: int, previous_amount: int, current_amount: int)

# 容器格子数量发生变化时发出。
# previous_count：扩容前的格子数量。
# current_count：扩容后的格子数量。
signal slot_count_changed(previous_count: int, current_count: int)

# 场景创建时拥有的初始格子数量。
@export_range(1, 200, 1) var initial_slot_count: int = 1

# 容器内部的格子数据；null 表示空格子。
var _slots: Array[ItemSlot] = []


# 节点就绪时在尚未初始化的情况下建立普通默认槽位。
# 形参：无。
func _ready() -> void:
	if _slots.is_empty():
		setup_default_slots(initial_slot_count)


# 建立使用物品默认堆叠上限的普通槽位。
# slot_count：需要创建的槽位数量。
# emit_signals：true 发送普通槽位数量信号；读档恢复时传 false。
func setup_default_slots(slot_count: int, emit_signals: bool = true) -> void:
	assert(slot_count > 0, "ItemContainerComp：默认槽位数量必须大于 0。")
	assert(_is_container_empty(), "ItemContainerComp：不能覆盖仍保存物品的槽位。")

	var previous_count := _slots.size()
	_slots.clear()
	for slot_id in slot_count:
		_slots.append(ItemSlot.new(slot_id))

	initial_slot_count = slot_count
	if emit_signals and is_node_ready() and previous_count != slot_count:
		slot_count_changed.emit(previous_count, slot_count)


# 根据 Luban 存储组配置建立设施槽位。
# slot_infos：指定存储组包含的槽位配置。
# emit_signals：true 发送普通槽位数量信号；读档恢复时传 false。
func setup_configured_slots(slot_infos: Array[GlobalConfig.StorageSlotInfo], emit_signals: bool = true) -> void:
	assert(not slot_infos.is_empty(), "ItemContainerComp：设施存储组至少需要一个槽位。")
	assert(_is_container_empty(), "ItemContainerComp：不能覆盖仍保存物品的槽位。")

	var previous_count := _slots.size()
	_slots.clear()

	for info: GlobalConfig.StorageSlotInfo in slot_infos:
		assert(info.slot_id == _slots.size(), "ItemContainerComp：slot_id 必须从 0 开始连续排列。")
		_slots.append(ItemSlot.from_config(info))

	initial_slot_count = _slots.size()
	if emit_signals and is_node_ready() and previous_count != _slots.size():
		slot_count_changed.emit(previous_count, _slots.size())


# 预检当前容器能否在保留已有物品的情况下应用新槽位配置。
# slot_infos：准备应用的新存储槽位配置。
func can_reconfigure_slots(slot_infos: Array[GlobalConfig.StorageSlotInfo]) -> bool:
	return not _build_reconfigured_slots(slot_infos).is_empty()


# 在保留已有物品的情况下应用已经通过预检的新槽位配置。
# slot_infos：准备应用的新存储槽位配置。
# emit_signals：true 发送普通槽位数量信号；读档恢复时传 false。
func reconfigure_slots(slot_infos: Array[GlobalConfig.StorageSlotInfo], emit_signals: bool = true) -> void:
	var next_slots := _build_reconfigured_slots(slot_infos)
	assert(not next_slots.is_empty(), "ItemContainerComp：不能应用与已有物品不兼容的槽位配置。")

	var previous_count := _slots.size()
	_slots = next_slots
	initial_slot_count = _slots.size()

	if emit_signals and previous_count != _slots.size():
		slot_count_changed.emit(previous_count, _slots.size())


# 判断整个容器是否没有保存任何物品。
# 形参：无。
func _is_container_empty() -> bool:
	for slot: ItemSlot in _slots:
		if not slot.is_empty():
			return false
	return true


# 返回容器当前拥有的格子数量。
# 形参：无。
func get_slot_count() -> int:
	return _slots.size()


# 返回指定槽位中的物品堆副本。
# slot_id：需要读取的稳定槽位 ID。
func get_stack(slot_id: int) -> ItemStack:
	if slot_id < 0 or slot_id >= _slots.size():
		return null

	return _slots[slot_id].get_item()


# 判断指定槽位能否完整保存一个物品堆，不修改真实槽位。
# slot_id：准备接收物品的目标槽位 ID。
# stack：准备完整写入的物品堆。
func can_set_slot_item(slot_id: int, stack: ItemStack) -> bool:
	if slot_id < 0 or slot_id >= _slots.size():
		return false
	if stack == null or not stack.is_valid():
		return false

	var slot_copy := _slots[slot_id].copy()
	return slot_copy.try_set_item(stack)


# 统计指定物品在全部槽位中的总数量。
# item_id：需要查询的物品配置 ID。
func get_amount(item_id: int) -> int:
	var total := 0
	for slot: ItemSlot in _slots:
		total += slot.get_amount(item_id)
	return total


# 返回容器中所有物品的数量总和。
# 形参：无。
func get_total_amount() -> int:
	var total := 0
	for slot: ItemSlot in _slots:
		var stack := slot.get_item()
		if stack != null:
			total += stack.amount
	return total


# 判断容器是否拥有足够数量的指定物品。
# item_id：需要检查的物品配置 ID。
# amount：需要满足的最小数量。
func has_item(item_id: int, amount: int = 1) -> bool:
	return amount <= 0 or get_amount(item_id) >= amount


# 预检容器能否完整接收一批物品，不修改真实格子。
# items：准备放入容器的物品堆列表。
func can_add_items(items: Array[ItemStack]) -> bool:
	return not _build_added_slots(items).is_empty()


# 预检容器能否完整接收一种物品。
# item_id：准备加入的物品配置 ID。
# amount：准备加入的数量。
func can_add_item(item_id: int, amount: int) -> bool:
	var items: Array[ItemStack] = [ItemStack.new(item_id, amount)]
	return can_add_items(items)


# 原子地放入一批物品；任意物品放不下时不会修改容器。
# items：准备放入容器的物品堆列表。
func try_add_items(items: Array[ItemStack]) -> bool:
	var next_slots := _build_added_slots(items)
	if next_slots.is_empty():
		return false

	_commit_slots(next_slots, items)
	return true


# 原子地放入一种物品。
# item_id：需要放入的物品配置 ID。
# amount：需要放入的数量。
func try_add_item(item_id: int, amount: int) -> bool:
	var items: Array[ItemStack] = [ItemStack.new(item_id, amount)]
	return try_add_items(items)


# 预检容器是否能够完整移除一批物品。
# items：准备移除的物品堆列表。
func can_remove_items(items: Array[ItemStack]) -> bool:
	return not _build_removed_slots(items).is_empty()


# 原子地移除一批物品；任意物品不足时不会修改容器。
# items：准备移除的物品堆列表。
func try_remove_items(items: Array[ItemStack]) -> bool:
	var next_slots := _build_removed_slots(items)
	if next_slots.is_empty():
		return false

	_commit_slots(next_slots, items)
	return true


# 预检容器是否拥有足够数量的一种物品。
# item_id：准备移除的物品配置 ID。
# amount：准备移除的数量。
func can_remove_item(item_id: int, amount: int) -> bool:
	var items: Array[ItemStack] = [ItemStack.new(item_id, amount)]
	return can_remove_items(items)


# 原子地移除一种物品。
# item_id：需要移除的物品配置 ID。
# amount：需要移除的数量。
func try_remove_item(item_id: int, amount: int) -> bool:
	var items: Array[ItemStack] = [ItemStack.new(item_id, amount)]
	return try_remove_items(items)


# 在末尾增加普通槽位，不支持缩减。
# additional_count：需要增加的槽位数量。
func expand_slots(additional_count: int) -> bool:
	if additional_count <= 0:
		return false

	var previous_count := _slots.size()
	for offset in additional_count:
		_slots.append(ItemSlot.new(previous_count + offset))

	initial_slot_count = _slots.size()
	slot_count_changed.emit(previous_count, _slots.size())
	return true


# 返回全部物品总数量的副本。
# 形参：无。
func get_all_item_amounts() -> Dictionary[int, int]:
	var totals: Dictionary[int, int] = {}
	for slot: ItemSlot in _slots:
		var stack := slot.get_item()
		if stack != null:
			totals[stack.item_id] = totals.get(stack.item_id, 0) + stack.amount
	return totals


# 导出当前所有非空槽位的存档数据。
# 形参：无。
func get_slot_save_data() -> Array[Dictionary]:
	var result: Array[Dictionary] = []

	for slot_id in _slots.size():
		var stack := _slots[slot_id].get_item()
		if stack == null:
			continue

		result.append({
			"slot_id": slot_id,
			"item_id": stack.item_id,
			"amount": stack.amount,
		})

	return result


# 预检当前槽位配置能否完整恢复指定存档数据。
# slot_data：准备恢复的槽位存档数组。
func can_restore_slot_save_data(slot_data: Array) -> bool:
	return not _build_restored_slots(slot_data).is_empty()


# 无副作用地验证一组设施槽位配置能否完整接收指定存档内容。
# slot_infos：存档等级对应的设施槽位配置。
# slot_data：准备恢复的槽位存档数组。
func can_restore_configured_slot_save_data(
	slot_infos: Array[GlobalConfig.StorageSlotInfo],
	slot_data: Array
) -> bool:
	var configured_slots := _build_empty_configured_slots(slot_infos)
	if configured_slots.is_empty():
		return false
	return not _build_restored_slots_from(configured_slots, slot_data).is_empty()


# 原子恢复槽位存档；读档时可以静默提交，不发送普通物品变化信号。
# slot_data：准备恢复的槽位存档数组。
# emit_signals：true 发送普通物品变化信号；读档恢复时传 false。
func restore_slot_save_data(slot_data: Array, emit_signals: bool = true) -> bool:
	var next_slots := _build_restored_slots(slot_data)
	if next_slots.is_empty():
		return false

	if not emit_signals:
		_slots = next_slots
		return true

	var affected_items: Array[ItemStack] = []
	for slot: ItemSlot in _slots:
		var stack := slot.get_item()
		if stack != null:
			affected_items.append(stack)

	for slot: ItemSlot in next_slots:
		var stack := slot.get_item()
		if stack != null:
			affected_items.append(stack)

	_commit_slots(next_slots, affected_items)
	return true


# 尝试把指定源槽中的物品转移到指定目标槽。
# target：目标物品容器；可以是当前容器本身。
# source_slot_id：源槽的稳定 ID。
# target_slot_id：目标槽的稳定 ID。
# item_id：鼠标选择时记录的物品 ID，用于防止源槽物品已经变化。
# requested_amount：本次请求转移的最大数量。
func try_transfer_slot_to_slot(
	target: ItemContainerComp,
	source_slot_id: int,
	target_slot_id: int,
	item_id: int,
	requested_amount: int
) -> SystemResult:
	if not is_instance_valid(target):
		return SystemResult.failure("目标容器已经失效。")
	if requested_amount <= 0:
		return SystemResult.failure("转移数量必须大于零。")
	if source_slot_id < 0 or source_slot_id >= _slots.size():
		return SystemResult.failure("源槽不存在。")
	if target_slot_id < 0 or target_slot_id >= target._slots.size():
		return SystemResult.failure("目标槽不存在。")
	if target == self and source_slot_id == target_slot_id:
		return SystemResult.failure("源槽和目标槽不能相同。")

	var source_stack := self.get_stack(source_slot_id)
	if source_stack == null:
		return SystemResult.failure("源槽已经为空。")
	if source_stack.item_id != item_id:
		return SystemResult.failure("源槽中的物品已经发生变化。")

	var selected_amount := mini(requested_amount, source_stack.amount)
	var source_next_slots := _copy_slots()
	var target_next_slots := source_next_slots if target == self else target._copy_slots()
	var source_slot := source_next_slots[source_slot_id]
	var target_slot := target_next_slots[target_slot_id]
	var target_stack := target_slot.get_item()

	if target_stack != null and not source_stack.can_merge_with(target_stack):
		if target != self:
			return SystemResult.failure("不同容器之间不能交换不同物品。")
		if selected_amount != source_stack.amount:
			return SystemResult.failure("只有完整物品堆才能交换。")

		var affected_items: Array[ItemStack] = [source_stack, target_stack]
		if not source_slot.try_set_item(target_stack):
			return SystemResult.failure("源槽不能接收目标物品。")
		if not target_slot.try_set_item(source_stack):
			return SystemResult.failure("目标槽不能接收源物品。")

		_commit_slots(source_next_slots, affected_items)
		return SystemResult.success("物品交换完成。", {
			"item_id": item_id,
			"requested_amount": selected_amount,
			"transferred_amount": selected_amount,
			"remaining_amount": 0,
			"swapped": true,
		})

	var transferred_amount := target_slot.add_item(item_id, selected_amount)
	if transferred_amount <= 0:
		return SystemResult.failure("目标槽已满或不接受该物品。")

	var removed_amount := source_slot.remove_item(item_id, transferred_amount)
	assert(removed_amount == transferred_amount, "ItemContainerComp：目标槽写入后源槽未能移除相同数量。")

	var affected_items: Array[ItemStack] = [ItemStack.new(item_id, transferred_amount)]
	if target == self:
		_commit_slots(source_next_slots, affected_items)
	else:
		_commit_transfer(target, source_next_slots, target_next_slots, affected_items)

	var remaining_amount := selected_amount - transferred_amount
	var message := "物品转移完成。" if remaining_amount == 0 else "目标空间不足，已完成部分转移。"
	return SystemResult.success(message, {
		"item_id": item_id,
		"requested_amount": selected_amount,
		"transferred_amount": transferred_amount,
		"remaining_amount": remaining_amount,
		"swapped": false,
	})


# 尝试交换两个不同容器中指定槽位的完整物品堆。
# target：参与交换的另一个物品容器。
# source_slot_id：当前容器中的源槽位 ID。
# target_slot_id：目标容器中的目标槽位 ID。
func try_swap_slots(target: ItemContainerComp, source_slot_id: int, target_slot_id: int) -> SystemResult:
	if not is_instance_valid(target):
		return SystemResult.failure("交换目标容器已经失效。")
	if target == self:
		return SystemResult.failure("同一容器内的交换应使用普通槽位转移。")
	if source_slot_id < 0 or source_slot_id >= _slots.size():
		return SystemResult.failure("交换源槽不存在。")
	if target_slot_id < 0 or target_slot_id >= target._slots.size():
		return SystemResult.failure("交换目标槽不存在。")

	var source_stack := self.get_stack(source_slot_id)
	var target_stack := target.get_stack(target_slot_id)
	if source_stack == null:
		return SystemResult.failure("交换源槽已经为空。")
	if target_stack == null:
		return SystemResult.failure("交换目标槽已经为空。")
	if source_stack.can_merge_with(target_stack):
		return SystemResult.failure("相同物品应该执行合并而不是交换。")

	var source_next_slots := _copy_slots()
	var target_next_slots := target._copy_slots()
	var source_slot := source_next_slots[source_slot_id]
	var target_slot := target_next_slots[target_slot_id]

	if not source_slot.try_set_item(target_stack):
		return SystemResult.failure("源槽不能接收目标物品。")
	if not target_slot.try_set_item(source_stack):
		return SystemResult.failure("目标槽不能接收源物品。")

	var affected_items: Array[ItemStack] = [source_stack, target_stack]
	_commit_transfer(target, source_next_slots, target_next_slots, affected_items)

	return SystemResult.success("物品交换完成。", {
		"source_item_id": source_stack.item_id,
		"source_amount": source_stack.amount,
		"target_item_id": target_stack.item_id,
		"target_amount": target_stack.amount,
		"swapped": true,
	})


# 尝试把指定源槽中的物品自动分配到目标容器。
# target：接收物品的目标容器。
# source_slot_id：被点击源槽的稳定 ID。
# item_id：点击时记录的物品 ID，用于防止源槽物品变化。
# requested_amount：本次请求转移的最大数量。
func try_transfer_slot_to_container(
	target: ItemContainerComp,
	source_slot_id: int,
	item_id: int,
	requested_amount: int
) -> SystemResult:
	if not is_instance_valid(target):
		return SystemResult.failure("目标容器已经失效。")
	if target == self:
		return SystemResult.failure("快速转移需要不同的源容器和目标容器。")
	if requested_amount <= 0:
		return SystemResult.failure("转移数量必须大于零。")
	if source_slot_id < 0 or source_slot_id >= _slots.size():
		return SystemResult.failure("源槽不存在。")

	var source_stack := self.get_stack(source_slot_id)
	if source_stack == null:
		return SystemResult.failure("源槽已经为空。")
	if source_stack.item_id != item_id:
		return SystemResult.failure("源槽中的物品已经发生变化。")

	var selected_amount := mini(requested_amount, source_stack.amount)
	var source_next_slots := _copy_slots()
	var target_next_slots := target._copy_slots()
	var transferred_amount := _add_item_partially_to_slots(target_next_slots, item_id, selected_amount)
	if transferred_amount <= 0:
		return SystemResult.failure("目标容器已满或不接受该物品。")

	var source_slot := source_next_slots[source_slot_id]
	var removed_amount := source_slot.remove_item(item_id, transferred_amount)
	assert(removed_amount == transferred_amount, "ItemContainerComp：目标容器写入后源槽未能移除相同数量。")

	var affected_items: Array[ItemStack] = [ItemStack.new(item_id, transferred_amount)]
	_commit_transfer(target, source_next_slots, target_next_slots, affected_items)

	var remaining_amount := selected_amount - transferred_amount
	var message := "物品快速转移完成。" if remaining_amount == 0 else "目标空间不足，已完成部分转移。"
	return SystemResult.success(message, {
		"item_id": item_id,
		"requested_amount": selected_amount,
		"transferred_amount": transferred_amount,
		"remaining_amount": remaining_amount,
	})


# 尝试把当前容器中所有同 ID 物品自动分配到目标容器。
# target：接收物品的目标容器。
# item_id：需要批量转移的物品 ID。
# preferred_source_slot_id：玩家点击的源槽 ID，该槽优先被扣除。
func try_transfer_all_matching_to_container(
	target: ItemContainerComp,
	item_id: int,
	preferred_source_slot_id: int
) -> SystemResult:
	if not is_instance_valid(target):
		return SystemResult.failure("目标容器已经失效。")
	if target == self:
		return SystemResult.failure("批量快速转移需要不同的源容器和目标容器。")
	if item_id <= 0:
		return SystemResult.failure("批量转移的物品 ID 无效。")
	if preferred_source_slot_id < 0 or preferred_source_slot_id >= _slots.size():
		return SystemResult.failure("被点击的源槽不存在。")

	var preferred_stack := self.get_stack(preferred_source_slot_id)
	if preferred_stack == null:
		return SystemResult.failure("被点击的源槽已经为空。")
	if preferred_stack.item_id != item_id:
		return SystemResult.failure("被点击源槽中的物品已经发生变化。")

	var source_slot_ids: Array[int] = [preferred_source_slot_id]
	var requested_amount := preferred_stack.amount

	for slot_id in range(_slots.size()):
		if slot_id == preferred_source_slot_id:
			continue

		var stack := self.get_stack(slot_id)
		if stack == null or stack.item_id != item_id:
			continue

		source_slot_ids.append(slot_id)
		requested_amount += stack.amount

	var source_next_slots := _copy_slots()
	var target_next_slots := target._copy_slots()
	var transferred_amount := _add_item_partially_to_slots(target_next_slots, item_id, requested_amount)
	if transferred_amount <= 0:
		return SystemResult.failure("目标容器已满或不接受该物品。")

	var remaining_to_remove := transferred_amount
	for slot_id in source_slot_ids:
		var removed_amount := source_next_slots[slot_id].remove_item(item_id, remaining_to_remove)
		remaining_to_remove -= removed_amount
		if remaining_to_remove == 0:
			break

	assert(remaining_to_remove == 0, "ItemContainerComp：批量目标写入后未能从源槽移除相同数量。")

	var affected_items: Array[ItemStack] = [ItemStack.new(item_id, transferred_amount)]
	_commit_transfer(target, source_next_slots, target_next_slots, affected_items)

	var remaining_amount := requested_amount - transferred_amount
	var message := "全部同类物品转移完成。" if remaining_amount == 0 else "目标空间不足，已完成部分批量转移。"
	return SystemResult.success(message, {
		"item_id": item_id,
		"requested_amount": requested_amount,
		"transferred_amount": transferred_amount,
		"remaining_amount": remaining_amount,
		"source_slot_count": source_slot_ids.size(),
		"preferred_source_slot_id": preferred_source_slot_id,
	})


# 预检一批物品能否完整转移到目标容器，不修改任何状态。
# target：接收物品的目标容器。
# items：准备转移的物品堆列表。
func can_transfer_items_to(target: Variant, items: Array[ItemStack]) -> bool:
	if not is_instance_valid(target) or not target is ItemContainerComp or items.is_empty():
		return false
	var target_container := target as ItemContainerComp
	if target_container == self:
		return false
	if _build_removed_slots(items).is_empty():
		return false
	return not target_container._build_added_slots(items).is_empty()


# 原子地把一批物品转移到目标容器。
# target：接收物品的目标容器。
# items：准备转移的物品堆列表。
func try_transfer_items_to(target: Variant, items: Array[ItemStack]) -> bool:
	if not is_instance_valid(target) or not target is ItemContainerComp or items.is_empty():
		return false
	var target_container := target as ItemContainerComp
	if target_container == self:
		return false

	var source_next_slots := _build_removed_slots(items)
	if source_next_slots.is_empty():
		return false

	var target_next_slots := target_container._build_added_slots(items)
	if target_next_slots.is_empty():
		return false

	_commit_transfer(target_container, source_next_slots, target_next_slots, items)
	return true


# 预检一种物品能否完整转移到目标容器。
# target：接收物品的目标容器。
# item_id：准备转移的物品配置 ID。
# amount：准备转移的数量。
func can_transfer_item_to(target: Variant, item_id: int, amount: int) -> bool:
	var items: Array[ItemStack] = [ItemStack.new(item_id, amount)]
	return can_transfer_items_to(target, items)


# 原子地把一种物品转移到目标容器。
# target：接收物品的目标容器。
# item_id：准备转移的物品配置 ID。
# amount：准备转移的数量。
func try_transfer_item_to(target: Variant, item_id: int, amount: int) -> bool:
	var items: Array[ItemStack] = [ItemStack.new(item_id, amount)]
	return try_transfer_items_to(target, items)


# 在槽位副本中模拟放入全部物品，失败时返回空数组。
# items：准备模拟放入的物品堆列表。
func _build_added_slots(items: Array[ItemStack]) -> Array[ItemSlot]:
	if items.is_empty():
		return []

	var next_slots := _copy_slots()
	for item: ItemStack in items:
		if item == null or not item.is_valid():
			return []
		if not _add_item_to_slots(next_slots, item.item_id, item.amount):
			return []

	return next_slots


# 在槽位副本中模拟移除全部物品，失败时返回空数组。
# items：准备模拟移除的物品堆列表。
func _build_removed_slots(items: Array[ItemStack]) -> Array[ItemSlot]:
	if items.is_empty():
		return []

	var remaining_by_id: Dictionary[int, int] = {}
	for item: ItemStack in items:
		if item == null or not item.is_valid():
			return []
		remaining_by_id[item.item_id] = remaining_by_id.get(item.item_id, 0) + item.amount

	var next_slots := _copy_slots()
	for slot_index in range(next_slots.size() - 1, -1, -1):
		var stack := next_slots[slot_index].get_item()
		if stack == null:
			continue

		var remaining: int = remaining_by_id.get(stack.item_id, 0)
		if remaining <= 0:
			continue

		var removed_amount := next_slots[slot_index].remove_item(stack.item_id, remaining)
		remaining_by_id[stack.item_id] -= removed_amount

	for remaining: int in remaining_by_id.values():
		if remaining > 0:
			return []

	return next_slots


# 在槽位副本中模拟应用新配置，失败时返回空数组。
# slot_infos：准备模拟应用的新存储槽位配置。
func _build_reconfigured_slots(slot_infos: Array[GlobalConfig.StorageSlotInfo]) -> Array[ItemSlot]:
	if slot_infos.is_empty():
		return []

	var next_slots: Array[ItemSlot] = []

	for slot_index in slot_infos.size():
		var info := slot_infos[slot_index]
		if info == null or info.slot_id != slot_index:
			return []

		if slot_index >= _slots.size():
			next_slots.append(ItemSlot.from_config(info))
			continue

		var slot_copy := _slots[slot_index].copy()
		var existing_stack := slot_copy.get_item()
		slot_copy.apply_config(info)

		if existing_stack != null and not slot_copy.try_set_item(existing_stack):
			return []

		next_slots.append(slot_copy)

	# 新配置删除的只能是末尾空槽，不能删除仍保存物品的槽位。
	for slot_index in range(slot_infos.size(), _slots.size()):
		if not _slots[slot_index].is_empty():
			return []

	return next_slots


# 从设施配置建立不含运行时物品的槽位副本。
# slot_infos：准备应用的设施槽位配置。
func _build_empty_configured_slots(slot_infos: Array[GlobalConfig.StorageSlotInfo]) -> Array[ItemSlot]:
	if slot_infos.is_empty():
		return []

	var result: Array[ItemSlot] = []
	for slot_index in slot_infos.size():
		var info := slot_infos[slot_index]
		if info == null or info.slot_id != slot_index:
			return []
		result.append(ItemSlot.from_config(info))
	return result


# 在当前槽位配置副本中模拟恢复存档内容，失败时返回空数组。
# slot_data：准备模拟恢复的槽位存档数组。
func _build_restored_slots(slot_data: Array) -> Array[ItemSlot]:
	return _build_restored_slots_from(_slots, slot_data)


# 在指定槽位结构副本中模拟恢复存档内容，失败时返回空数组。
# base_slots：提供容量和物品过滤规则的基础槽位。
# slot_data：准备模拟恢复的槽位存档数组。
func _build_restored_slots_from(base_slots: Array[ItemSlot], slot_data: Array) -> Array[ItemSlot]:
	if base_slots.is_empty():
		return []

	var next_slots: Array[ItemSlot] = []
	for slot: ItemSlot in base_slots:
		next_slots.append(slot.copy())
	for slot: ItemSlot in next_slots:
		slot.try_set_item(null)

	var restored_slot_ids: Dictionary[int, bool] = {}

	for raw_slot_data in slot_data:
		if not (raw_slot_data is Dictionary):
			return []

		var data := raw_slot_data as Dictionary
		if not data.has("slot_id") or not data.has("item_id") or not data.has("amount"):
			return []

		var slot_id := int(data["slot_id"])
		var item_id := int(data["item_id"])
		var amount := int(data["amount"])

		if slot_id < 0 or slot_id >= next_slots.size():
			return []
		if restored_slot_ids.has(slot_id):
			return []
		if item_id <= 0 or amount <= 0:
			return []

		var stack := ItemStack.new(item_id, amount)
		if not next_slots[slot_id].try_set_item(stack):
			return []

		restored_slot_ids[slot_id] = true

	return next_slots


# 创建全部槽位的深层副本，用于事务模拟。
# 形参：无。
func _copy_slots() -> Array[ItemSlot]:
	var copied_slots: Array[ItemSlot] = []
	for slot: ItemSlot in _slots:
		copied_slots.append(slot.copy())
	return copied_slots


# 同时提交源容器和目标容器的模拟状态，再发送双方变化信号。
# target：本次转移的目标容器。
# source_next_slots：源容器准备提交的新槽位状态。
# target_next_slots：目标容器准备提交的新槽位状态。
# affected_items：本次转移涉及的物品列表。
func _commit_transfer(
	target: ItemContainerComp,
	source_next_slots: Array[ItemSlot],
	target_next_slots: Array[ItemSlot],
	affected_items: Array[ItemStack]
) -> void:
	assert(is_instance_valid(target), "ItemContainerComp：跨容器事务缺少有效目标容器。")
	assert(target != self, "ItemContainerComp：同一容器内的事务不应使用跨容器提交。")

	var source_previous_slots := _slots
	var target_previous_slots := target._slots
	var source_previous_amounts := _capture_item_amounts(affected_items)
	var target_previous_amounts := target._capture_item_amounts(affected_items)

	# 必须先同时写入双方状态，再允许任何变化信号向外发出。
	_slots = source_next_slots
	target._slots = target_next_slots

	_emit_slot_changes(source_previous_slots, source_previous_amounts)
	target._emit_slot_changes(target_previous_slots, target_previous_amounts)


# 提交模拟状态，并发出相关变化信号。
# next_slots：准备提交的新槽位状态。
# affected_items：本次操作涉及的物品列表。
func _commit_slots(next_slots: Array[ItemSlot], affected_items: Array[ItemStack]) -> void:
	var previous_slots := _slots
	var previous_amounts := _capture_item_amounts(affected_items)
	_slots = next_slots
	_emit_slot_changes(previous_slots, previous_amounts)


# 记录操作涉及物品的当前数量。
# affected_items：本次操作涉及的物品列表。
func _capture_item_amounts(affected_items: Array[ItemStack]) -> Dictionary[int, int]:
	var amounts: Dictionary[int, int] = {}
	for item: ItemStack in affected_items:
		if not amounts.has(item.item_id):
			amounts[item.item_id] = get_amount(item.item_id)
	return amounts


# 对比提交前后的槽位状态，并发出变化信号。
# previous_slots：提交前的槽位数组。
# previous_amounts：提交前的相关物品数量。
func _emit_slot_changes(previous_slots: Array[ItemSlot], previous_amounts: Dictionary[int, int]) -> void:
	assert(previous_slots.size() == _slots.size(), "ItemContainerComp：物品事务不能改变槽位数量。")

	for slot_index in _slots.size():
		assert(previous_slots[slot_index].slot_id == _slots[slot_index].slot_id, "ItemContainerComp：事务不能改变 slot_id。")

		var previous_stack := previous_slots[slot_index].get_item()
		var current_stack := _slots[slot_index].get_item()
		if not _stacks_equal(previous_stack, current_stack):
			slot_changed.emit(_slots[slot_index].slot_id, previous_stack, current_stack)

	for item_id: int in previous_amounts:
		var previous_amount: int = previous_amounts[item_id]
		var current_amount := get_amount(item_id)
		if previous_amount != current_amount:
			item_amount_changed.emit(item_id, previous_amount, current_amount)


# 判断两个可为空的格子内容是否完全一致。
# left：左侧格子内容。
# right：右侧格子内容。
func _stacks_equal(left: ItemStack, right: ItemStack) -> bool:
	if left == null or right == null:
		return left == right
	return left.amount == right.amount and left.can_merge_with(right)


# 尝试把指定数量完整分配到槽位副本。
# slots：准备修改的槽位副本。
# item_id：需要加入的物品配置 ID。
# amount：必须完整加入的数量。
func _add_item_to_slots(slots: Array[ItemSlot], item_id: int, amount: int) -> bool:
	return _add_item_partially_to_slots(slots, item_id, amount) == amount


# 尽可能把指定物品分配到槽位副本，并返回实际加入数量。
# slots：准备修改的槽位副本。
# item_id：需要加入的物品配置 ID。
# requested_amount：请求加入的最大数量。
func _add_item_partially_to_slots(slots: Array[ItemSlot], item_id: int, requested_amount: int) -> int:
	if requested_amount <= 0:
		return 0

	var remaining := requested_amount

	for slot: ItemSlot in slots:
		if slot.get_amount(item_id) <= 0:
			continue
		remaining -= slot.add_item(item_id, remaining)
		if remaining == 0:
			return requested_amount

	for slot: ItemSlot in slots:
		if not slot.is_empty():
			continue
		remaining -= slot.add_item(item_id, remaining)
		if remaining == 0:
			return requested_amount

	return requested_amount - remaining
