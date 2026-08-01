extends Node

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")
const SEED_KEEPER_ID := 20001


func _ready() -> void:
	_reset_session_state()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(main_save.initialize_new_session(46203).succeeded, "服务占用测试无法初始化 Main。"):
		return
	main_save.set_session_visible(true)
	var roster := main.get_node("ServicesRoot/NpcRosterCtrl") as NpcRosterCtrl
	if not _return_seed_keeper(main_save, roster):
		return
	var schedule := main.get_node("ServicesRoot/NpcScheduleCtrl")
	var actor := roster.get_npc_actor(SEED_KEEPER_ID) as NpcActorCtrl
	var clock := GameClockService.get_save_data()
	clock["minute_of_day"] = 960.0
	if not _expect(GameClockService.load_save_data(clock).succeeded, "无法恢复 16:00 测试时钟。"):
		return
	if not _expect(
		(schedule.call("refresh_from_clock", true) as SystemResult).succeeded
		and (actor.nav_ctrl as NpcNavCtrl).is_navigating(),
		"16:00 必须先启动移动以验证 TALK 当帧停止。"
	):
		return
	var interactable := actor.get_node("MainInteractable") as InteractableComp
	var open := interactable.request_interaction(main_save.player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(
		open.succeeded
		and bool(schedule.call("is_service_owned_by", SEED_KEEPER_ID, &"TALK"))
		and not (actor.nav_ctrl as NpcNavCtrl).is_navigating(),
		"移动中打开 TALK 必须取得 owner 并立即停止 NPC。"
	):
		return
	var talk_panel := main.get_node("UiRoot/TalkPanel") as TalkPanelCtrl
	if not _expect(talk_panel.try_close_panel().succeeded, "TALK 面板无法正常关闭。"):
		return
	if not _expect(
		not bool(schedule.call("is_service_owned_by", SEED_KEEPER_ID, &"TALK")),
		"TALK 关闭后必须释放服务 owner。"
	):
		return
	if not _expect(
		(schedule.call("try_acquire_service", SEED_KEEPER_ID, &"TALK") as SystemResult).succeeded,
		"无法直接取得 TALK owner。"
	):
		return
	if not _expect(
		not (schedule.call("try_acquire_service", SEED_KEEPER_ID, &"TRADE") as SystemResult).succeeded,
		"不同 owner 不能抢占。"
	):
		return
	if not _expect(
		(schedule.call("try_transfer_service", SEED_KEEPER_ID, &"TALK", &"TRADE") as SystemResult).succeeded
		and bool(schedule.call("is_service_owned_by", SEED_KEEPER_ID, &"TRADE")),
		"TALK -> TRADE 必须原子转交且没有无 owner 中间态。"
	):
		return
	if not _expect(
		not (schedule.call("release_service", SEED_KEEPER_ID, &"TALK") as SystemResult).succeeded,
		"错误 owner 不能释放服务。"
	):
		return
	if not _expect(
		(schedule.call("try_transfer_service", SEED_KEEPER_ID, &"TRADE", &"TALK") as SystemResult).succeeded
		and (schedule.call("release_service", SEED_KEEPER_ID, &"TALK") as SystemResult).succeeded,
		"TRADE -> TALK 转交及最终释放失败。"
	):
		return

	main.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	print("[WorldTreeTest] WT-046B2 npc service occupancy passed")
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
