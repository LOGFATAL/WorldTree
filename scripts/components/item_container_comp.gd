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

# 容器格子数量增加时发出。
# previous_count：扩容前的格子数量。
# current_count：扩容后的格子数量。
signal slot_count_changed(previous_count: int, current_count: int)

# 场景创建时拥有的初始格子数量。
@export_range(1, 200, 1) var initial_slot_count: int = 12

# 容器内部的格子数据；null 表示空格子。
var _slots: Array[ItemSlot] = []


# 节点就绪时在尚未初始化的情况下建立普通默认槽位。
# 形参：无。
func _ready() -> void:
	if _slots.is_empty():
		setup_default_slots(initial_slot_count)


# 建立使用物品默认堆叠上限的普通槽位。
# slot_count：需要创建的槽位数量。
func setup_default_slots(slot_count: int) -> void:
	assert(slot_count > 0, "ItemContainerComp：默认槽位数量必须大于 0。")
	assert(_is_container_empty(), "ItemContainerComp：不能覆盖仍保存物品的槽位。")

	var previous_count := _slots.size()
	_slots.clear()
	for slot_id in slot_count:
		_slots.append(ItemSlot.new(slot_id))

	initial_slot_count = slot_count
	if is_node_ready() and previous_count != slot_count:
		slot_count_changed.emit(previous_count, slot_count)


# 根据 Luban 存储组配置建立设施槽位。
# slot_infos：指定存储组包含的槽位配置。
func setup_configured_slots(slot_infos: Array[GlobalConfig.StorageSlotInfo]) -> void:
	assert(not slot_infos.is_empty(), "ItemContainerComp：设施存储组至少需要一个槽位。")
	assert(_is_container_empty(), "ItemContainerComp：不能覆盖仍保存物品的槽位。")

	var previous_count := _slots.size()
	_slots.clear()

	for info: GlobalConfig.StorageSlotInfo in slot_infos:
		assert(info.slot_id == _slots.size(), "ItemContainerComp：slot_id 必须从 0 开始连续排列。")
		_slots.append(ItemSlot.from_config(info))

	initial_slot_count = _slots.size()
	if is_node_ready() and previous_count != _slots.size():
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


# 预检一批物品能否完整转移到目标容器，不修改任何状态。
# target：接收物品的目标容器。
# items：准备转移的物品堆列表。
func can_transfer_items_to(target: ItemContainerComp, items: Array[ItemStack]) -> bool:
	if target == null or target == self or items.is_empty():
		return false
	if _build_removed_slots(items).is_empty():
		return false
	return not target._build_added_slots(items).is_empty()


# 原子地把一批物品转移到目标容器。
# target：接收物品的目标容器。
# items：准备转移的物品堆列表。
func try_transfer_items_to(target: ItemContainerComp, items: Array[ItemStack]) -> bool:
	if target == null or target == self or items.is_empty():
		return false

	var source_next_slots := _build_removed_slots(items)
	if source_next_slots.is_empty():
		return false

	var target_next_slots := target._build_added_slots(items)
	if target_next_slots.is_empty():
		return false

	var source_previous_slots := _slots
	var target_previous_slots := target._slots
	var source_previous_amounts := _capture_item_amounts(items)
	var target_previous_amounts := target._capture_item_amounts(items)

	_slots = source_next_slots
	target._slots = target_next_slots

	_emit_slot_changes(source_previous_slots, source_previous_amounts)
	target._emit_slot_changes(target_previous_slots, target_previous_amounts)
	return true


# 预检一种物品能否完整转移到目标容器。
# target：接收物品的目标容器。
# item_id：准备转移的物品配置 ID。
# amount：准备转移的数量。
func can_transfer_item_to(target: ItemContainerComp, item_id: int, amount: int) -> bool:
	var items: Array[ItemStack] = [ItemStack.new(item_id, amount)]
	return can_transfer_items_to(target, items)


# 原子地把一种物品转移到目标容器。
# target：接收物品的目标容器。
# item_id：准备转移的物品配置 ID。
# amount：准备转移的数量。
func try_transfer_item_to(target: ItemContainerComp, item_id: int, amount: int) -> bool:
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


# 创建全部槽位的深层副本，用于事务模拟。
# 形参：无。
func _copy_slots() -> Array[ItemSlot]:
	var copied_slots: Array[ItemSlot] = []
	for slot: ItemSlot in _slots:
		copied_slots.append(slot.copy())
	return copied_slots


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
		item_amount_changed.emit(item_id, previous_amounts[item_id], get_amount(item_id))


# 判断两个可为空的格子内容是否完全一致。
# left：左侧格子内容。
# right：右侧格子内容。
func _stacks_equal(left: ItemStack, right: ItemStack) -> bool:
	if left == null or right == null:
		return left == right
	return left.item_id == right.item_id and left.amount == right.amount


# 将一种物品分配到槽位副本，优先补充已有堆叠。
# slots：准备修改的槽位副本。
# item_id：需要加入的物品配置 ID。
# amount：需要加入的数量。
func _add_item_to_slots(slots: Array[ItemSlot], item_id: int, amount: int) -> bool:
	var remaining := amount

	for slot: ItemSlot in slots:
		if slot.get_amount(item_id) <= 0:
			continue
		remaining -= slot.add_item(item_id, remaining)
		if remaining == 0:
			return true

	for slot: ItemSlot in slots:
		if not slot.is_empty():
			continue
		remaining -= slot.add_item(item_id, remaining)
		if remaining == 0:
			return true

	return false