extends Node

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")
const SEED_KEEPER_ID: int = 20001


func _ready() -> void:
	_reset_session_state()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(main_save.initialize_new_session(46001).succeeded, "NPC 名册测试无法初始化正式 Main。"):
		return
	var roster := main.get_node("ServicesRoot/NpcRosterCtrl")
	var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var region := region_host.get_registered_region(&"root_surface")
	if not _expect(not roster.call("is_returned", SEED_KEEPER_ID), "条件未满足时种子守不能进入名册。"):
		return
	if not _expect(roster.call("get_npc_actor", SEED_KEEPER_ID) == null, "条件未满足时种子守不能存在。"):
		return

	var below_plan: SystemResult = roster.call(
		"build_condition_change_plan",
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		1,
		false
	)
	if not _expect(below_plan.succeeded, "未满足条件的预检应该是成功 no-op。"):
		return
	var below_commit: SystemResult = roster.call("commit_return_plan", below_plan.changes["plan"] as Dictionary)
	if not _expect(below_commit.succeeded and not roster.call("is_returned", SEED_KEEPER_ID), "no-op 不能写入名册。"):
		return

	var return_plan: SystemResult = roster.call(
		"build_condition_change_plan",
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		2,
		true
	)
	if not _expect(return_plan.succeeded, "种子守回归预检应该成功。"):
		return
	var world_tree := main_save.world_tree_ctrl
	world_tree.facility_comp.level = 2
	var commit: SystemResult = roster.call("commit_return_plan", return_plan.changes["plan"] as Dictionary)
	if not _expect(commit.succeeded, "正式设施等级提交后种子守应该能够回归。"):
		return
	if not _expect(
		commit.changes["feedback_messages"] == [ConfigDb.npc.get_unlock(SEED_KEEPER_ID).feedback],
		"实时回归提交必须交付一次配置反馈。"
	):
		return
	var actor := roster.call("get_npc_actor", SEED_KEEPER_ID) as RegionActorCtrl
	var marker := region.get_spawn(&"seed_keeper_home")
	if not _expect(
		roster.call("get_returned_npc_ids") == [SEED_KEEPER_ID]
		and actor != null
		and actor.get_parent() == region.actors
		and actor.global_position == marker.global_position,
		"回归必须建立一份名册记录和一个到达点实例。"
	):
		return

	var repeat_reconcile: SystemResult = roster.call("reconcile_from_conditions", false)
	var repeat_sync: SystemResult = roster.call("sync_region", region)
	if not _expect(repeat_reconcile.succeeded and repeat_sync.succeeded, "重复 reconcile 和区域同步应该成功。"):
		return
	if not _expect(_count_seed_keepers(region) == 1, "重复同步不能生成第二个种子守。"):
		return
	region.set_region_active(false)
	if not _expect(not actor.is_high_fidelity_active() and not actor.visible, "非活动区域必须停用动态 NPC。"):
		return
	region.set_region_active(true)
	if not _expect(actor.is_high_fidelity_active() and actor.visible, "区域恢复时必须恢复动态 NPC。"):
		return

	main.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	print("[WorldTreeTest] WT-046B1 npc roster ctrl passed")
	get_tree().quit(0)


func _count_seed_keepers(region: RegionCtrl) -> int:
	var count := 0
	for child: Node in region.actors.get_children():
		if child is RegionActorCtrl and child.name == "SeedKeeper":
			count += 1
	return count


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
