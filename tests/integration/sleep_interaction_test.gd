extends Node

# 正式 Main 中床交互、夜晚升级和世界解锁的端到端集成测试。

# 测试直接实例化的正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 本测试独占的睡眠存档目录。
const TEST_SAVE_ROOT: String = "user://tests/wt011_sleep_interaction"


# 验证床配置、正式交互、世界树升级和首批世界解锁闭环。形参：无。
func _ready() -> void:
	GameClockService.reset_clock()
	FeedbackService.clear_message()
	SaveService._save_root_path = TEST_SAVE_ROOT
	SaveService.clear_slot(1)
	SaveService.activate_slot(1, false)

	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	if not _expect(region_host.initialize_new_session(7319).succeeded, "睡眠测试应该初始化新游戏区域资源。"):
		return
	var main_save_ctrl := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var weather_ctrl := main.get_node("ServicesRoot/WeatherCtrl") as WeatherCtrl
	assert(weather_ctrl.initialize_new_game(7319).succeeded, "SleepInteractionTest：天气初始化失败。")
	main_save_ctrl.set_session_visible(true)

	var root_surface := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var world_tree := root_surface.get_node("SetPieces/WorldTreeRoot")
	var bed := root_surface.get_node("Interactables/TreehouseBed")
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var world_unlock := main.get_node("ServicesRoot/WorldUnlockCtrl") as WorldUnlockCtrl
	var facility := bed.get_node("FacilityComp") as FacilityComp
	var interactable := bed.get_node("MainInteractable") as InteractableComp
	var ctrl := world_tree.get_node("WorldTreeCtrl") as WorldTreeCtrl
	var water := world_tree.get_node("WaterContainer") as ItemContainerComp
	var player_items := player.item_container
	var info := ConfigDb.interaction.get_interact_info(
		facility.facility_id,
		interactable.slot,
		GlobalConfig.InteractCmd.PRIMARY
	)

	if not _expect(facility.facility_id == 11001 and facility.is_valid_facility(), "床没有正确配置设施身份。"):
		return
	if not _expect(interactable.source_comp == facility and interactable.action_target == null, "床的交互区域装配错误。"):
		return
	var sleep_config_valid := info != null and info.action == GlobalConfig.InteractAct.SLEEP and info.prompt == "睡觉"
	if not _expect(sleep_config_valid, "床没有解析出 SLEEP 配置。"):
		return
	if not _expect(interactable.check_interaction(player).succeeded, "正式床的睡眠交互预检应该成功。"):
		return

	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 20)
	if not _expect(ctrl.try_submit_upgrade(player_items).succeeded, "睡眠测试没有成功提交世界树升级。"):
		return
	if not _expect(player_items.get_amount(1003) == 1, "提交升级不能扣除无关的生命芽。"):
		return

	var first_sleep := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(first_sleep.succeeded, "通过正式床执行第一次睡眠应该成功。"):
		return
	if not _expect(GameClockService.get_day() == 2 and ctrl.get_current_level() == 2, "第一次睡眠应该推进一天并完成世界树升级。"):
		return
	if not _expect(not ctrl.has_pending_upgrade() and water.get_amount(1001) == 10, "睡眠完成升级后应该清空 pending 并保留剩余淡水。"):
		return
	var expected_ids := _get_expected_unlock_ids(2)
	var expected_feedback := _build_expected_upgrade_feedback(2, 2, expected_ids)
	if not _expect(first_sleep.message == expected_feedback, "第一次睡眠没有生成升级与世界解锁清晨反馈。"):
		return
	var npc_roster := main.get_node("ServicesRoot/NpcRosterCtrl")
	if not _expect(
		npc_roster.call("get_returned_npc_ids") == [20001]
		and npc_roster.call("get_npc_actor", 20001) != null,
		"第一次睡眠必须同时提交种子守永久回归。"
	):
		return
	if not _expect(FeedbackService.get_latest_message() == first_sleep.message, "第一次睡眠反馈没有写入 FeedbackService。"):
		return
	for unlock_id: StringName in expected_ids:
		if not _expect(world_unlock.is_unlocked(unlock_id), "第一次睡眠没有提交世界解锁 %s。" % unlock_id):
			return
	await get_tree().process_frame
	if not _expect(not root_surface.has_node("SetPieces/BackMountainRoots"), "首个复苏后应该移除后山入口枯根。"):
		return
	if not _expect((root_surface.get_node("SetPieces/RestoredPatchVisual") as Sprite2D).visible, "首个复苏后应该显示复苏地表。"):
		return
	if not _expect((root_surface.get_node("SetPieces/RootRuinsHintVisual") as Sprite2D).visible, "首个复苏后应该显示根下遗迹提示。"):
		return

	var second_sleep := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(second_sleep.succeeded, "通过正式床执行第二次睡眠应该成功。"):
		return
	if not _expect(GameClockService.get_day() == 3 and ctrl.get_current_level() == 2, "第二次睡眠不能重复完成世界树升级。"):
		return
	if not _expect(water.get_amount(1001) == 10, "第二次睡眠不能再次扣除世界树淡水。"):
		return
	var calm_feedback_valid := (
		second_sleep.message == "第 3 天清晨：一夜平静过去。"
		and FeedbackService.get_latest_message() == second_sleep.message
	)
	if not _expect(calm_feedback_valid, "第二次睡眠没有生成平静清晨反馈。"):
		return
	if not await _test_forced_faint_returns_to_bed(main, region_host, player, bed):
		return

	main.queue_free()
	await get_tree().process_frame
	SaveService.clear_active_slot()
	SaveService.clear_slot(1)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] sleep interaction passed")
	get_tree().quit(0)


# 验证玩家跨区后到达 02:00 会自动结算，并回到正式床 WakePoint。
# main/region_host/player/bed：正式 Main 及其中的相关运行时节点。
func _test_forced_faint_returns_to_bed(
	main: Node,
	region_host: RegionHostCtrl,
	player: PlayerCtrl,
	bed: Node
) -> bool:
	var travel := region_host.request_travel(player, &"world_tree_middle", &"from_root_surface")
	if not _expect(travel.succeeded, "强制昏倒测试无法开始跨区域旅行。"):
		return false
	var clock_data := {
		"day": 3,
		"minute_of_day": 119.0,
		"game_day_real_seconds": 1080.0,
	}
	if not _expect(GameClockService.load_save_data(clock_data).succeeded, "强制昏倒测试无法恢复 01:59。"):
		return false
	GameClockService._advance_real_seconds(0.75)
	await region_host.travel_completed
	await get_tree().process_frame
	var wake_point := bed.get_node("WakePoint") as Marker2D
	var sleep_ctrl: Node = main.get_node("ServicesRoot/SleepTransitionCtrl")
	return _expect(
		GameClockService.get_day() == 4
		and GameClockService.get_hour() == 6
		and GameClockService.get_minute() == 0
		and region_host.get_active_region_id() == &"root_surface"
		and player.global_position.is_equal_approx(wake_point.global_position)
		and not bool(sleep_ctrl.call(&"is_transition_locked")),
		"02:00 强制昏倒没有在正式床完成同一睡眠事务。"
	)


# 返回指定世界树等级下应该满足的正式世界解锁 ID。
# level：用于计算 BUILDING_LEVEL 条件的目标等级。
func _get_expected_unlock_ids(level: int) -> Array[StringName]:
	var result: Array[StringName] = []
	var candidates := ConfigDb.world.get_ids_by_dependency(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID
	)
	for unlock_id: StringName in candidates:
		var info := ConfigDb.world.get_info(unlock_id)
		var satisfied := true
		for condition: GlobalConfig.Condition in info.conds:
			if condition.type != GlobalConfig.CondType.BUILDING_LEVEL or level < condition.target_value:
				satisfied = false
				break
		if satisfied:
			result.append(unlock_id)
	result.sort_custom(Callable(self, "_string_name_precedes"))
	return result


# 构造正式排序和最多三条摘要下的升级清晨反馈。
# day：日期推进后的天数。
# level：升级完成后的世界树等级。
# unlock_ids：本夜首次满足的解锁 ID。
func _build_expected_upgrade_feedback(day: int, level: int, unlock_ids: Array[StringName]) -> String:
	var sorted_ids: Array[StringName] = []
	sorted_ids.assign(unlock_ids)
	sorted_ids.sort_custom(Callable(self, "_summary_id_precedes"))

	var lines := PackedStringArray(["第 %d 天清晨：世界树成长至 Lv%d。" % [day, level]])
	var displayed_count := 0
	for unlock_id: StringName in sorted_ids:
		var message := ConfigDb.world.get_info(unlock_id).summary_text
		if message.is_empty():
			continue
		lines.append("- %s" % message)
		displayed_count += 1
		if displayed_count >= 3:
			break
	lines.append("- %s" % ConfigDb.npc.get_unlock(20001).feedback)
	return "\n".join(lines)


# 比较两个正式解锁摘要的预期顺序。
# left_id：左侧解锁 ID。
# right_id：右侧解锁 ID。
func _summary_id_precedes(left_id: StringName, right_id: StringName) -> bool:
	var left_info := ConfigDb.world.get_info(left_id)
	var right_info := ConfigDb.world.get_info(right_id)
	if left_info.summary_priority != right_info.summary_priority:
		return left_info.summary_priority > right_info.summary_priority
	return String(left_id) < String(right_id)


# 按 StringName 文本提供稳定字典序。
# left_id：左侧稳定 ID。
# right_id：右侧稳定 ID。
func _string_name_precedes(left_id: StringName, right_id: StringName) -> bool:
	return String(left_id) < String(right_id)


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
