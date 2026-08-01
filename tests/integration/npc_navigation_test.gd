extends Node

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")
const SEED_KEEPER_ID := 20001


func _ready() -> void:
	if not await _test_formal_chain_and_motion():
		return
	print("[WorldTreeTest] WT-046B2 npc navigation passed")
	get_tree().quit(0)


func _test_formal_chain_and_motion() -> bool:
	_reset_session_state()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(main_save.initialize_new_session(46202).succeeded, "导航测试无法初始化 Main。"):
		return false
	var host := main_save.region_host_ctrl
	if not _expect(
		host.prepare_visited_regions(["back_mountain", "root_surface"]).succeeded,
		"导航测试无法准备两个正式区域。"
	):
		return false
	if not _expect(host.initialize_navigation_for_restore().succeeded, "两个正式区域导航无法初始化。"):
		return false
	if not _expect(host.validate_navigation_contracts().succeeded, "正式 Marker 或 TravelPoint 不可走。"):
		return false
	var roster := main.get_node("ServicesRoot/NpcRosterCtrl") as NpcRosterCtrl
	if not _return_seed_keeper(main_save, roster):
		return false
	var actor := roster.get_npc_actor(SEED_KEEPER_ID) as NpcActorCtrl
	var root := host.get_registered_region(&"root_surface")
	var back := host.get_registered_region(&"back_mountain")
	var forward := host.get_region_route(&"root_surface", &"back_mountain")
	var reverse := host.get_region_route(&"back_mountain", &"root_surface")
	if not _expect(
		forward.size() == 1
		and reverse.size() == 1
		and forward[0].allow_region_actors
		and reverse[0].allow_region_actors,
		"正式双向 RegionActor Travel 链必须可用。"
	):
		return false
	if not _path_succeeds(actor, root, &"seed_keeper_home", forward[0].region_actor_travel_point):
		return false
	if not _path_succeeds(actor, back, &"from_root_surface", back.get_spawn(&"forage_clearing")):
		return false
	if not _path_succeeds(actor, back, &"forage_clearing", reverse[0].region_actor_travel_point):
		return false
	if not _path_succeeds(actor, root, &"from_back_mountain", root.get_spawn(&"market_stall_01")):
		return false
	if not _path_succeeds(actor, root, &"market_stall_01", root.get_spawn(&"seed_keeper_home")):
		return false

	var home := root.get_spawn(&"seed_keeper_home")
	var market := root.get_spawn(&"market_stall_01")
	if not _expect(_place_actor(actor, root, home).succeeded, "无法把 NPC 放回家中测试点。"):
		return false
	root.set_region_active(false)
	var inactive_start := actor.global_position
	if not _expect(
		(actor.nav_ctrl as NpcNavCtrl).try_navigate_to(market).succeeded,
		"inactive NPC 无法建立正式 A* 路径。"
	):
		return false
	var inactive_step := (actor.nav_ctrl as NpcNavCtrl).advance_inactive_step(0.5)
	if not _expect(inactive_step.succeeded, "inactive 固定步失败：%s" % inactive_step.message):
		return false
	if not _expect(actor.global_position != inactive_start, "inactive 固定步必须推进真实位姿。"):
		return false
	(actor.nav_ctrl as NpcNavCtrl).cancel_navigation(&"TEST_RESET")
	if not _expect(_place_actor(actor, root, home).succeeded, "无法重置 active 导航起点。"):
		return false
	root.set_region_active(true)
	var active_start := actor.global_position
	if not _expect(
		(actor.nav_ctrl as NpcNavCtrl).try_navigate_to(market).succeeded,
		"active NPC 无法建立正式 A* 路径。"
	):
		return false
	for _index: int in 6:
		await get_tree().physics_frame
	if not _expect(actor.global_position != active_start, "active NPC 必须通过 move_and_slide 提交真实移动。"):
		return false

	main.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	return true


func _path_succeeds(actor: NpcActorCtrl, region: RegionCtrl, start_id: StringName, target: Node2D) -> bool:
	var start := region.get_spawn(start_id)
	if not _expect(is_instance_valid(start) and is_instance_valid(target), "完整日程链缺少正式 Marker。"):
		return false
	if not _expect(_place_actor(actor, region, start).succeeded, "无法提交链路测试起点：%s。" % start_id):
		return false
	var path := region.region_navigation_ctrl.build_path(actor, target)
	return _expect(path.succeeded, "正式日程链不可达：%s -> %s。" % [start_id, target.name])


func _place_actor(actor: NpcActorCtrl, region: RegionCtrl, marker: Marker2D) -> SystemResult:
	return actor.commit_controlled_pose(
		region,
		marker.global_position,
		Vector2.RIGHT.rotated(marker.global_rotation).normalized()
	)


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
