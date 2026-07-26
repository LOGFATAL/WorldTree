extends Node

# 世界树升级查询、事务、容量重配置和存档恢复的集成测试。

# 为每个测试设施生成不同的运行时实例 ID。
var _fixture_index: int = 0


# 依次执行世界树控制器的全部首版验收。形参：无。
func _ready() -> void:
	if not _test_config_and_initial_storage():
		return
	if not _test_water_shortage_is_atomic():
		return
	if not _test_duplicate_costs_are_aggregated():
		return
	if not _test_submit_and_complete_upgrade():
		return
	if not _test_save_and_load_pending_upgrade():
		return

	print("[WorldTreeTest] world tree ctrl passed")
	get_tree().quit(0)


# 验证下一等级配置以及一级世界树水槽的容量和过滤规则。形参：无。
func _test_config_and_initial_storage() -> bool:
	var fixture := _make_fixture()
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var water := fixture.water as ItemContainerComp
	var input := fixture.input as ItemContainerComp
	var info := ctrl.get_next_upgrade_info()
	var water_capacity := _get_storage_capacity(1, &"water")
	var input_capacity := _get_storage_capacity(1, &"input")

	if not _expect(ctrl.get_current_level() == 1 and ctrl.get_next_level() == 2, "世界树初始等级和下一等级错误。"):
		return false
	if not _expect(info != null and info.conds.size() == 1, "世界树一级升二级应该只包含淡水消耗。"):
		return false
	var costs := ctrl._build_upgrade_costs(info)
	if not _expect(costs.size() == 1 and costs.get(1001, 0) == 10, "世界树升级成本应该只包含配置中的淡水。"):
		return false
	if not _expect(ConfigDb.item.get_item(1002) == null, "重复物品“世界树储水”应该已从正式 Item 配置删除。"):
		return false
	if not _expect(ConfigDb.item.get_display_name(1003) == "生命芽", "生命芽必须保留原有稳定 Item 身份。"):
		return false
	if not _expect(water.try_add_item(1001, water_capacity), "世界树一级水槽应该达到配置容量。"):
		return false
	if not _expect(not water.try_add_item(1001, 1), "世界树一级水槽容量应该受配置限制。"):
		return false
	if not _expect(not water.try_add_item(1000, 1), "世界树水槽必须拒绝污水。"):
		return false
	if not _expect(input.try_add_item(1000, input_capacity), "世界树一级 input 应该接受配置容量的污水。"):
		return false
	if not _expect(not input.try_add_item(1001, 1), "世界树 input 必须拒绝淡水。"):
		return false
	if not _expect(ctrl.processing_comp.catalyst_container == null, "世界树无触媒配方不得装配触媒容器。"):
		return false

	fixture.root.free()
	return true


# 验证淡水不足时玩家背包不会变化。形参：无。
func _test_water_shortage_is_atomic() -> bool:
	var fixture := _make_fixture()
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var player_items := fixture.player_items as ItemContainerComp
	var water := fixture.water as ItemContainerComp
	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 9)

	var result := ctrl.try_submit_upgrade(player_items)
	if not _expect(not result.succeeded, "世界树淡水不足时升级必须失败。"):
		return false
	if not _expect(player_items.get_amount(1003) == 1 and water.get_amount(1001) == 9, "淡水不足不能修改玩家背包或水槽。"):
		return false

	fixture.root.free()
	return true


# 验证同一物品出现多条升级配置时会先汇总。形参：无。
func _test_duplicate_costs_are_aggregated() -> bool:
	var fixture := _make_fixture()
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var info := GlobalConfig.UpgradeInfo.new({
		"conds": [
			{"target_id": 1003, "target_value": 1, "opt": GlobalConfig.CondOpt.CONSUME, "type": GlobalConfig.CondType.ITEM},
			{"target_id": 1003, "target_value": 2, "opt": GlobalConfig.CondOpt.CONSUME, "type": GlobalConfig.CondType.ITEM},
			{"target_id": 1001, "target_value": 10, "opt": GlobalConfig.CondOpt.CONSUME, "type": GlobalConfig.CondType.ITEM},
		]
	})
	var costs := ctrl._build_upgrade_costs(info)

	if not _expect(costs.get(1003, 0) == 3 and costs.get(1001, 0) == 10, "重复升级材料没有正确汇总。"):
		return false

	fixture.root.free()
	return true


# 验证提交后立即扣费、夜晚完成升级、容量提高和信号参数。形参：无。
func _test_submit_and_complete_upgrade() -> bool:
	var fixture := _make_fixture()
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var facility := fixture.facility as FacilityComp
	var player_items := fixture.player_items as ItemContainerComp
	var water := fixture.water as ItemContainerComp
	var level_two_capacity := _get_storage_capacity(2, &"water")
	var submitted_levels: Array[int] = []
	var completed_levels: Array[Vector2i] = []
	var signal_order: Array[StringName] = []
	var status_codes: Array[StringName] = []
	var level_observation := {"state_ready": false}
	var callback_observation := {"water": false, "submitted": false, "level": false, "completed": false}
	var reentry_blocked := {"water": false, "submitted": false, "level": false, "completed": false}
	ctrl.facility_status_changed.connect(func() -> void:
		var summary := ctrl.get_facility_status_summary()
		status_codes.append(summary.code if summary != null else &"")
	)
	ctrl.upgrade_submitted.connect(func(target_level: int) -> void:
		submitted_levels.append(target_level)
		callback_observation["submitted"] = ctrl.pending_upgrade_level == 2 and water.get_amount(1001) == 10
		var repeated_submit := ctrl.try_submit_upgrade(player_items)
		var early_complete := ctrl.complete_pending_upgrade()
		reentry_blocked["submitted"] = not repeated_submit.succeeded and not early_complete.succeeded
	)
	facility.level_changed.connect(func(previous_level: int, current_level: int) -> void:
		signal_order.append(&"level_changed")
		level_observation["state_ready"] = previous_level == 1 and current_level == 2
		level_observation["state_ready"] = level_observation["state_ready"] and ctrl.pending_upgrade_level == 0
		var expanded := water.can_add_item(1001, level_two_capacity - 10)
		level_observation["state_ready"] = level_observation["state_ready"] and expanded
		callback_observation["level"] = level_observation["state_ready"]
		var repeated_complete := ctrl.complete_pending_upgrade()
		var repeated_submit := ctrl.try_submit_upgrade(player_items)
		reentry_blocked["level"] = not repeated_complete.succeeded and not repeated_submit.succeeded
	)
	ctrl.upgrade_completed.connect(func(previous_level: int, current_level: int) -> void:
		signal_order.append(&"upgrade_completed")
		completed_levels.append(Vector2i(previous_level, current_level))
		callback_observation["completed"] = ctrl.pending_upgrade_level == 0 and facility.level == 2
		var repeated_complete := ctrl.complete_pending_upgrade()
		var repeated_submit := ctrl.try_submit_upgrade(player_items)
		reentry_blocked["completed"] = not repeated_complete.succeeded and not repeated_submit.succeeded
	)
	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 20)
	water.item_amount_changed.connect(func(item_id: int, _previous: int, current: int) -> void:
		if callback_observation["water"] or item_id != 1001:
			return
		callback_observation["water"] = current == 10 and ctrl.pending_upgrade_level == 2
		var repeated_submit := ctrl.try_submit_upgrade(player_items)
		var early_complete := ctrl.complete_pending_upgrade()
		reentry_blocked["water"] = not repeated_submit.succeeded and not early_complete.succeeded
	)

	var submitted := ctrl.try_submit_upgrade(player_items)
	if not _expect(submitted.succeeded, "材料和淡水充足时应该成功提交升级。"):
		return false
	if not _expect(player_items.get_amount(1003) == 1 and water.get_amount(1001) == 10, "提交升级应该只扣除淡水。"):
		return false
	if not _expect(ctrl.get_current_level() == 1 and ctrl.pending_upgrade_level == 2, "提交后等级不能立即变化，pending 应该为二级。"):
		return false
	if not _expect(submitted_levels == [2], "upgrade_submitted 信号参数错误。"):
		return false
	if not _expect(status_codes == [FacilityStatusSummary.PENDING_UPGRADE], "提交升级应发布 pending 摘要。"):
		return false
	if not _expect(callback_observation["water"] and callback_observation["submitted"], "升级提交回调必须看到全部最终状态。"):
		return false
	if not _expect(reentry_blocked["water"] and reentry_blocked["submitted"], "升级提交回调内必须拒绝同领域命令重入。"):
		return false

	var repeated := ctrl.try_submit_upgrade(player_items)
	if not _expect(not repeated.succeeded and water.get_amount(1001) == 10, "已有 pending 时不能重复提交或再次扣费。"):
		return false

	var completed := ctrl.complete_pending_upgrade()
	if not _expect(completed.succeeded, "待升级状态应该能够完成。"):
		return false
	if not _expect(ctrl.get_current_level() == 2 and not ctrl.has_pending_upgrade(), "升级完成后等级和 pending 状态错误。"):
		return false
	if not _expect(level_observation["state_ready"], "level_changed 回调必须观察到已扩容水槽和已清空 pending 的最终状态。"):
		return false
	if not _expect(signal_order == [&"level_changed", &"upgrade_completed"], "等级变化信号必须先于世界树升级完成信号。"):
		return false
	var capacity_preserved := water.get_amount(1001) == 10
	capacity_preserved = capacity_preserved and water.try_add_item(1001, level_two_capacity - 10)
	if not _expect(capacity_preserved, "升级后应该保留淡水并提高配置容量。"):
		return false
	if not _expect(not water.try_add_item(1001, 1), "世界树二级水槽容量应该受配置限制。"):
		return false
	if not _expect(completed_levels == [Vector2i(1, 2)], "upgrade_completed 信号参数错误。"):
		return false
	if not _expect(status_codes == [FacilityStatusSummary.PENDING_UPGRADE, &""], "完成升级应清除 pending 摘要。"):
		return false
	if not _expect(callback_observation["level"] and callback_observation["completed"], "升级完成回调必须看到全部最终状态。"):
		return false
	if not _expect(reentry_blocked["level"] and reentry_blocked["completed"], "升级完成回调内必须拒绝同领域命令重入。"):
		return false
	if not _expect(ctrl.get_next_upgrade_info() == null, "当前配置下世界树二级应该是最高等级。"):
		return false
	if not _expect(ctrl.complete_pending_upgrade().succeeded, "没有 pending 时完成升级应该是正常空操作。"):
		return false

	fixture.root.free()
	return true


# 验证提交升级后的等级、pending 和淡水槽位能够完整恢复。形参：无。
func _test_save_and_load_pending_upgrade() -> bool:
	var source_fixture := _make_fixture()
	var source_ctrl := source_fixture.ctrl as WorldTreeCtrl
	var source_player_items := source_fixture.player_items as ItemContainerComp
	var source_water := source_fixture.water as ItemContainerComp
	var source_input := source_fixture.input as ItemContainerComp
	source_player_items.try_add_item(1003, 1)
	source_water.try_add_item(1001, 18)
	source_input.try_add_item(1000, 3)

	if not _expect(source_ctrl.try_submit_upgrade(source_player_items).succeeded, "存档测试应该能够先提交升级。"):
		return false
	if not _expect(source_player_items.get_amount(1003) == 1, "提交升级不能扣除无关的生命芽。"):
		return false
	var save_data := source_ctrl.get_save_data()
	source_fixture.root.free()

	var loaded_fixture := _make_fixture()
	var loaded_ctrl := loaded_fixture.ctrl as WorldTreeCtrl
	var loaded_water := loaded_fixture.water as ItemContainerComp
	var loaded_input := loaded_fixture.input as ItemContainerComp
	loaded_ctrl.load_save_data(save_data)

	var pending_state_restored := loaded_ctrl.get_current_level() == 1 and loaded_ctrl.pending_upgrade_level == 2
	if not _expect(pending_state_restored, "读档后等级和 pending 没有恢复。"):
		return false
	if not _expect(loaded_water.get_amount(1001) == 8, "读档后应该恢复扣费后的八份淡水。"):
		return false
	if not _expect(loaded_input.get_amount(1000) == 3, "读档后应该恢复世界树污水输入。"):
		return false
	if not _expect(loaded_ctrl.complete_pending_upgrade().succeeded, "读档后的 pending 应该仍能完成升级。"):
		return false
	if not _expect(loaded_ctrl.get_current_level() == 2 and loaded_water.get_amount(1001) == 8, "读档后完成升级不能重复扣水或丢失淡水。"):
		return false

	loaded_fixture.root.free()
	return true


# 创建一套使用正式配置的世界树控制器、中央水槽和玩家背包。
# 形参：无。
func _make_fixture() -> Dictionary:
	_fixture_index += 1
	var root := Node.new()
	root.name = "WorldTreeFixture%d" % _fixture_index

	var facility := FacilityComp.new()
	facility.name = "FacilityComp"
	facility.facility_id = WorldTreeCtrl.WORLD_TREE_FACILITY_ID
	facility.level = 1
	facility.instance_id = StringName("world_tree_test_%04d" % _fixture_index)
	root.add_child(facility)

	var water := ItemContainerComp.new()
	water.name = "WaterContainer"
	root.add_child(water)
	var input := ItemContainerComp.new()
	input.name = "InputContainer"
	root.add_child(input)

	var binder := FacilityStorageBinder.new()
	binder.name = "WaterStorageBinder"
	binder.facility_comp = facility
	binder.storage_key = &"water"
	binder.container = water
	root.add_child(binder)
	var input_binder := FacilityStorageBinder.new()
	input_binder.name = "InputStorageBinder"
	input_binder.facility_comp = facility
	input_binder.storage_key = &"input"
	input_binder.container = input
	root.add_child(input_binder)

	var processing := ProcessingComp.new()
	processing.name = "ProcessingComp"
	processing.facility_comp = facility
	processing.input_container = input
	processing.output_container = water
	root.add_child(processing)

	var ctrl := WorldTreeCtrl.new()
	ctrl.name = "WorldTreeCtrl"
	ctrl.facility_comp = facility
	ctrl.water_container = water
	ctrl.input_container = input
	ctrl.water_storage_binder = binder
	ctrl.input_storage_binder = input_binder
	ctrl.processing_comp = processing
	root.add_child(ctrl)

	var player_items := ItemContainerComp.new()
	player_items.name = "PlayerItems"
	player_items.initial_slot_count = 12
	root.add_child(player_items)

	add_child(root)
	return {
		"root": root,
		"facility": facility,
		"water": water,
		"input": input,
		"binder": binder,
		"input_binder": input_binder,
		"processing": processing,
		"ctrl": ctrl,
		"player_items": player_items,
	}


# 返回世界树指定等级和存储组的单槽配置容量。
# level：设施等级；storage_key：input 或 water。
func _get_storage_capacity(level: int, storage_key: StringName) -> int:
	var slot := ConfigDb.facility.get_storage_slot(WorldTreeCtrl.WORLD_TREE_FACILITY_ID, level, storage_key, 0)
	assert(slot != null, "WorldTreeCtrlTest：世界树存储配置缺失。")
	return slot.max_stack if slot.max_stack > 0 else ConfigDb.item.get_max_stack(slot.item_ids[0])


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
