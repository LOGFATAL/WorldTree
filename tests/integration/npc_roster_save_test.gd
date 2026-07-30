extends Node

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")
const TEST_SAVE_ROOT: String = "user://tests/wt046b1_npc_roster"
const SEED_KEEPER_ID: int = 20001


func _ready() -> void:
	SaveService._save_root_path = TEST_SAVE_ROOT
	_reset_session_state()
	SaveService.clear_slot(1)
	SaveService.activate_slot(1, false)
	var source := MAIN_SCENE.instantiate()
	add_child(source)
	var source_save := source.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(source_save.initialize_new_session(46002).succeeded, "NPC 存档测试无法初始化源 Main。"):
		return
	source_save.set_session_visible(true)
	if not _return_seed_keeper(source_save):
		return
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "NPC 名册应该能够进入完整玩法快照。"):
		return
	var snapshot := (snapshot_result.changes["snapshot"] as Dictionary).duplicate(true)
	if not _expect(snapshot["npcs"] == {"returned_npc_ids": [SEED_KEEPER_ID]}, "快照只能保存已回归 NPC ID。"):
		return
	source.queue_free()
	await get_tree().process_frame

	_reset_session_state()
	FeedbackService.reset_session_state()
	var restored := MAIN_SCENE.instantiate()
	add_child(restored)
	var restored_save := restored.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var session := snapshot["session"] as Dictionary
	if not _expect(
		restored_save.region_host_ctrl.prepare_visited_regions(session["visited_region_ids"]).succeeded,
		"读档前应该能够准备已访问区域。"
	):
		return
	if not _expect(
		restored_save.region_host_ctrl.prepare_resource_restore(int(session["world_seed"])).succeeded,
		"读档前应该能够准备资源恢复。"
	):
		return
	var validation := restored_save.can_restore_snapshot(snapshot)
	if not _expect(validation.succeeded, "合法 NPC 名册快照应该通过预检：%s" % validation.message):
		return
	if not _expect(restored_save.restore_snapshot(snapshot).succeeded, "合法 NPC 名册快照应该静默恢复。"):
		return
	var roster := restored.get_node("ServicesRoot/NpcRosterCtrl")
	if not _expect(
		roster.call("get_returned_npc_ids") == [SEED_KEEPER_ID]
		and roster.call("get_npc_actor", SEED_KEEPER_ID) != null,
		"读档后必须恢复一份永久名册和一个实例。"
	):
		return
	if not _expect(FeedbackService.get_latest_message().is_empty(), "读档恢复不能重复显示 NPC 到达反馈。"):
		return
	if not _test_strict_invalid_rosters(roster):
		return

	restored.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	SaveService.clear_slot(1)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-046B1 npc roster save passed")
	get_tree().quit(0)


func _return_seed_keeper(main_save: MainSaveCtrl) -> bool:
	var roster := main_save.get_node("../NpcRosterCtrl")
	var plan: SystemResult = roster.call(
		"build_condition_change_plan",
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		2,
		false
	)
	if not _expect(plan.succeeded, "NPC 存档测试无法建立回归计划。"):
		return false
	main_save.world_tree_ctrl.facility_comp.level = 2
	var commit: SystemResult = roster.call("commit_return_plan", plan.changes["plan"] as Dictionary)
	return _expect(commit.succeeded, "NPC 存档测试无法提交回归计划。")


func _test_strict_invalid_rosters(roster: Node) -> bool:
	for invalid: Dictionary in [
		{"returned_npc_ids": [SEED_KEEPER_ID, SEED_KEEPER_ID]},
		{"returned_npc_ids": [20002]},
		{"returned_npc_ids": [20000]},
		{"returned_npc_ids": [10000]},
	]:
		var result: SystemResult = roster.call("build_restore_plan", invalid)
		if not _expect(not result.succeeded, "非法 NPC 名册必须被严格拒绝：%s" % invalid):
			return false
	return true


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
