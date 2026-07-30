extends Node

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const WAIT_FRAMES := 1200


func _ready() -> void:
	SaveService._save_root_path = "user://tests/wt085_craft_chain"
	SaveService.clear_slot(1)
	SaveService.activate_slot(1, false)
	var source := MAIN_SCENE.instantiate()
	add_child(source)
	await get_tree().process_frame
	var host := source.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	if not _expect(host.initialize_new_session(85003).succeeded, "制作链测试应该初始化正式区域。"):
		return
	var source_save := source.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var weather_ctrl := source.get_node("ServicesRoot/WeatherCtrl") as WeatherCtrl
	assert(weather_ctrl.initialize_new_game(85003).succeeded, "TwiglingCraftChainTest：天气初始化失败。")
	source_save.set_session_visible(true)
	var player := source.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var nest_repair := source.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/Interactables/TwigNest01/FacilityRepairComp"
	) as FacilityRepairComp
	if not _expect(player.item_container.try_add_items(nest_repair.get_repair_costs()), "测试应该准备巢庭材料。"):
		return
	if not _expect(nest_repair.try_repair(player.item_container).succeeded, "测试应该修复巢庭。"):
		return
	var region := host.get_registered_region(&"root_surface")
	var work_point := source.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/SetPieces/WorldTreeRoot/FacilityWorkPoint"
	) as WorkPointComp
	var marker := Marker2D.new()
	region.actors.add_child(marker)
	marker.global_position = work_point.get_entry_target().global_position
	var roster := source.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var created := roster.try_create_twigling(30001, marker)
	if not _expect(created.succeeded, "制作链测试应该创建制作小人。"):
		return
	var twigling := created.changes["twigling"] as TwiglingCtrl
	if not _expect(twigling.try_learn_recipe(1000).succeeded, "测试制作小人应该学会净水配方。"):
		return
	var source_container := source.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/Interactables/StorageChest01/StorageContainer"
	) as ItemContainerComp
	if not _expect(source_container.try_add_item(1000, 3), "测试应该在原料仓准备三份污水。"):
		return
	var request := _make_request()
	var task_ctrl := source.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var posted := task_ctrl.try_post_request(request)
	if not _expect(posted.succeeded, "制作需求应该能够发布：%s" % posted.message):
		return
	if not _expect(task_ctrl.refresh_now().succeeded, "制作需求应该完成首次调度。"):
		return
	if not await _wait_for_processing(task_ctrl):
		return
	if not _expect(
		host.world_tree_ctrl.input_container.try_remove_item(1000, 1),
		"玩家应该能在第一轮中拿走尚未消耗的下一轮原料。"
	):
		return
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "加工中制作快照应该能够构建：%s" % snapshot_result.message):
		return
	var snapshot := snapshot_result.changes["snapshot"] as Dictionary
	if not _expect(SaveService.CURRENT_SCHEMA_VERSION == 18, "WT-046B1 必须使用 schema v18。"):
		return
	source.queue_free()
	await get_tree().process_frame

	var restored := MAIN_SCENE.instantiate()
	add_child(restored)
	await get_tree().process_frame
	var restored_save := restored.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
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
	var validation := restored_save.can_restore_snapshot(snapshot)
	if not _expect(validation.succeeded, "加工中制作快照应该通过恢复预检：%s" % validation.message):
		return
	if not _expect(restored_save.restore_snapshot(snapshot).succeeded, "加工中制作快照应该完成恢复。"):
		return
	var restored_task := restored.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var restored_water := restored_save.world_tree_ctrl.water_container
	for _frame: int in WAIT_FRAMES:
		await get_tree().physics_frame
		if restored_task.get_craft_orders().is_empty() and restored_water.get_amount(1001) >= 2:
			break
	if not _expect(
		restored_water.get_amount(1001) == 2,
		"制作恢复后应该准确产出两份淡水：%s" % _build_diagnostic(restored_task, restored_save)
	):
		return
	if not _expect(restored_task.get_craft_orders().is_empty(), "制作订单清包后应该完整终结。"):
		return
	var restored_twigling := restored_task.twigling_roster_ctrl.get_twigling(&"twigling_0001")
	if not _expect(restored_twigling.inventory.get_total_amount() == 0, "制作订单终结后小人背包必须为空。"):
		return
	if not _expect(restored_twigling.get_current_exp() == 2, "两轮真实加工应该结算两点制作经验。"):
		return
	restored.queue_free()
	SaveService.clear_active_slot()
	SaveService.clear_slot(1)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-085 craft chain passed")
	get_tree().quit(0)


func _make_request() -> TwiglingCraftRequest:
	var request := TwiglingCraftRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, 1001, 2, TwiglingCraftRequest.SelectorMode.SPECIFIC, 1000, 2
	)
	request.ingredient_default_selector = {
		"mode": TwiglingCraftRequest.SelectorMode.SPECIFIC,
		"region_id": "root_surface",
		"facility_instance_id": "facility_11002_0001",
		"storage_key": "storage",
	}
	request.facility_default_selector = {
		"mode": TwiglingCraftRequest.SelectorMode.SPECIFIC,
		"region_id": "root_surface",
		"facility_instance_id": "facility_10000_0001",
	}
	request.destination_default_selector = {
		"mode": TwiglingCraftRequest.SelectorMode.SPECIFIC,
		"region_id": "root_surface",
		"facility_instance_id": "facility_10000_0001",
		"storage_key": "water",
	}
	return request


func _wait_for_processing(task_ctrl: TwiglingTaskCtrl) -> bool:
	for _frame: int in WAIT_FRAMES:
		await get_tree().physics_frame
		var orders := task_ctrl.get_craft_orders()
		if orders.size() == 1 and orders[0].phase == TwiglingCraftOrder.Phase.PROCESSING:
			return true
	return _expect(false, "等待制作订单进入 PROCESSING 超时。")


func _build_diagnostic(task_ctrl: TwiglingTaskCtrl, save_ctrl: MainSaveCtrl) -> Dictionary:
	var processing := save_ctrl.world_tree_ctrl.processing_comp
	var result := {
		"water": save_ctrl.world_tree_ctrl.water_container.get_amount(1001),
		"input": save_ctrl.world_tree_ctrl.input_container.get_amount(1000),
		"processing_state": processing.state,
		"processing_owner": processing.get_control_owner_id(),
	}
	var orders := task_ctrl.get_craft_orders()
	if not orders.is_empty():
		var order := orders[0]
		result["order_status"] = order.status
		result["order_phase"] = order.phase
		result["wait_reason"] = order.wait_reason
		result["cycles"] = order.current_batch_cycles_completed
		var twigling := task_ctrl.twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
		if is_instance_valid(twigling):
			result["inventory"] = twigling.inventory.get_all_item_amounts()
			result["nav_state"] = twigling.nav_ctrl.get_state()
			result["position"] = twigling.global_position
	var source_container := save_ctrl.region_host_ctrl.get_registered_region(&"root_surface").get_node(
		"Interactables/StorageChest01/StorageContainer"
	) as ItemContainerComp
	result["source"] = source_container.get_amount(1000)
	return result


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	SaveService.clear_active_slot()
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	get_tree().quit(1)
	return false
