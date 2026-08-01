extends Node

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")
const TEST_SAVE_ROOT := "user://tests/wt046b2_npc_schedule"
const SEED_KEEPER_ID := 20001


func _ready() -> void:
	SaveService._save_root_path = TEST_SAVE_ROOT
	_reset_session_state()
	SaveService.clear_slot(1)
	SaveService.activate_slot(1, false)
	var source := MAIN_SCENE.instantiate()
	add_child(source)
	var source_save := source.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(source_save.initialize_new_session(46205).succeeded, "位姿存档测试无法初始化源 Main。"):
		return
	source_save.set_session_visible(true)
	var source_roster := source.get_node("ServicesRoot/NpcRosterCtrl") as NpcRosterCtrl
	if not _return_seed_keeper(source_save, source_roster):
		return
	var source_actor := source_roster.get_npc_actor(SEED_KEEPER_ID) as NpcActorCtrl
	var root := source_save.region_host_ctrl.get_registered_region(&"root_surface")
	var market := root.get_spawn(&"market_stall_01")
	if not _expect(
		source_actor.commit_controlled_pose(root, market.global_position, Vector2.LEFT).succeeded,
		"无法提交待保存 NPC 位姿。"
	):
		return
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "无法构建包含 NPC 位姿的完整快照。"):
		return
	var snapshot := (snapshot_result.changes["snapshot"] as Dictionary).duplicate(true)
	var saved_pose := snapshot["npc_schedule"]["actors"][str(SEED_KEEPER_ID)] as Dictionary
	if not _expect(
		saved_pose["region_id"] == "root_surface"
		and saved_pose["position"] == {"x": market.position.x, "y": market.position.y}
		and saved_pose["facing"] == {"x": -1.0, "y": 0.0},
		"npc_schedule 只能保存真实区域、位置和朝向。"
	):
		return
	if not _test_invalid_pose_contracts(snapshot):
		return
	source.queue_free()
	await get_tree().process_frame

	_reset_session_state()
	var restored := MAIN_SCENE.instantiate()
	add_child(restored)
	var restored_save := restored.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var session := snapshot["session"] as Dictionary
	if not _expect(
		restored_save.region_host_ctrl.prepare_visited_regions(session["visited_region_ids"]).succeeded
		and restored_save.region_host_ctrl.prepare_resource_restore(int(session["world_seed"])).succeeded,
		"位姿读档测试无法准备区域。"
	):
		return
	var validation := restored_save.can_restore_snapshot(snapshot)
	if not _expect(validation.succeeded, "合法 NPC 位姿快照预检失败：%s" % validation.message):
		return
	if not _expect(restored_save.restore_snapshot(snapshot).succeeded, "合法 NPC 位姿快照恢复失败。"):
		return
	var restored_roster := restored.get_node("ServicesRoot/NpcRosterCtrl") as NpcRosterCtrl
	var restored_actor := restored_roster.get_npc_actor(SEED_KEEPER_ID) as NpcActorCtrl
	if not _expect(
		is_instance_valid(restored_actor)
		and restored_actor.position == Vector2(float(saved_pose["position"]["x"]), float(saved_pose["position"]["y"]))
		and restored_actor.get_region_actor_facing() == Vector2.LEFT,
		"读档必须从保存的真实位姿恢复，再按当前日程继续。"
	):
		return

	restored.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	SaveService.clear_slot(1)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-046B2 npc schedule save passed")
	get_tree().quit(0)


func _test_invalid_pose_contracts(snapshot: Dictionary) -> bool:
	var missing_section := snapshot.duplicate(true)
	missing_section.erase("npc_schedule")
	var missing_result := SaveService._prepare_snapshot(_envelope(missing_section))
	if not _expect(not missing_result.succeeded, "schema 19 不能缺少 npc_schedule。"):
		return false
	var zero_facing := snapshot.duplicate(true)
	zero_facing["npc_schedule"]["actors"][str(SEED_KEEPER_ID)]["facing"] = {"x": 0.0, "y": 0.0}
	if not _expect(not SaveService._prepare_snapshot(_envelope(zero_facing)).succeeded, "零朝向必须被文件层拒绝。"):
		return false
	var unknown_region := snapshot.duplicate(true)
	unknown_region["npc_schedule"]["actors"][str(SEED_KEEPER_ID)]["region_id"] = "unknown"
	return _expect(
		not SaveService._prepare_snapshot(_envelope(unknown_region)).succeeded,
		"未访问区域必须被 NPC 位姿交叉校验拒绝。"
	)


func _envelope(snapshot: Dictionary) -> Dictionary:
	var result := snapshot.duplicate(true)
	result["schema_version"] = SaveService.CURRENT_SCHEMA_VERSION
	result["game_version"] = SaveService.GAME_VERSION
	result["saved_at_utc"] = "2026-08-01T00:00:00Z"
	return result


func _return_seed_keeper(main_save: MainSaveCtrl, roster: NpcRosterCtrl) -> bool:
	var plan := roster.build_condition_change_plan(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		2,
		false
	)
	if not _expect(plan.succeeded, "无法建立种子守回归计划。"):
		return false
	main_save.world_tree_ctrl.facility_comp.level = 2
	return _expect(roster.commit_return_plan(plan.changes["plan"]).succeeded, "无法提交种子守回归计划。")


func _reset_session_state() -> void:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()
	SaveService.clear_active_slot()


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
