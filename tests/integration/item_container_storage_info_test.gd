extends Node

# FLOW-02 显式存储槽位配置应用的集成测试。


# 验证槽位初始化、非空重配置、存档恢复和失败原子性。
# 形参：无。
func _ready() -> void:
	if not _test_initial_config():
		return
	if not _test_reconfigure_preserves_items():
		return
	if not _test_reconfigure_rejects_incompatible_config():
		return
	if not _test_reconfigure_slot_count():
		return
	if not _test_slot_save_restore():
		return
	if not _test_partial_add_and_restore_repack_plans():
		return

	print("[WorldTreeTest] storage reconfigure and save passed")
	get_tree().quit(0)


# 验证初始槽位容量、过滤规则、配置副本和失败事务。
# 形参：无。
func _test_initial_config() -> bool:
	var first_info := _make_slot_info(0, 50, [1000], [])
	var second_info := _make_slot_info(1, 0, [1000], [])
	var slot_infos: Array[GlobalConfig.StorageSlotInfo] = [first_info, second_info]
	var container := _make_container(slot_infos)

	if not _expect(container.get_slot_count() == 2, "配置应建立两个稳定槽位。"):
		return false
	if not _expect(container.try_add_item(1000, 81), "两个槽位应能保存 81 份污水。"):
		return false
	var configured_amounts_valid := container.get_stack(0).amount == 50 and container.get_stack(1).amount == 31
	if not _expect(configured_amounts_valid, "第一槽使用覆盖容量，第二槽使用物品默认堆叠上限。"):
		return false
	if not _expect(not container.try_add_item(1001, 1), "槽位过滤规则应拒绝未允许的物品。"):
		return false

	first_info.item_ids[0] = 9999
	if not _expect(container.try_add_item(1000, 9), "容器应复制配置数组，不受源配置后续修改影响。"):
		return false
	if not _expect(container.get_amount(1000) == 90, "两个槽位的污水总量应达到 90。"):
		return false
	return _expect(not container.try_add_item(1000, 1) and container.get_amount(1000) == 90, "超过全部槽位容量时应失败且保持原状态。")


# 验证提高槽位容量时已有物品保持不变，并使用新的容量限制。
# 形参：无。
func _test_reconfigure_preserves_items() -> bool:
	var container := _make_container([_make_slot_info(0, 50, [1001], [])])
	if not _expect(container.try_add_item(1001, 40), "容量升级测试应能加入 40 份淡水。"):
		return false

	var upgraded_slots: Array[GlobalConfig.StorageSlotInfo] = [_make_slot_info(0, 100, [1001], [])]
	if not _expect(container.can_reconfigure_slots(upgraded_slots), "提高容量且规则兼容时应该通过重配置预检。"):
		return false

	container.reconfigure_slots(upgraded_slots)
	if not _expect(container.get_amount(1001) == 40, "提高容量后已有淡水数量必须保持不变。"):
		return false
	return _expect(container.try_add_item(1001, 60) and container.get_amount(1001) == 100, "重配置后槽位应该使用新的 100 容量。")


# 验证容量缩小、规则冲突和非法 slot_id 被拒绝且不修改真实容器。
# 形参：无。
func _test_reconfigure_rejects_incompatible_config() -> bool:
	var container := _make_container([_make_slot_info(0, 50, [1001], [])])
	if not _expect(container.try_add_item(1001, 40), "非法重配置测试应能加入 40 份淡水。"):
		return false

	var before := container.get_slot_save_data()
	var too_small: Array[GlobalConfig.StorageSlotInfo] = [_make_slot_info(0, 20, [1001], [])]
	if not _expect(not container.can_reconfigure_slots(too_small), "新容量小于已有数量时必须拒绝重配置。"):
		return false

	var incompatible: Array[GlobalConfig.StorageSlotInfo] = [_make_slot_info(0, 100, [1000], [])]
	if not _expect(not container.can_reconfigure_slots(incompatible), "新规则不允许已有物品时必须拒绝重配置。"):
		return false

	var invalid_slot_id: Array[GlobalConfig.StorageSlotInfo] = [_make_slot_info(1, 100, [1001], [])]
	if not _expect(not container.can_reconfigure_slots(invalid_slot_id), "slot_id 不从零连续排列时必须拒绝重配置。"):
		return false
	return _expect(container.get_slot_save_data() == before, "所有失败的重配置预检都不能修改真实槽位。")


# 验证重配置允许增加槽位、删除末尾空槽，但不能删除有物品的槽位。
# 形参：无。
func _test_reconfigure_slot_count() -> bool:
	var container := _make_container([_make_slot_info(0, 50, [1000], [])])
	if not _expect(container.try_add_item(1000, 20), "槽位数量测试应能加入污水。"):
		return false

	var expanded: Array[GlobalConfig.StorageSlotInfo] = [
		_make_slot_info(0, 50, [1000], []),
		_make_slot_info(1, 50, [1000], []),
	]
	if not _expect(container.can_reconfigure_slots(expanded), "应该允许在末尾增加新槽位。"):
		return false
	container.reconfigure_slots(expanded)
	if not _expect(container.get_slot_count() == 2 and container.get_amount(1000) == 20, "增加槽位不能改变已有物品。"):
		return false

	var collapsed: Array[GlobalConfig.StorageSlotInfo] = [_make_slot_info(0, 50, [1000], [])]
	if not _expect(container.can_reconfigure_slots(collapsed), "末尾新增槽为空时应该允许删除。"):
		return false
	container.reconfigure_slots(collapsed)
	if not _expect(container.get_slot_count() == 1 and container.get_amount(1000) == 20, "删除末尾空槽不能改变已有物品。"):
		return false

	var occupied := _make_container(expanded)
	if not _expect(occupied.try_add_item(1000, 60), "被删除槽占用测试应能跨两个槽位加入物品。"):
		return false
	return _expect(not occupied.can_reconfigure_slots(collapsed), "末尾槽仍有物品时不能删除该槽。")


# 验证槽位存档导出、完整恢复、清空恢复和非法数据失败原子性。
# 形参：无。
func _test_slot_save_restore() -> bool:
	var slot_infos: Array[GlobalConfig.StorageSlotInfo] = [
		_make_slot_info(0, 50, [1000], []),
		_make_slot_info(1, 50, [1000], []),
	]
	var container := _make_container(slot_infos)
	if not _expect(container.try_add_item(1000, 70), "存档测试应能跨两个槽位加入 70 份污水。"):
		return false

	var saved_slots := container.get_slot_save_data()
	if not _expect(saved_slots.size() == 2, "存档只应导出两个非空槽位。"):
		return false
	if not _expect(container.try_remove_item(1000, 70) and container.try_add_item(1000, 5), "存档恢复前应能修改真实容器状态。"):
		return false
	if not _expect(container.can_restore_slot_save_data(saved_slots), "合法槽位存档应该通过恢复预检。"):
		return false

	container.restore_slot_save_data(saved_slots)
	if not _expect(container.get_stack(0).amount == 50 and container.get_stack(1).amount == 20, "恢复后应还原两个槽位的精确数量。"):
		return false

	var silent_target := _make_container(slot_infos)
	var observed := {"slot": 0, "amount": 0, "count": 0}
	silent_target.slot_changed.connect(func(_id: int, _old: ItemStack, _new: ItemStack) -> void: observed["slot"] += 1)
	silent_target.item_amount_changed.connect(func(_id: int, _before: int, _after: int) -> void: observed["amount"] += 1)
	silent_target.slot_count_changed.connect(func(_before: int, _after: int) -> void: observed["count"] += 1)
	if not _expect(silent_target.restore_slot_save_data(saved_slots, false), "静默槽位恢复应该成功。"):
		return false
	if not _expect(observed == {"slot": 0, "amount": 0, "count": 0}, "静默槽位恢复不能发送普通变化信号。"):
		return false

	var restored_before_invalid := container.get_slot_save_data()
	var duplicate_slot := [
		{"slot_id": 0, "item_id": 1000, "amount": 10},
		{"slot_id": 0, "item_id": 1000, "amount": 20},
	]
	if not _expect(not container.can_restore_slot_save_data(duplicate_slot), "重复 slot_id 的存档必须被拒绝。"):
		return false

	var over_capacity := [{"slot_id": 0, "item_id": 1000, "amount": 51}]
	if not _expect(not container.can_restore_slot_save_data(over_capacity), "超过槽位容量的存档必须被拒绝。"):
		return false

	var incompatible_item := [{"slot_id": 0, "item_id": 1001, "amount": 1}]
	if not _expect(not container.can_restore_slot_save_data(incompatible_item), "槽位不允许的存档物品必须被拒绝。"):
		return false
	if not _expect(container.get_slot_save_data() == restored_before_invalid, "非法存档预检不能修改真实容器。"):
		return false

	if not _expect(container.can_restore_slot_save_data([]), "空槽位存档应该表示清空当前容器。"):
		return false
	container.restore_slot_save_data([])
	return _expect(container.get_total_amount() == 0 and container.get_slot_count() == 2, "恢复空存档应清空物品但保留配置槽位。")


# 验证部分接收、缩槽、降容量、过滤变化、失效物品删除和计划过期保护。
# 形参：无。
func _test_partial_add_and_restore_repack_plans() -> bool:
	var partial := _make_container([_make_slot_info(0, 10, [1000], [])])
	if not _expect(partial.try_add_item(1000, 8), "部分接收测试应该准备八份污水。"):
		return false
	var partial_plan := partial.build_partial_add_plan([ItemStack.new(1000, 5)])
	if not _expect(partial_plan.succeeded, "部分接收计划应该成功。"):
		return false
	var accepted := partial_plan.changes["accepted"] as Array
	var overflow := partial_plan.changes["overflow"] as Array
	if not _expect((accepted[0] as ItemStack).amount == 2 and (overflow[0] as ItemStack).amount == 3, "计划应接收二份并溢出三份。"):
		return false
	if not _expect(partial.get_amount(1000) == 8, "无副作用计划不能提前修改真实容器。"):
		return false
	if not _expect(partial.commit_slot_plan(partial_plan.changes) and partial.get_amount(1000) == 10, "部分接收计划应精确提交。"):
		return false

	var repack := _make_container([
		_make_slot_info(0, 30, [1000], []),
		_make_slot_info(1, 10, [1001], []),
	])
	var old_slots := [
		{"slot_id": 0, "item_id": 1000, "amount": 50},
		{"slot_id": 1, "item_id": 1001, "amount": 30},
		{"slot_id": 2, "item_id": 9999, "amount": 4},
	]
	var repack_plan := repack.build_restore_repack_plan(old_slots)
	if not _expect(repack_plan.succeeded, "配置缩容存档应该建立重装计划。"):
		return false
	var repack_overflow := repack_plan.changes["overflow"] as Array
	var removed := repack_plan.changes["removed_invalid"] as Dictionary
	var overflow_total := (repack_overflow[0] as ItemStack).amount + (repack_overflow[1] as ItemStack).amount
	if not _expect(overflow_total == 40 and int(removed[9999]) == 4, "合法溢出与失效物品删除必须分别汇总。"):
		return false
	if not _expect(repack.commit_slot_plan(repack_plan.changes, false), "重装计划应该能够静默提交。"):
		return false
	if not _expect(repack.get_amount(1000) == 30 and repack.get_amount(1001) == 10, "重装后应遵守当前容量和过滤规则。"):
		return false

	var stale_plan := repack.build_partial_add_plan([ItemStack.new(1001, 1)])
	if not _expect(stale_plan.succeeded, "过期保护测试应该先建立计划。"):
		return false
	if not _expect(repack.try_remove_item(1001, 1), "过期保护测试应该改变真实槽位。"):
		return false
	if not _expect(not repack.commit_slot_plan(stale_plan.changes), "真实物品变化后必须拒绝过期计划。"):
		return false

	var stale_config := _make_container([_make_slot_info(0, 10, [1000], [])])
	var stale_config_plan := stale_config.build_partial_add_plan([ItemStack.new(1000, 1)])
	if not _expect(stale_config_plan.succeeded, "槽位规则过期测试应该先建立计划。"):
		return false
	stale_config.reconfigure_slots([_make_slot_info(0, 20, [1000], [])])
	return _expect(not stale_config.commit_slot_plan(stale_config_plan.changes), "槽位规则变化后必须拒绝过期计划。")


# 创建并加入场景树的配置槽位测试容器。
# slot_infos：容器需要应用的槽位配置。
func _make_container(slot_infos: Array[GlobalConfig.StorageSlotInfo]) -> ItemContainerComp:
	var container := ItemContainerComp.new()
	container.setup_configured_slots(slot_infos)
	add_child(container)
	return container


# 创建测试使用的 Luban 存储槽位配置。
# slot_id：槽位在存储组中的稳定 ID。
# max_stack：槽位容量覆盖值；零表示使用物品默认值。
# item_ids：允许存放的物品 ID。
# item_types：允许存放的物品类型。
func _make_slot_info(
	slot_id: int,
	max_stack: int,
	item_ids: Array[int],
	item_types: Array[int]
) -> GlobalConfig.StorageSlotInfo:
	return GlobalConfig.StorageSlotInfo.new({
		"slot_id": slot_id,
		"max_stack": max_stack,
		"item_ids": item_ids,
		"item_types": item_types,
	})


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
