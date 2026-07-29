extends Node

# WT-023 地面掉落快照往返、旧记录清理和容器配置 overflow 集成测试。

# 正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 本测试独占的 SaveService 根目录。
const TEST_SAVE_ROOT: String = "user://tests/wt023_world_item_drop_save"


# 依次验证地面保存往返和配置缩容恢复。
# 形参：无。
func _ready() -> void:
	SaveService._save_root_path = TEST_SAVE_ROOT
	_reset_session_state()
	SaveService.clear_slot(1)
	SaveService.activate_slot(1, false)
	if not _test_drop_round_trip_and_cleanup():
		return
	if not await _test_inventory_configuration_overflow():
		return

	_reset_session_state()
	SaveService.clear_slot(1)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-023 world item drop save passed")
	get_tree().quit(0)


# 验证邻近旧掉落不自动合并、重复 ID 重分配、无效记录清理和位置往返。
# 形参：无。
func _test_drop_round_trip_and_cleanup() -> bool:
	var source := _create_main(false)
	var source_save := source.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "源 Main 应该能够构建当前快照。"):
		return false
	var snapshot := snapshot_result.changes["snapshot"] as Dictionary
	var region_data := snapshot["regions"]["root_surface"] as Dictionary
	region_data["drops"] = [
		{"drop_id": "root_surface:1", "item_id": 1001, "amount": 7, "position": {"x": 700.0, "y": 700.0}},
		{"drop_id": "root_surface:1", "item_id": 1000, "amount": 3, "position": {"x": 708.0, "y": 700.0}},
		{"drop_id": "root_surface:3", "item_id": 9999, "amount": 4, "position": {"x": 720.0, "y": 700.0}},
		{"drop_id": "root_surface:4", "item_id": 1000, "amount": 0, "position": {"x": 730.0, "y": 700.0}},
		{"drop_id": "root_surface:6", "item_id": 1002, "amount": 2, "position": {"x": -1.0, "y": 700.0}},
		{"drop_id": "root_surface:7", "item_id": 1001, "amount": 2, "position": {"x": -1.0, "y": 700.0}},
	]
	region_data["next_drop_index"] = 1
	source.free()
	_reset_session_state()

	var restored := _create_main(true)
	var restored_save := restored.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _prepare_and_restore(restored_save, snapshot):
		return false
	var root_drop_ctrl := restored_save.region_host_ctrl.initial_region.region_drop_ctrl
	if not _expect(root_drop_ctrl.get_drop_count() == 3, "无效旧记录应清理，重复 ID 和可迁移位置的记录应保留。"):
		return false
	var restored_data := root_drop_ctrl.get_save_data()
	var restored_drops := restored_data["drops"] as Array
	if not _expect(restored_drops[0]["drop_id"] == "root_surface:1", "第一条有效 drop_id 应保持不变。"):
		return false
	if not _expect(restored_drops[1]["drop_id"] != "root_surface:1", "重复 drop_id 必须分配新的稳定 ID。"):
		return false
	if not _expect(restored_drops[0]["position"] == {"x": 700.0, "y": 700.0}, "合法旧位置必须原样恢复。"):
		return false
	if not _expect(root_drop_ctrl.get_drop(&"root_surface:6") == null, "已删除的 Item 1002 旧掉落必须清理。"):
		return false
	var relocated_drop := root_drop_ctrl.get_drop(&"root_surface:7")
	if not _expect(is_instance_valid(relocated_drop), "可迁移的旧位置不能被清理。"):
		return false
	if not _expect(relocated_drop.position != Vector2(-1.0, 700.0), "失效旧位置必须迁移到附近合法候选。"):
		return false
	if not _expect(root_drop_ctrl.region_ctrl.contains_local_position(relocated_drop.position), "迁移后的旧位置必须位于区域内。"):
		return false
	if not _expect(int(restored_data["next_drop_index"]) > 8, "next_drop_index 必须高于全部历史序号和重分配序号。"):
		return false

	SaveService.activate_slot(1, false)
	var round_trip := restored_save.build_gameplay_snapshot()
	if not _expect(round_trip.succeeded, "恢复后应该能够重新构建当前快照。"):
		return false
	var actual_region := round_trip.changes["snapshot"]["regions"]["root_surface"] as Dictionary
	if not _expect(actual_region["drops"] == restored_drops, "地面掉落再次保存后数量和位置必须一致。"):
		return false
	if not _expect(actual_region["next_drop_index"] == restored_data["next_drop_index"], "下一序号往返后不能回退。"):
		return false

	restored.free()
	_reset_session_state()
	return true


# 验证旧背包槽位超出当前配置时确定性重装，并把合法 overflow 放到活动区域保底点。
# 形参：无。
func _test_inventory_configuration_overflow() -> bool:
	SaveService.activate_slot(1, false)
	var source := _create_main(false)
	var source_save := source.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "配置 overflow 测试应该构建基础快照。"):
		return false
	var snapshot := snapshot_result.changes["snapshot"] as Dictionary
	var max_stack := ConfigDb.item.get_max_stack(1000)
	var old_slots: Array[Dictionary] = []
	for slot_id in 13:
		old_slots.append({"slot_id": slot_id, "item_id": 1000, "amount": max_stack})
	old_slots.append({"slot_id": 13, "item_id": 9999, "amount": 4})
	(snapshot["player"] as Dictionary)["inventory_slots"] = old_slots
	source.free()
	_reset_session_state()

	var invalid_main := _create_main(true)
	var invalid_save := invalid_main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	invalid_save.region_host_ctrl.initial_region.region_drop_ctrl.drop_fallback = null
	var invalid_result := invalid_save.can_restore_snapshot(snapshot)
	if not _expect(not invalid_result.succeeded, "缺少 DropFallback 时完整恢复预检必须失败。"):
		return false
	if not _expect(invalid_save.player.item_container.get_total_amount() == 0, "预检失败不能提前提交玩家背包。"):
		return false
	invalid_main.queue_free()
	await get_tree().process_frame
	_reset_session_state()

	var restored := _create_main(true)
	var restored_save := restored.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _prepare_and_restore(restored_save, snapshot):
		return false
	if not _expect(restored_save.player.item_container.get_amount(1000) == max_stack * 12, "当前十二格背包必须装满合法容量。"):
		return false
	var drop_ctrl := restored_save.region_host_ctrl.initial_region.region_drop_ctrl
	var overflow_drop := drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(is_instance_valid(overflow_drop) and overflow_drop.amount == max_stack, "第十三格物品必须进入区域地面。"):
		return false
	var feedback := FeedbackService.get_latest_message()
	if not _expect(feedback.contains("内容更新") and feedback.contains("储物配置变化"), "删除和 overflow 应合并为一次汇总反馈。"):
		return false

	restored.free()
	_reset_session_state()
	return true


# 为隐藏候选准备 visited regions，并执行正式预检和静默恢复。
# main_save：候选 Main 的存档编排器；snapshot：准备恢复的完整快照。
func _prepare_and_restore(main_save: MainSaveCtrl, snapshot: Dictionary) -> bool:
	var visited_ids := snapshot["session"]["visited_region_ids"] as Array
	if not _expect(main_save.region_host_ctrl.prepare_visited_regions(visited_ids).succeeded, "读档应准备全部 visited regions。"):
		return false
	var world_seed := int(snapshot["session"]["world_seed"])
	if not _expect(main_save.region_host_ctrl.prepare_resource_restore(world_seed).succeeded, "读档应准备区域资源恢复。"):
		return false
	if not _expect(main_save.can_restore_snapshot(snapshot).succeeded, "完整快照预检应该成功。"):
		return false
	return _expect(main_save.restore_snapshot(snapshot).succeeded, "完整快照恢复应该成功。")


# 创建正式 Main，并按需保持全树禁止处理。
# disabled：true 用于隐藏读档候选。
func _create_main(disabled: bool) -> Node:
	var main := MAIN_SCENE.instantiate()
	if disabled:
		main.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(main)
	if not disabled:
		var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
		assert(region_host.initialize_new_session(7319).succeeded, "WorldItemDropSaveTest：新游戏资源初始化失败。")
		var weather_ctrl := main.get_node("ServicesRoot/WeatherCtrl") as WeatherCtrl
		assert(weather_ctrl.initialize_new_game(7319).succeeded, "WorldItemDropSaveTest：天气初始化失败。")
		var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
		main_save.set_session_visible(true)
	return main


# 清理单局 Autoload，避免两个 Main 的注册互相污染。
# 形参：无。
func _reset_session_state() -> void:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()
	SaveService.clear_active_slot()


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	get_tree().quit(1)
	return false
