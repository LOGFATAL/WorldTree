extends Node

# WT-037 名册在当前 schema 下的快照、携带物和隐藏 Main 恢复专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const TEST_SLOT := 1


# 场景就绪后验证当前 schema 的完整 Main 快照往返。
# 形参：无。
func _ready() -> void:
	SaveService._save_root_path = "user://tests/wt037_twigling_save"
	SaveService.clear_slot(TEST_SLOT)
	SaveService.activate_slot(TEST_SLOT, false)
	var source := MAIN_SCENE.instantiate()
	add_child(source)
	await get_tree().process_frame
	var source_region_host := source.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	if not _expect(source_region_host.initialize_new_session(7319).succeeded, "存档测试应该初始化新区域会话。"):
		return
	var source_save := source.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var weather_ctrl := source.get_node("ServicesRoot/WeatherCtrl") as WeatherCtrl
	assert(weather_ctrl.initialize_new_game(7319).succeeded, "TwiglingSaveTest：天气初始化失败。")
	source_save.set_session_visible(true)
	var source_roster := source.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var nest_root := source_region_host.initial_region.get_node("Interactables/TwigNest01")
	var repair := nest_root.get_node("FacilityRepairComp") as FacilityRepairComp
	var player := source.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	if not _expect(player.item_container.try_add_items(repair.get_repair_costs()), "存档测试应该能够准备巢庭修复材料。"):
		return
	if not _expect(repair.try_repair(player.item_container).succeeded, "存档测试应该能够修复巢庭。"):
		return
	if not _expect(NightService.resolve_night().succeeded, "存档测试应该能够完成首次嫩枝出生。"):
		return
	var source_twigling := source_roster.get_twiglings()[0]
	if not _expect(source_twigling.try_add_exp(100).succeeded, "存档测试应该把小人提升到 Lv2。"):
		return
	if not _expect(source_twigling.inventory.try_add_items([ItemStack.new(1000, 1)]), "嫩枝应该能够携带物品。"):
		return
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "当前 schema 快照应该能够构建：%s" % snapshot_result.message):
		return
	var snapshot: Dictionary = snapshot_result.changes["snapshot"]
	if not _expect(snapshot.has("twiglings"), "完整快照必须包含 twiglings 分区。"):
		return
	var envelope := snapshot.duplicate(true)
	envelope["schema_version"] = SaveService.CURRENT_SCHEMA_VERSION
	envelope["game_version"] = SaveService.GAME_VERSION
	envelope["saved_at_utc"] = "2026-07-19T00:00:00Z"
	var prepared := SaveService._prepare_snapshot(envelope)
	if not _expect(prepared.succeeded, "当前 schema 完整快照应该通过 SaveService 验证。"):
		return
	var twigling_save: Dictionary = snapshot["twiglings"]
	source.free()

	var restored := MAIN_SCENE.instantiate()
	add_child(restored)
	await get_tree().process_frame
	var restored_save := restored.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var session: Dictionary = snapshot["session"]
	var regions_ready := restored_save.region_host_ctrl.prepare_visited_regions(session["visited_region_ids"])
	if not _expect(regions_ready.succeeded, "恢复测试应该准备已访问区域。"):
		return
	var resources_ready := restored_save.region_host_ctrl.prepare_resource_restore(int(session["world_seed"]))
	if not _expect(resources_ready.succeeded, "恢复测试应该准备资源种子。"):
		return
	var restored_roster := restored.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var invalid_next := twigling_save.duplicate(true)
	invalid_next["next_twigling_index"] = 1
	if not _expect(not restored_roster.can_load_save_data(invalid_next).succeeded, "名册不能回退历史实例编号。"):
		return
	var invalid_type := twigling_save.duplicate(true)
	(invalid_type["units"]["twigling_0001"] as Dictionary)["type_id"] = 9999
	if not _expect(not restored_roster.can_load_save_data(invalid_type).succeeded, "未知嫩枝类型必须拒绝读档。"):
		return
	var invalid_level := twigling_save.duplicate(true)
	(invalid_level["units"]["twigling_0001"] as Dictionary)["level"] = 99
	if not _expect(not restored_roster.can_load_save_data(invalid_level).succeeded, "未知嫩枝等级必须拒绝读档。"):
		return
	var invalid_exp := twigling_save.duplicate(true)
	(invalid_exp["units"]["twigling_0001"] as Dictionary)["current_exp"] = 100
	if not _expect(not restored_roster.can_load_save_data(invalid_exp).succeeded, "达到门槛但未升级的经验必须拒绝读档。"):
		return
	var invalid_inventory := twigling_save.duplicate(true)
	var invalid_unit := invalid_inventory["units"]["twigling_0001"] as Dictionary
	invalid_unit["inventory_slots"] = [{"slot_id": 0, "item_id": 1000, "amount": 999999}]
	if not _expect(not restored_roster.can_load_save_data(invalid_inventory).succeeded, "不兼容携带物必须拒绝读档。"):
		return
	if not _expect(restored_save.can_restore_snapshot(snapshot).succeeded, "嫩枝快照应该通过 Main 恢复预检。"):
		return
	if not _expect(restored_save.restore_snapshot(snapshot).succeeded, "嫩枝快照应该完成隐藏恢复。"):
		return
	if not _expect(restored_roster.get_save_data() == twigling_save, "嫩枝名册恢复后快照应该保持等价。"):
		return
	var restored_twigling := restored_roster.get_twigling(&"twigling_0001")
	if not _expect(is_instance_valid(restored_twigling), "恢复后应该找回 twigling_0001。"):
		return
	if not _expect(restored_twigling.inventory.get_amount(1000) == 1, "恢复后嫩枝携带物数量应该保持不变。"):
		return
	if not _expect(restored_twigling.get_level() == 2 and restored_twigling.inventory.get_slot_count() == 2,
		"恢复必须先按 Lv2 容量创建背包。"):
		return

	restored.free()
	await get_tree().process_frame
	var fallback_snapshot := snapshot.duplicate(true)
	(fallback_snapshot["world_tree"] as Dictionary)["level"] = 2
	var fallback_units := (fallback_snapshot["twiglings"] as Dictionary)["units"] as Dictionary
	var fallback_unit := fallback_units["twigling_0001"] as Dictionary
	fallback_unit["region_id"] = "removed_region"
	fallback_unit["position"] = {"x": 99999.0, "y": 99999.0}
	FeedbackService.clear_message()

	var fallback_main := MAIN_SCENE.instantiate()
	add_child(fallback_main)
	await get_tree().process_frame
	var fallback_save := fallback_main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var fallback_session := fallback_snapshot["session"] as Dictionary
	var fallback_regions := fallback_save.region_host_ctrl.prepare_visited_regions(fallback_session["visited_region_ids"])
	if not _expect(fallback_regions.succeeded, "回退测试应该准备全部已访问区域。"):
		return
	var fallback_resources := fallback_save.region_host_ctrl.prepare_resource_restore(int(fallback_session["world_seed"]))
	if not _expect(fallback_resources.succeeded, "回退测试应该准备资源恢复环境。"):
		return
	if not _expect(fallback_save.can_restore_snapshot(fallback_snapshot).succeeded, "非法嫩枝坐标应该进入回退计划而非拒绝整档。"):
		return
	if not _expect(fallback_save.restore_snapshot(fallback_snapshot).succeeded, "非法嫩枝坐标应该完成安全回退。"):
		return
	var fallback_region := fallback_save.region_host_ctrl.initial_region
	var fallback_roster := fallback_main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var fallback_twigling := fallback_roster.get_twigling(&"twigling_0001")
	if not _expect(fallback_twigling.get_region_ctrl() == fallback_region, "非法位置嫩枝应该回到玩家区域。"):
		return
	var navigation := fallback_region.region_navigation_ctrl
	if not _expect(navigation.is_world_position_walkable(fallback_twigling.global_position), "嫩枝回退位置必须可走。"):
		return
	var fallback_player := fallback_main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var twigling_cell := navigation.world_to_cell(fallback_twigling.global_position)
	var player_cell := navigation.world_to_cell(fallback_player.global_position)
	if not _expect(twigling_cell != player_cell, "嫩枝回退不能与玩家占用同一导航格。"):
		return
	if not _expect(fallback_twigling.inventory.get_amount(1000) == 1, "位置回退不能清空嫩枝携带物。"):
		return
	if not _expect(fallback_region.get_node_or_null("SetPieces/BackMountainRoots") == null, "恢复等级 2 前必须同步移除枯根。"):
		return
	if not _expect(navigation.is_initialized(), "永久解锁应用后必须建立最终导航网格。"):
		return
	if not _expect(FeedbackService.get_latest_message().contains("嫩枝小人"), "多个恢复调整应该只包含一条嫩枝回退摘要。"):
		return

	fallback_main.queue_free()
	await get_tree().process_frame
	SaveService.clear_active_slot()
	SaveService.clear_slot(TEST_SLOT)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-037 twigling save passed")
	get_tree().quit(0)


# 验证测试条件，失败时结束当前 Godot 测试进程。
# condition：必须满足的条件。
# message：失败时显示的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
