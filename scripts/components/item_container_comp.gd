extends Node
class_name ItemContainerComp

# 通用物品容器组件：独占槽位状态，并提供计划、原子增减、转移、重装和存档能力。

# 槽位计划刚建立、尚未写入真实容器。
const SLOT_PLAN_PREPARED: StringName = &"prepared"

# 槽位计划已经静默写入、尚未发布信号。
const SLOT_PLAN_COMMITTED: StringName = &"committed"

# 槽位计划已经完成信号发布。
const SLOT_PLAN_PUBLISHED: StringName = &"published"

# 槽位计划的静默写入已经回滚。
const SLOT_PLAN_ROLLED_BACK: StringName = &"rolled_back"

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


# 无副作用地建立完整扣除一批物品的槽位计划。
# items：准备按 item_id 汇总并完整扣除的物品堆。
func build_remove_plan(items: Array[ItemStack]) -> SystemResult:
	var normalized := _normalize_item_stacks(items)
	if normalized.is_empty():
		return SystemResult.failure("待扣除物品为空或无效。")
	var expected_slots := _copy_slots()
	var next_slots := _build_removed_slots(normalized)
	if next_slots.is_empty():
		return SystemResult.failure("容器物品不足。")
	return _build_slot_plan_result(expected_slots, next_slots, normalized, [], [], {})


# 无副作用地建立两个容器之间完整转移一批物品的双方槽位计划。
# target：接收物品的有效目标容器，不能与当前源容器相同。
# items：准备按 item_id 汇总并完整转移的物品堆。
func build_transfer_plan(target: ItemContainerComp, items: Array[ItemStack]) -> SystemResult:
	if not is_instance_valid(target) or target == self:
		return SystemResult.failure("跨容器转移目标无效。")
	var normalized := _normalize_item_stacks(items)
	if normalized.is_empty():
		return SystemResult.failure("待转移物品为空或无效。")

	var source_expected_slots := _copy_slots()
	var source_next_slots := _build_removed_slots(normalized)
	if source_next_slots.is_empty():
		return SystemResult.failure("源容器物品不足。")
	var target_expected_slots := target._copy_slots()
	var target_next_slots := target._build_added_slots(normalized)
	if target_next_slots.is_empty():
		return SystemResult.failure("目标容器空间不足或不接受物品。")

	var source_result := _build_slot_plan_result(
		source_expected_slots, source_next_slots, normalized, [], [], {}
	)
	var target_result := target._build_slot_plan_result(
		target_expected_slots, target_next_slots, normalized, normalized, [], {}
	)
	return SystemResult.success("跨容器转移计划已经建立。", {
		"source_plan": source_result.changes,
		"target_plan": target_result.changes,
		"items": _copy_item_stacks(normalized),
	})


# 无副作用地建立保留物品并应用新槽位配置的计划。
# slot_infos：准备应用的完整槽位配置。
func build_reconfigure_plan(slot_infos: Array[GlobalConfig.StorageSlotInfo]) -> SystemResult:
	var expected_slots := _copy_slots()
	var next_slots := _build_reconfigured_slots(slot_infos)
	if next_slots.is_empty():
		return SystemResult.failure("目标槽位配置无效或不能容纳当前物品。")
	var affected_items := _get_items_from_slots(expected_slots)
	for item: ItemStack in _get_items_from_slots(next_slots):
		affected_items.append(item)
	return _build_slot_plan_result(expected_slots, next_slots, affected_items, [], [], {})


# 原子地从指定槽位移除精确数量，不会改动其他同类物品槽位。
# slot_id：准备移除物品的稳定槽位 ID。
# item_id：准备移除的物品配置 ID。
# amount：必须从该槽位移除的精确数量。
func try_remove_from_slot(slot_id: int, item_id: int, amount: int) -> bool:
	if slot_id < 0 or slot_id >= _slots.size() or item_id <= 0 or amount <= 0:
		return false

	var next_slots := _copy_slots()
	if next_slots[slot_id].remove_item(item_id, amount) != amount:
		return false

	_commit_slots(next_slots, [ItemStack.new(item_id, amount)])
	return true


# 无副作用地建立末尾增加普通槽位的计划，不支持缩减。
# additional_count：需要增加的槽位数量。
func build_expand_plan(additional_count: int) -> SystemResult:
	if additional_count <= 0:
		return SystemResult.failure("扩容槽位数量必须大于零。")
	var expected_slots := _copy_slots()
	var next_slots := _copy_slots()
	var previous_count := next_slots.size()
	for offset in additional_count:
		next_slots.append(ItemSlot.new(previous_count + offset))
	return _build_slot_plan_result(expected_slots, next_slots, [], [], [], {})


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
	return _get_slot_save_data_from(_slots)


# 无副作用地规划一批物品可以接收的部分和必须溢出的部分。
# items：准备按 item_id 升序尽量放入容器的物品堆。
func build_partial_add_plan(items: Array[ItemStack]) -> SystemResult:
	var normalized := _normalize_item_stacks(items)
	if normalized.is_empty():
		return SystemResult.failure("待加入物品为空或无效。")

	var expected_slots := _copy_slots()
	var next_slots := _copy_slots()
	var accepted: Array[ItemStack] = []
	var overflow: Array[ItemStack] = []

	for item: ItemStack in normalized:
		var accepted_amount := _add_item_partially_to_slots(next_slots, item.item_id, item.amount)
		if accepted_amount > 0:
			accepted.append(ItemStack.new(item.item_id, accepted_amount))
		if accepted_amount < item.amount:
			overflow.append(ItemStack.new(item.item_id, item.amount - accepted_amount))

	return _build_slot_plan_result(expected_slots, next_slots, normalized, accepted, overflow, {})


# 按当前槽位配置确定性重装旧存档内容，并输出无法容纳的合法物品。
# slot_data：按旧 slot_id 升序保存的非空槽位数据。
func build_restore_repack_plan(slot_data: Array) -> SystemResult:
	return _build_restore_repack_plan_from(_slots, slot_data)


# 按指定设施槽位配置确定性重装旧存档内容，并输出无法容纳的合法物品。
# slot_infos：保存等级在当前配置中对应的完整槽位规则。
# slot_data：按旧 slot_id 升序保存的非空槽位数据。
func build_configured_restore_repack_plan(
	slot_infos: Array[GlobalConfig.StorageSlotInfo],
	slot_data: Array
) -> SystemResult:
	var configured_slots := _build_empty_configured_slots(slot_infos)
	if configured_slots.is_empty():
		return SystemResult.failure("目标设施槽位配置无效。")
	return _build_restore_repack_plan_from(configured_slots, slot_data)


# 提交由当前容器生成且尚未过期的槽位计划。
# plan：当前容器任一 build_*_plan() 返回的 changes。
# emit_signals：true 在提交后立即发布普通容器变化信号；组合事务传 false。
func commit_slot_plan(plan: Dictionary, emit_signals: bool = true) -> bool:
	if not _is_owned_slot_plan_in_state(plan, SLOT_PLAN_PREPARED):
		return false
	var expected_slots := _get_plan_slots(plan, "expected_slots")
	var next_slots := _get_plan_slots(plan, "next_slots")
	if expected_slots.is_empty() or next_slots.is_empty() or not _slot_states_equal(_slots, expected_slots):
		return false
	_slots = _copy_slot_array(next_slots)
	initial_slot_count = _slots.size()
	plan["state"] = SLOT_PLAN_COMMITTED
	return publish_slot_plan(plan) if emit_signals else true


# 发布已经静默提交的槽位计划，并使用计划快照发送普通容器信号。
# plan：当前容器已经成功 commit_slot_plan(plan, false) 的计划。
func publish_slot_plan(plan: Dictionary) -> bool:
	if not _is_owned_slot_plan_in_state(plan, SLOT_PLAN_COMMITTED):
		return false
	var expected_slots := _get_plan_slots(plan, "expected_slots")
	var next_slots := _get_plan_slots(plan, "next_slots")
	var affected_items := _get_plan_items(plan, "affected_items")
	if expected_slots.is_empty() or next_slots.is_empty() or not _slot_states_equal(_slots, next_slots):
		return false
	plan["state"] = SLOT_PLAN_PUBLISHED
	_emit_planned_slot_changes(expected_slots, next_slots, affected_items)
	return true


# 静默回滚已经提交但尚未发布的槽位计划。
# plan：当前容器处于 committed 状态的计划。
func rollback_slot_plan(plan: Dictionary) -> bool:
	if not _is_owned_slot_plan_in_state(plan, SLOT_PLAN_COMMITTED):
		return false
	var expected_slots := _get_plan_slots(plan, "expected_slots")
	var next_slots := _get_plan_slots(plan, "next_slots")
	if expected_slots.is_empty() or next_slots.is_empty() or not _slot_states_equal(_slots, next_slots):
		return false
	_slots = _copy_slot_array(expected_slots)
	initial_slot_count = _slots.size()
	plan["state"] = SLOT_PLAN_ROLLED_BACK
	return true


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


# 在指定槽位规则上规划确定性存档重装，不修改当前容器。
# base_slots：当前配置下提供容量与过滤规则的空槽位结构。
# slot_data：旧存档中的非空槽位数据。
func _build_restore_repack_plan_from(base_slots: Array[ItemSlot], slot_data: Array) -> SystemResult:
	if base_slots.is_empty():
		return SystemResult.failure("容器缺少可用槽位配置。")

	var next_slots := _copy_empty_slot_array(base_slots)
	var pending_by_id: Dictionary[int, int] = {}
	var removed_invalid: Dictionary[int, int] = {}
	var previous_slot_id := -1

	for raw_slot: Variant in slot_data:
		if not raw_slot is Dictionary:
			return SystemResult.failure("槽位存档条目必须是 Dictionary。")
		var data := raw_slot as Dictionary
		if data.size() != 3 or not data.has_all(["slot_id", "item_id", "amount"]):
			return SystemResult.failure("槽位存档条目字段无效。")
		if not _is_saved_nonnegative_integer(data["slot_id"]):
			return SystemResult.failure("槽位存档 slot_id 无效。")
		if not _is_saved_positive_integer(data["item_id"]) or not _is_saved_positive_integer(data["amount"]):
			return SystemResult.failure("槽位存档物品或数量无效。")

		var slot_id := int(data["slot_id"])
		var item_id := int(data["item_id"])
		var amount := int(data["amount"])
		if slot_id <= previous_slot_id:
			return SystemResult.failure("槽位存档必须按 slot_id 严格升序且不重复。")
		previous_slot_id = slot_id

		if ConfigDb.item.get_item(item_id) == null:
			removed_invalid[item_id] = removed_invalid.get(item_id, 0) + amount
			continue

		var placed_amount := 0
		if slot_id < next_slots.size():
			placed_amount = next_slots[slot_id].add_item(item_id, amount)
		if placed_amount < amount:
			pending_by_id[item_id] = pending_by_id.get(item_id, 0) + amount - placed_amount

	var accepted: Array[ItemStack] = []
	var overflow: Array[ItemStack] = []
	var item_ids: Array[int] = []
	for item_id: int in pending_by_id:
		item_ids.append(item_id)
	item_ids.sort()

	for item_id: int in item_ids:
		var pending_amount: int = pending_by_id[item_id]
		var accepted_amount := _add_item_partially_to_slots(next_slots, item_id, pending_amount)
		if accepted_amount > 0:
			accepted.append(ItemStack.new(item_id, accepted_amount))
		if accepted_amount < pending_amount:
			overflow.append(ItemStack.new(item_id, pending_amount - accepted_amount))

	var all_items := _get_items_from_slots(next_slots)
	for item: ItemStack in overflow:
		all_items.append(item.copy())
	return _build_slot_plan_result(_copy_slots(), next_slots, all_items, accepted, overflow, removed_invalid)


# 构造统一槽位计划结果，并附带可写回存档的最终槽位数据。
# 其余形参分别表示预期状态、最终状态、相关物品、接收部分、溢出部分和失效删除汇总。
func _build_slot_plan_result(
	expected_slots: Array[ItemSlot],
	next_slots: Array[ItemSlot],
	affected_items: Array[ItemStack],
	accepted: Array[ItemStack],
	overflow: Array[ItemStack],
	removed_invalid: Dictionary[int, int]
) -> SystemResult:
	return SystemResult.success("容器槽位计划已经建立。", {
		"container": self,
		"state": SLOT_PLAN_PREPARED,
		"expected_slots": _copy_slot_array(expected_slots),
		"next_slots": _copy_slot_array(next_slots),
		"affected_items": _copy_item_stacks(affected_items),
		"accepted": _copy_item_stacks(accepted),
		"overflow": _copy_item_stacks(overflow),
		"removed_invalid": removed_invalid.duplicate(),
		"slot_data": _get_slot_save_data_from(next_slots),
	})


# 从计划字典安全取得 ItemSlot 深拷贝数组。
# plan：当前容器生成的计划 changes。
# key：expected_slots 或 next_slots。
func _get_plan_slots(plan: Dictionary, key: String) -> Array[ItemSlot]:
	var result: Array[ItemSlot] = []
	if not plan.has(key) or not plan[key] is Array:
		return result
	for raw_slot: Variant in plan[key] as Array:
		if not raw_slot is ItemSlot:
			return []
		result.append((raw_slot as ItemSlot).copy())
	return result


# 从计划字典安全取得 ItemStack 深拷贝数组。
# plan：当前容器生成的计划 changes。
# key：affected_items、accepted 或 overflow。
func _get_plan_items(plan: Dictionary, key: String) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	if not plan.has(key) or not plan[key] is Array:
		return result
	for raw_item: Variant in plan[key] as Array:
		if not raw_item is ItemStack:
			return []
		result.append((raw_item as ItemStack).copy())
	return result


# 判断计划是否由当前容器创建并处于指定生命周期。
# plan：准备验证的计划 Dictionary。
# expected_state：当前 API 接受的唯一计划状态。
func _is_owned_slot_plan_in_state(plan: Dictionary, expected_state: StringName) -> bool:
	return plan.get("container") == self and plan.get("state", &"") == expected_state


# 按 item_id 汇总并排序一组合法物品堆；任一条无效时返回空数组。
# items：准备标准化的物品堆。
func _normalize_item_stacks(items: Array[ItemStack]) -> Array[ItemStack]:
	var totals: Dictionary[int, int] = {}
	for item: ItemStack in items:
		if item == null or not item.is_valid() or ConfigDb.item.get_item(item.item_id) == null:
			return []
		totals[item.item_id] = totals.get(item.item_id, 0) + item.amount

	var item_ids: Array[int] = []
	for item_id: int in totals:
		item_ids.append(item_id)
	item_ids.sort()

	var result: Array[ItemStack] = []
	for item_id: int in item_ids:
		result.append(ItemStack.new(item_id, totals[item_id]))
	return result


# 返回指定槽位数组中全部非空物品堆的副本。
# slots：准备读取的槽位数组。
func _get_items_from_slots(slots: Array[ItemSlot]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for slot: ItemSlot in slots:
		var stack := slot.get_item()
		if stack != null:
			result.append(stack)
	return result


# 把一组槽位转换为严格升序的非空存档条目。
# slots：准备序列化的槽位数组。
func _get_slot_save_data_from(slots: Array[ItemSlot]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for slot_id in slots.size():
		var stack := slots[slot_id].get_item()
		if stack != null:
			result.append({"slot_id": slot_id, "item_id": stack.item_id, "amount": stack.amount})
	return result


# 创建槽位数组的深层副本。
# slots：准备复制的槽位数组。
func _copy_slot_array(slots: Array[ItemSlot]) -> Array[ItemSlot]:
	var result: Array[ItemSlot] = []
	for slot: ItemSlot in slots:
		result.append(slot.copy())
	return result


# 复制槽位规则并清空全部物品内容。
# slots：提供当前容量与过滤规则的槽位数组。
func _copy_empty_slot_array(slots: Array[ItemSlot]) -> Array[ItemSlot]:
	var result := _copy_slot_array(slots)
	for slot: ItemSlot in result:
		slot.try_set_item(null)
	return result


# 创建物品堆数组的深层副本。
# items：准备复制的物品堆数组。
func _copy_item_stacks(items: Array[ItemStack]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for item: ItemStack in items:
		result.append(item.copy())
	return result


# 判断两组槽位规则和内容是否完全一致，用于拒绝提交过期计划。
# left：当前真实槽位；right：计划建立时保存的预期槽位。
func _slot_states_equal(left: Array[ItemSlot], right: Array[ItemSlot]) -> bool:
	if left.size() != right.size():
		return false
	for slot_id in left.size():
		var left_slot := left[slot_id]
		var right_slot := right[slot_id]
		if left_slot.slot_id != right_slot.slot_id:
			return false
		if left_slot._max_stack_override != right_slot._max_stack_override:
			return false
		if left_slot._allowed_item_ids != right_slot._allowed_item_ids:
			return false
		if left_slot._allowed_item_types != right_slot._allowed_item_types:
			return false
		if not _stacks_equal(left_slot.get_item(), right_slot.get_item()):
			return false
	return true


# 使用计划保存的前后槽位快照发送变化信号，不重新推导提交前状态。
# previous_slots：计划建立时的槽位快照。
# current_slots：计划准备提交的最终槽位快照。
# affected_items：计划记录的相关物品堆。
func _emit_planned_slot_changes(
	previous_slots: Array[ItemSlot],
	current_slots: Array[ItemSlot],
	affected_items: Array[ItemStack]
) -> void:
	var maximum_count := maxi(previous_slots.size(), current_slots.size())
	for slot_id in maximum_count:
		var previous_stack := previous_slots[slot_id].get_item() if slot_id < previous_slots.size() else null
		var current_stack := current_slots[slot_id].get_item() if slot_id < current_slots.size() else null
		if not _stacks_equal(previous_stack, current_stack):
			slot_changed.emit(slot_id, previous_stack, current_stack)
	if previous_slots.size() != current_slots.size():
		slot_count_changed.emit(previous_slots.size(), current_slots.size())
	var item_ids: Array[int] = []
	for item: ItemStack in affected_items:
		if not item_ids.has(item.item_id):
			item_ids.append(item.item_id)
	item_ids.sort()
	for item_id: int in item_ids:
		var previous_amount := _get_amount_from_slots(previous_slots, item_id)
		var current_amount := _get_amount_from_slots(current_slots, item_id)
		if previous_amount != current_amount:
			item_amount_changed.emit(item_id, previous_amount, current_amount)


# 统计指定槽位快照中的物品总量。
# slots：准备读取的槽位快照。
# item_id：需要统计的物品 ID。
func _get_amount_from_slots(slots: Array[ItemSlot], item_id: int) -> int:
	var total := 0
	for slot: ItemSlot in slots:
		total += slot.get_amount(item_id)
	return total


# 判断存档值是否为大于等于零的有限整数。
# value：准备检查的 JSON 数字。
func _is_saved_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= 0.0


# 判断存档值是否为大于零的有限整数。
# value：准备检查的 JSON 数字。
func _is_saved_positive_integer(value: Variant) -> bool:
	return _is_saved_nonnegative_integer(value) and float(value) > 0.0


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
