extends Node

# WT-084 正式 Main 中 GATHER 小人采集并交付完整产物专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")


func _ready() -> void:
	SaveService._save_root_path = "user://tests/wt084_harvest_flow"
	SaveService.clear_slot(1)
	SaveService.activate_slot(1, false)
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	if not _expect(host.initialize_new_session(40040).succeeded, "正式区域应该能够初始化。"):
		return
	var source_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var weather_ctrl := main.get_node("ServicesRoot/WeatherCtrl") as WeatherCtrl
	assert(weather_ctrl.initialize_new_game(40040).succeeded, "TwiglingHarvestFlowTest：天气初始化失败。")
	source_save.set_session_visible(true)
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var nest_repair := main.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/Interactables/TwigNest01/FacilityRepairComp"
	) as FacilityRepairComp
	if not _expect(player.item_container.try_add_items(nest_repair.get_repair_costs()), "测试应该能够准备巢庭材料。"):
		return
	if not _expect(nest_repair.try_repair(player.item_container).succeeded, "测试应该能够修复巢庭。"):
		return
	var region := host.get_registered_region(&"root_surface")
	var point := region.region_resource_ctrl.get_active_resources(40000)[0]
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var marker := Marker2D.new()
	marker.position = point.get_work_point().get_entry_target().global_position
	region.actors.add_child(marker)
	var created := roster.try_create_twigling(30000, marker)
	if not _expect(created.succeeded, "GATHER 小人应该能够创建。"):
		return
	var twigling := created.changes["twigling"] as TwiglingCtrl
	twigling.global_position = point.get_work_point().get_entry_target().global_position
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var endpoint := {"region_id": "root_surface", "facility_instance_id": "facility_11002_0001", "storage_key": "storage"}
	var request := TwiglingHarvestRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, &"root_surface", 40000, 1000, endpoint, 20
	)
	var posted := task_ctrl.try_post_request(request)
	if not _expect(posted.succeeded, "采集需求应该能够发布。"):
		return
	task_ctrl.refresh_now()
	if not _expect(task_ctrl.get_harvest_orders().size() == 1, "采集需求应该创建一张订单。"):
		return
	var harvesting_order: TwiglingHarvestOrder = null
	for _frame: int in 240:
		await get_tree().physics_frame
		var orders := task_ctrl.get_harvest_orders()
		if not orders.is_empty() and orders[0].phase == TwiglingHarvestOrder.Phase.HARVESTING:
			harvesting_order = orders[0]
			break
	if not _expect(is_instance_valid(harvesting_order), "测试必须在 HARVESTING 阶段构建睡眠快照。"):
		return
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "HARVESTING 快照应该能够构建：%s" % snapshot_result.message):
		return
	var snapshot := snapshot_result.changes["snapshot"] as Dictionary
	if not _expect(SaveService.CURRENT_SCHEMA_VERSION == 19, "WT-046B2 后的正式存档必须使用 schema v19。"):
		return
	main.queue_free()
	await get_tree().process_frame

	var restored_main := MAIN_SCENE.instantiate()
	add_child(restored_main)
	await get_tree().process_frame
	var restored_save := restored_main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var session := snapshot["session"] as Dictionary
	if not _expect(
		restored_save.region_host_ctrl.prepare_visited_regions(session["visited_region_ids"]).succeeded,
		"恢复前应该准备已访问区域。"
	):
		return
	if not _expect(
		restored_save.region_host_ctrl.prepare_resource_restore(int(session["world_seed"])).succeeded,
		"恢复前应该准备资源运行时。"
	):
		return
	var restore_validation := restored_save.can_restore_snapshot(snapshot)
	if not _expect(restore_validation.succeeded, "HARVESTING 快照应该通过恢复预检：%s" % restore_validation.message):
		return
	if not _expect(restored_save.restore_snapshot(snapshot).succeeded, "HARVESTING 快照应该完成恢复。"):
		return
	var target := restored_main.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/Interactables/StorageChest01/StorageContainer"
	) as ItemContainerComp
	for _frame: int in 900:
		await get_tree().physics_frame
		if target.get_amount(1000) >= 20:
			break
	if not _expect(target.get_amount(1000) >= 20, "GATHER 小人应该把完整产物交付到目标仓库。"):
		return
	if not _expect(target.get_amount(1000) == 20, "读档恢复不能重复产出或交付采集物。"):
		return
	var restored_twigling := restored_save.twigling_roster_ctrl.get_twigling(&"twigling_0001")
	if not _expect(restored_twigling.get_current_exp() == 20, "完整采集产物应该按实际数量结算经验。"):
		return
	restored_main.queue_free()
	SaveService.clear_active_slot()
	SaveService.clear_slot(1)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-084 harvest flow passed")
	get_tree().quit(0)


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
