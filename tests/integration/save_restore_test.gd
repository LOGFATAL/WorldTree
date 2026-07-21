extends Node

# WT-011 正式 Main 的设施、区域、加工、世界树、玩家和解锁状态 round trip 集成测试。

# 正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 本测试独占的 SaveService 根目录。
const TEST_SAVE_ROOT: String = "user://tests/wt011_save_restore"


# 构造复杂运行状态并验证完整快照恢复后的确定性。
# 形参：无。
func _ready() -> void:
	_reset_session_state()
	SaveService._save_root_path = TEST_SAVE_ROOT
	SaveService.clear_slot(1)
	SaveService.activate_slot(1, false)

	var source := _create_main(false)
	if not _expect(is_instance_valid(source), "源 Main 应该能够实例化。"):
		return
	var source_save := source.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _prepare_complex_state(source, source_save):
		return
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "复杂运行状态应该能够构建快照。"):
		return
	var expected := snapshot_result.changes["snapshot"] as Dictionary
	source.free()
	_reset_session_state()
	SaveService.activate_slot(1, false)

	var restored := _create_main(true)
	var restored_save := restored.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var visited_ids := expected["session"]["visited_region_ids"] as Array
	if not _expect(restored_save.region_host_ctrl.prepare_visited_regions(visited_ids).succeeded, "读档应准备全部已访问区域。"):
		return
	var world_seed := int(expected["session"]["world_seed"])
	if not _expect(restored_save.region_host_ctrl.prepare_resource_restore(world_seed).succeeded, "读档应准备区域资源恢复。"):
		return
	if not _expect(restored_save.can_restore_snapshot(expected).succeeded, "完整快照预检应该成功。"):
		return
	if not _expect(restored_save.restore_snapshot(expected).succeeded, "完整快照静默恢复应该成功。"):
		return
	var actual_result := restored_save.build_gameplay_snapshot()
	if not _expect(actual_result.succeeded, "恢复后应该能够重新构建快照：%s" % actual_result.message):
		return
	var actual := actual_result.changes["snapshot"] as Dictionary
	if not _expect_snapshots_equal(expected, actual):
		return
	if not _verify_restored_runtime(restored):
		return

	restored.free()
	_reset_session_state()
	SaveService.clear_slot(1)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-011 save restore passed")
	get_tree().quit(0)


# 创建正式 Main，并按需保持全树禁止处理。
# disabled：true 用于隐藏读档候选。
func _create_main(disabled: bool) -> Node:
	var main := MAIN_SCENE.instantiate()
	if disabled:
		main.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(main)
	if not disabled:
		var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
		assert(region_host.initialize_new_session(7319).succeeded, "SaveRestoreTest：新游戏资源初始化失败。")
	return main


# 在源 Main 中建立跨区域、修复、加工、储物、世界树 pending 和玩家状态。
# main：准备修改的正式 Main。
# main_save：当前 Main 的快照编排器。
func _prepare_complex_state(main: Node, main_save: MainSaveCtrl) -> bool:
	GameClockService.set_day(6)
	var player := main_save.player
	player.position = Vector2(420.0, 360.0)
	player.facing_direction = Vector2.LEFT
	var root_surface := main_save.region_host_ctrl.initial_region
	var storage := root_surface.get_node("Interactables/StorageChest01/StorageContainer") as ItemContainerComp
	var storage_items: Array[ItemStack] = [ItemStack.new(1000, 7), ItemStack.new(1003, 2)]
	if not _expect(storage.try_add_items(storage_items), "测试应向正式储物箱加入多个物品堆。"):
		return false

	var repair_node := root_surface.get_node("Interactables/RootWaterPurifierRuin01")
	var repair := repair_node.get_node("FacilityRepairComp") as FacilityRepairComp
	if not _expect(player.item_container.try_add_items(repair.get_repair_costs()), "测试应准备设施修复材料。"):
		return false
	if not _expect(repair.try_repair(player.item_container).succeeded, "测试应完成破损净水器修复。"):
		return false

	var purifier := root_surface.get_node("Interactables/SimplePurifier01")
	var processing := purifier.get_node("ProcessingComp") as ProcessingComp
	var input := purifier.get_node("InputContainer") as ItemContainerComp
	var recipe := ConfigDb.recipe.get_recipe(1000)
	var recipe_info := ConfigDb.facility.get_processing_recipe(11000, 1, 1000)
	var inputs: Array[ItemStack] = []
	for pair: GlobalConfig.ItemPair in recipe.inputs:
		inputs.append(ItemStack.new(pair.id, pair.amount * recipe_info.batch_size * 2))
	if not _expect(input.try_add_items(inputs), "测试应准备连续加工原料。"):
		return false
	if not _expect(processing.try_start(1000).succeeded, "测试应启动 RUNNING 加工。"):
		return false
	processing._process(processing.active_duration * 0.35)

	var world_tree := main_save.world_tree_ctrl
	var costs := world_tree.get_next_upgrade_costs()
	for item_id: int in costs:
		var amount: int = costs[item_id]
		if item_id == WorldTreeCtrl.WATER_ITEM_ID:
			world_tree.water_container.try_add_item(item_id, amount + 3)
		else:
			player.item_container.try_add_item(item_id, amount)
	if not _expect(world_tree.try_submit_upgrade(player.item_container).succeeded, "测试应建立世界树 pending 升级。"):
		return false

	main_save.world_unlock_ctrl.acknowledge_unlocks([&"historical_unknown_unlock"])
	for region_id: StringName in [&"back_mountain", &"world_tree_middle"]:
		var spawn_id := main_save.region_host_ctrl.get_default_spawn_id(region_id)
		var region := main_save.region_host_ctrl._prepare_region(region_id, spawn_id, true)
		if not _expect(is_instance_valid(region), "新游戏测试应初始化区域 %s。" % region_id):
			return false
	return true


# 验证恢复后的关键运行语义，而不只比较 JSON。
# main：已经完成静默恢复的候选 Main。
func _verify_restored_runtime(main: Node) -> bool:
	var save_ctrl := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var root_surface := save_ctrl.region_host_ctrl.initial_region
	var repaired := root_surface.get_node("Interactables/RootWaterPurifierRuin01")
	var repaired_facility := repaired.get_node("FacilityComp") as FacilityComp
	var repaired_interactable := repaired.get_node("MainInteractable") as InteractableComp
	if not _expect(repaired_facility.level == 1 and repaired_interactable.slot == &"main", "修复派生状态没有恢复。"):
		return false
	var processing := root_surface.get_node("Interactables/SimplePurifier01/ProcessingComp") as ProcessingComp
	var running_restored := processing.state == ProcessingComp.State.RUNNING and processing.remaining_time > 0.0
	if not _expect(running_restored, "RUNNING 状态没有恢复。"):
		return false
	if not _expect(save_ctrl.world_tree_ctrl.pending_upgrade_level == 2, "世界树 pending 升级没有恢复。"):
		return false
	if not _expect(GameClockService.get_day() == 6, "日期没有静默恢复。"):
		return false
	var storage := root_surface.get_node("Interactables/StorageChest01/StorageContainer") as ItemContainerComp
	if not _expect(storage.get_amount(1000) == 7 and storage.get_amount(1003) == 2, "正式储物箱库存没有恢复。"):
		return false
	var registered_ids := save_ctrl.region_host_ctrl.get_registered_region_ids()
	var regions_ready := registered_ids.size() == 4 and registered_ids.has(&"root_surface")
	regions_ready = regions_ready and registered_ids.has(&"world_tree_middle")
	regions_ready = regions_ready and registered_ids.has(&"back_mountain")
	regions_ready = regions_ready and registered_ids.has(&"twigling_nest")
	return _expect(regions_ready, "三个已访问区域和预加载巢庭没有全部恢复。")


# 清理单局 Autoload，避免前一棵 Main 污染下一棵候选。
# 形参：无。
func _reset_session_state() -> void:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()
	SaveService.clear_active_slot()


# 逐分区比较快照，并在失败时输出最小差异上下文。
# expected：源 Main 构建的快照。
# actual：恢复 Main 重新构建的快照。
func _expect_snapshots_equal(expected: Dictionary, actual: Dictionary) -> bool:
	for key: String in expected:
		if expected[key] != actual.get(key):
			push_error("[WorldTreeTest] 快照分区 %s 不一致。expected=%s actual=%s" % [
				key,
				JSON.stringify(expected[key]),
				JSON.stringify(actual.get(key)),
			])
			get_tree().quit(1)
			return false
	return true


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	get_tree().quit(1)
	return false
