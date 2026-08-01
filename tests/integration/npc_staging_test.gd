extends Node

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")
const SEED_KEEPER_ID := 20001
const OWNER := &"quest_seed_keeper_stage"


func _ready() -> void:
	_reset_session_state()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(main_save.initialize_new_session(46204).succeeded, "布场测试无法初始化 Main。"):
		return
	var host := main_save.region_host_ctrl
	if not _expect(
		host.prepare_visited_regions(["back_mountain", "root_surface"]).succeeded
		and host.initialize_navigation_for_restore().succeeded,
		"布场测试无法准备正式区域导航。"
	):
		return
	var roster := main.get_node("ServicesRoot/NpcRosterCtrl") as NpcRosterCtrl
	if not _return_seed_keeper(main_save, roster):
		return
	var schedule := main.get_node("ServicesRoot/NpcScheduleCtrl")
	var actor := roster.get_npc_actor(SEED_KEEPER_ID) as NpcActorCtrl
	var back := host.get_registered_region(&"back_mountain")
	var root := host.get_registered_region(&"root_surface")
	var forage := back.get_spawn(&"forage_clearing")
	var market := root.get_spawn(&"market_stall_01")
	var targets: Array[NpcStagingTarget] = [
		NpcStagingTarget.new(SEED_KEEPER_ID, &"back_mountain", &"forage_clearing"),
	]
	if not _expect(
		(schedule.call("try_apply_staging", OWNER, targets) as SystemResult).succeeded
		and bool(schedule.call("is_staging_owned_by", SEED_KEEPER_ID, OWNER))
		and actor.get_region_ctrl() == back
		and back.region_navigation_ctrl.world_to_cell(actor.global_position)
		== back.region_navigation_ctrl.world_to_cell(forage.global_position),
		"剧情布场必须原子取得 owner 并提交正式 Spawn 位姿。"
	):
		return
	var staged_position := actor.global_position
	if not _expect(
		(schedule.call("try_apply_staging", OWNER, targets) as SystemResult).succeeded
		and actor.global_position == staged_position,
		"同 owner 同目标重复布场必须是成功 no-op。"
	):
		return
	var duplicate_targets: Array[NpcStagingTarget] = [
		NpcStagingTarget.new(SEED_KEEPER_ID, &"back_mountain", &"forage_clearing"),
		NpcStagingTarget.new(SEED_KEEPER_ID, &"root_surface", &"market_stall_01"),
	]
	if not _expect(
		not (schedule.call("try_apply_staging", OWNER, duplicate_targets) as SystemResult).succeeded
		and actor.global_position == staged_position,
		"批次预检失败必须全批无变化。"
	):
		return
	var replacement: Array[NpcStagingTarget] = [
		NpcStagingTarget.new(SEED_KEEPER_ID, &"root_surface", &"market_stall_01"),
	]
	if not _expect(
		(schedule.call("try_apply_staging", OWNER, replacement) as SystemResult).succeeded
		and actor.get_region_ctrl() == root
		and root.region_navigation_ctrl.world_to_cell(actor.global_position)
		== root.region_navigation_ctrl.world_to_cell(market.global_position),
		"同 owner 替换必须原子提交新布局。"
	):
		return
	if not _expect(
		not (schedule.call("try_release_staging", &"wrong_owner") as SystemResult).succeeded,
		"错误 owner 不能释放剧情布场。"
	):
		return
	var release_position := actor.global_position
	if not _expect(
		(schedule.call("try_release_staging", OWNER) as SystemResult).succeeded
		and not bool(schedule.call("is_staging_owned_by", SEED_KEEPER_ID, OWNER))
		and actor.global_position == release_position
		and (actor.nav_ctrl as NpcNavCtrl).is_navigating(),
		"释放布场必须从剧情真实位置恢复最新日程，不能回弹旧位置。"
	):
		return

	main.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	print("[WorldTreeTest] WT-046B2 npc staging passed")
	get_tree().quit(0)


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
