extends Node

# 指定槽位转移、部分合并、整槽互换与物品守恒集成测试。


# 创建测试容器并执行全部槽到槽事务验收场景。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在槽位转移测试前完成加载。"):
		return
	if not _test_partial_merge_and_empty_move():
		return
	if not _test_full_stack_swap():
		return
	if not _test_invalid_swap_and_stale_item():
		return
	if not _test_cross_container_rules():
		return
	if not _test_slot_to_container_distribution():
		return
	if not _test_all_matching_to_container_distribution():
		return

	print("[WorldTreeTest] item slot transfer passed")
	get_tree().quit(0)


# 验证同容器部分合并、空槽移动和总量守恒。
# 形参：无。
func _test_partial_merge_and_empty_move() -> bool:
	var container := _make_container(3)
	if not _expect(container.try_add_item(1000, 65), "测试容器应该能加入 65 份污水。"):
		return false

	var total_before := container.get_amount(1000)
	var merged := container.try_transfer_slot_to_slot(container, 0, 1, 1000, 40)
	if not _expect(merged.succeeded, "相同物品槽应该允许部分合并。"):
		return false
	if not _expect(int(merged.changes["transferred_amount"]) == 15 and int(merged.changes["remaining_amount"]) == 25, "部分合并应该转移 15 并保留 25。"):
		return false
	if not _expect(container.get_stack(0).amount == 25 and container.get_stack(1).amount == 40, "部分合并后的槽位数量不正确。"):
		return false

	var moved := container.try_transfer_slot_to_slot(container, 1, 2, 1000, 10)
	if not _expect(moved.succeeded and int(moved.changes["transferred_amount"]) == 10, "物品应该能够转移到空槽。"):
		return false
	if not _expect(container.get_stack(1).amount == 30 and container.get_stack(2).amount == 10, "空槽移动后的数量不正确。"):
		return false
	return _expect(container.get_amount(1000) == total_before, "同容器转移前后污水总量必须守恒。")


# 验证玩家背包内不同物品可以完整交换。
# 形参：无。
func _test_full_stack_swap() -> bool:
	var container := _make_container(2)
	if not _expect(container.try_add_item(1000, 40) and container.try_add_item(1003, 20), "交换测试物品应该能够写入两个槽位。"):
		return false

	var totals_before := container.get_all_item_amounts()
	var swapped := container.try_transfer_slot_to_slot(container, 0, 1, 1000, 40)
	if not _expect(swapped.succeeded and bool(swapped.changes["swapped"]), "完整的不同物品堆应该能够交换。"):
		return false
	if not _expect(container.get_stack(0).item_id == 1003 and container.get_stack(0).amount == 20, "交换后源槽应该保存生命芽。"):
		return false
	if not _expect(container.get_stack(1).item_id == 1000 and container.get_stack(1).amount == 40, "交换后目标槽应该保存污水。"):
		return false
	return _expect(container.get_all_item_amounts() == totals_before, "不同物品交换前后总量必须守恒。")


# 验证部分物品不能交换，陈旧 item_id 不能转移。
# 形参：无。
func _test_invalid_swap_and_stale_item() -> bool:
	var container := _make_container(2)
	if not _expect(container.try_add_item(1000, 40) and container.try_add_item(1003, 20), "非法交换测试物品初始化失败。"):
		return false

	var totals_before := container.get_all_item_amounts()
	var partial_swap := container.try_transfer_slot_to_slot(container, 0, 1, 1000, 10)
	if not _expect(not partial_swap.succeeded and partial_swap.message == "只有完整物品堆才能交换。", "部分物品不能与不同物品交换。"):
		return false

	var stale_item := container.try_transfer_slot_to_slot(container, 0, 1, 1001, 40)
	if not _expect(not stale_item.succeeded and stale_item.message == "源槽中的物品已经发生变化。", "陈旧 item_id 必须阻止转移。"):
		return false
	return _expect(container.get_all_item_amounts() == totals_before, "失败操作不能改变任何物品数量。")


# 验证跨容器可以正常移动，但不能交换不同物品。
# 形参：无。
func _test_cross_container_rules() -> bool:
	var source := _make_container(1)
	var empty_target := _make_container(1)
	if not _expect(source.try_add_item(1000, 40), "跨容器测试源槽初始化失败。"):
		return false

	var total_before := source.get_amount(1000) + empty_target.get_amount(1000)
	var moved := source.try_transfer_slot_to_slot(empty_target, 0, 0, 1000, 25)
	if not _expect(moved.succeeded and int(moved.changes["transferred_amount"]) == 25, "跨容器应该能够向空槽转移。"):
		return false
	if not _expect(source.get_amount(1000) + empty_target.get_amount(1000) == total_before, "跨容器移动前后总量必须守恒。"):
		return false

	var blocked_source := _make_container(1)
	var occupied_target := _make_container(1)
	if not _expect(blocked_source.try_add_item(1000, 40) and occupied_target.try_add_item(1003, 20), "跨容器拒绝测试初始化失败。"):
		return false
	var blocked := blocked_source.try_transfer_slot_to_slot(occupied_target, 0, 0, 1000, 40)
	if not _expect(not blocked.succeeded and blocked.message == "不同容器之间不能交换不同物品。", "跨容器不同物品不能交换。"):
		return false
	return _expect(blocked_source.get_amount(1000) == 40 and occupied_target.get_amount(1003) == 20, "被拒绝的跨容器操作不能改变物品。")


# 验证指定源槽自动分配、部分快速转移和目标限制。
# 形参：无。
func _test_slot_to_container_distribution() -> bool:
	var source := _make_container(2)
	var target := _make_container(2)
	if not _expect(source.try_add_item(1000, 80) and target.try_add_item(1000, 30), "快速转移测试容器初始化失败。"):
		return false

	var total_before := source.get_amount(1000) + target.get_amount(1000)
	var distributed := source.try_transfer_slot_to_container(target, 0, 1000, 40)
	if not _expect(distributed.succeeded and int(distributed.changes["transferred_amount"]) == 40, "点击源槽的 40 份污水应该完整快速转移。"):
		return false
	if not _expect(source.get_stack(0) == null and source.get_stack(1).amount == 40, "快速转移只能扣除被点击的源槽。"):
		return false
	if not _expect(target.get_stack(0).amount == 40 and target.get_stack(1).amount == 30, "目标应先补满已有堆，再填充空槽。"):
		return false
	if not _expect(source.get_amount(1000) + target.get_amount(1000) == total_before, "自动分配前后污水总量必须守恒。"):
		return false

	var partial_source := _make_container(1)
	var partial_target := _make_container(1)
	if not _expect(partial_source.try_add_item(1000, 40) and partial_target.try_add_item(1000, 35), "部分快速转移测试初始化失败。"):
		return false
	var partial := partial_source.try_transfer_slot_to_container(partial_target, 0, 1000, 40)
	if not _expect(partial.succeeded and int(partial.changes["transferred_amount"]) == 5 and int(partial.changes["remaining_amount"]) == 35, "目标只剩五格容量时应该部分转移五份。"):
		return false
	if not _expect(partial_source.get_amount(1000) == 35 and partial_target.get_amount(1000) == 40, "部分快速转移后的数量不正确。"):
		return false

	var incompatible_source := _make_container(1)
	var incompatible_target := ItemContainerComp.new()
	incompatible_target.setup_configured_slots(ConfigDb.facility.get_storage_slots(1001, 1, &"input"))
	add_child(incompatible_target)
	if not _expect(incompatible_source.try_add_item(1003, 20), "不兼容测试源容器初始化失败。"):
		return false
	var rejected := incompatible_source.try_transfer_slot_to_container(incompatible_target, 0, 1003, 20)
	if not _expect(not rejected.succeeded, "净水器 input 不应该接收生命芽。"):
		return false
	return _expect(incompatible_source.get_amount(1003) == 20 and incompatible_target.get_amount(1003) == 0, "被拒绝的快速转移不能改变物品。")


# 验证同类物品批量转移、点击槽优先扣除、部分容量与失败原子性。
# 形参：无。
func _test_all_matching_to_container_distribution() -> bool:
	var source := _make_container(4)
	var target := _make_container(2)
	if not _expect(source.try_add_item(1000, 100) and source.try_add_item(1003, 20), "批量转移测试源容器初始化失败。"):
		return false
	if not _expect(target.try_add_item(1000, 10), "批量转移测试目标容器初始化失败。"):
		return false

	var polluted_water_before := source.get_amount(1000) + target.get_amount(1000)
	var life_sprout_before := source.get_amount(1003) + target.get_amount(1003)
	var distributed := source.try_transfer_all_matching_to_container(target, 1000, 1)
	if not _expect(distributed.succeeded, "同类污水应该能够批量转移。"):
		return false
	if not _expect(int(distributed.changes["requested_amount"]) == 100 and int(distributed.changes["transferred_amount"]) == 70, "目标只有 70 容量时应该批量转移 70 份污水。"):
		return false
	if not _expect(int(distributed.changes["remaining_amount"]) == 30 and int(distributed.changes["source_slot_count"]) == 3, "批量转移结果应该报告剩余数量和匹配源槽数。"):
		return false
	if not _expect(int(distributed.changes["preferred_source_slot_id"]) == 1, "批量转移结果应该保留被点击的首选源槽 ID。"):
		return false
	if not _expect(source.get_stack(0).amount == 10 and source.get_stack(1) == null and source.get_stack(2).amount == 20, "批量转移应该先扣空被点击的首选槽，再按 slot_id 扣除其他同类槽。"):
		return false
	if not _expect(source.get_stack(3).item_id == 1003 and source.get_stack(3).amount == 20, "批量转移不能修改无关物品堆。"):
		return false
	if not _expect(target.get_stack(0).amount == 40 and target.get_stack(1).amount == 40, "批量转移应该先补满已有堆，再填充后续空槽。"):
		return false
	if not _expect(source.get_amount(1000) + target.get_amount(1000) == polluted_water_before, "批量转移前后污水总量必须守恒。"):
		return false
	if not _expect(source.get_amount(1003) + target.get_amount(1003) == life_sprout_before, "批量转移前后无关物品总量必须守恒。"):
		return false

	var incompatible_source := _make_container(2)
	var incompatible_target := ItemContainerComp.new()
	incompatible_target.setup_configured_slots(ConfigDb.facility.get_storage_slots(1001, 1, &"input"))
	add_child(incompatible_target)
	if not _expect(incompatible_source.try_add_item(1003, 60), "批量拒绝测试源容器初始化失败。"):
		return false

	var source_before := incompatible_source.get_all_item_amounts()
	var target_before := incompatible_target.get_all_item_amounts()
	var rejected := incompatible_source.try_transfer_all_matching_to_container(incompatible_target, 1003, 1)
	if not _expect(not rejected.succeeded, "净水器 input 不应该批量接收生命芽。"):
		return false
	return _expect(incompatible_source.get_all_item_amounts() == source_before and incompatible_target.get_all_item_amounts() == target_before, "被拒绝的批量转移不能修改源容器或目标容器。")


# 创建具有指定普通槽位数量的测试容器。
# slot_count：测试容器需要的格子数量。
func _make_container(slot_count: int) -> ItemContainerComp:
	var container := ItemContainerComp.new()
	container.setup_default_slots(slot_count)
	add_child(container)
	return container


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
