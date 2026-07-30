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
	var restored_progress_events: Array[Array] = []
	restored_save.npc_talk_progress_ctrl.progress_changed.connect(
		func(npc_id: int, chain_id: int, dialog_id: int, count: int) -> void:
			restored_progress_events.append([npc_id, chain_id, dialog_id, count])
	)
	var restored_unlock_events: Array[Array] = []
	restored_save.world_unlock_ctrl.unlocks_applied.connect(
		func(unlock_ids: Array[StringName]) -> void: restored_unlock_events.append(unlock_ids.duplicate())
	)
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
	if not _expect(restored_progress_events.is_empty(), "NPC 对话进度恢复不能发布历史进度信号。"):
		return
	if not _expect(restored_unlock_events.is_empty(), "WorldUnlock 恢复重建不能发布历史解锁反馈。"):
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
		var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
		assert(main_save.initialize_new_session(7319).succeeded, "SaveRestoreTest：新游戏会话初始化失败。")
		main_save.set_session_visible(true)
	return main


# 在源 Main 中建立跨区域、世界树加工、储物、pending 和玩家状态。
# main：准备修改的正式 Main。
# main_save：当前 Main 的快照编排器。
func _prepare_complex_state(main: Node, main_save: MainSaveCtrl) -> bool:
	var player := main_save.player
	player.position = Vector2(420.0, 360.0)
	player.facing_direction = Vector2.LEFT
	var root_surface := main_save.region_host_ctrl.initial_region
	var storage := root_surface.get_node("Interactables/StorageChest01/StorageContainer") as ItemContainerComp
	var storage_items: Array[ItemStack] = [ItemStack.new(1000, 7), ItemStack.new(1003, 2)]
	if not _expect(storage.try_add_items(storage_items), "测试应向正式储物箱加入多个物品堆。"):
		return false

	var world_tree := main_save.world_tree_ctrl
	var processing := world_tree.processing_comp
	var input := world_tree.input_container
	var recipe := ConfigDb.recipe.get_recipe(1000)
	var recipe_info := ConfigDb.facility.get_processing_recipe(WorldTreeCtrl.WORLD_TREE_FACILITY_ID, 1, 1000)
	var inputs: Array[ItemStack] = []
	for pair: GlobalConfig.ItemPair in recipe.inputs:
		inputs.append(ItemStack.new(pair.id, pair.amount * recipe_info.batch_size * 2))
	if not _expect(input.try_add_items(inputs), "测试应准备连续加工原料。"):
		return false
	if not _expect(processing.set_selected_recipe(1000).succeeded, "测试应选择自动加工配方。"):
		return false
	processing._run_auto_check()
	processing._process(processing.active_duration * 0.35)

	var costs := world_tree.get_next_upgrade_costs()
	for item_id: int in costs:
		var amount: int = costs[item_id]
		if item_id == WorldTreeCtrl.WATER_ITEM_ID:
			world_tree.water_container.try_add_item(item_id, amount + 3)
		else:
			player.item_container.try_add_item(item_id, amount)
	if not _expect(world_tree.try_submit_upgrade(player.item_container).succeeded, "测试应建立世界树 pending 升级。"):
		return false
	main_save.water_network_ctrl.set_minimum_water_reserve(4)
	main_save.water_network_ctrl.last_granted_once_consumer_id = &"saved_once_boundary"
	main_save.water_network_ctrl.last_granted_background_consumer_id = &"saved_background_boundary"

	var talk_plan := main_save.npc_talk_progress_ctrl.build_display_plan(20000, 0)
	if not _expect(talk_plan.succeeded, "测试应该能够建立枝管家默认链第一句计划。"):
		return false
	if not _expect(
		main_save.npc_talk_progress_ctrl.commit_display_plan(talk_plan.changes).succeeded,
		"测试应该能够提交枝管家默认链第一句进度。"
	):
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
	var processing := save_ctrl.world_tree_ctrl.processing_comp
	var running_restored := processing.state == ProcessingComp.State.RUNNING and processing.remaining_time > 0.0
	if not _expect(running_restored, "世界树 RUNNING 净水状态没有恢复。"):
		return false
	if not _expect(save_ctrl.world_tree_ctrl.pending_upgrade_level == 2, "世界树 pending 升级没有恢复。"):
		return false
	if not _expect(
		save_ctrl.water_network_ctrl.minimum_water_reserve == 4
		and save_ctrl.water_network_ctrl.last_granted_once_consumer_id == &"saved_once_boundary"
		and save_ctrl.water_network_ctrl.last_granted_background_consumer_id == &"saved_background_boundary",
		"水网保留量和两个公平游标没有恢复。"
	):
		return false
	if not _expect(GameClockService.get_day() == 1, "日期没有静默恢复。"):
		return false
	var progress := save_ctrl.npc_talk_progress_ctrl
	if not _expect(
		progress.get_talk_count(20000) == 1 and progress.get_last_read_dialog_id(20000, 0) == 1,
		"枝管家默认链进度和总次数没有恢复。"
	):
		return false
	var next_talk := progress.build_display_plan(20000, 0)
	if not _expect(
		next_talk.succeeded
		and int(next_talk.changes["dialog_id"]) == 2
		and int(next_talk.changes["expected_talk_count"]) == 1,
		"恢复后的下一次 TALK 没有从默认链正确下一句继续。"
	):
		return false
	var talk_panel := main.get_node("UiRoot/TalkPanel") as TalkPanelCtrl
	var message_label := talk_panel.find_child("MessageLabel", true, false) as Label
	var talk_stayed_hidden := (
		not talk_panel.visible
		and message_label.text.is_empty()
		and UiStateService.active_modal == UiStateService.ModalUi.NONE
	)
	if not _expect(talk_stayed_hidden, "静默恢复不能显示历史 TALK 或打开模态。"):
		return false
	var root_surface := save_ctrl.region_host_ctrl.initial_region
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
