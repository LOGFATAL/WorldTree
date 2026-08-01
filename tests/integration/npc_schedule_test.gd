extends Node

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")
const SEED_KEEPER_ID := 20001


func _ready() -> void:
	if not _test_formal_config_contract():
		return
	if not _test_strict_config_failures():
		return
	if not _test_condition_round_trip():
		return
	if not await _test_clock_selection_and_waiting():
		return
	print("[WorldTreeTest] WT-046B2 npc schedule passed")
	get_tree().quit(0)


func _test_formal_config_contract() -> bool:
	var schedule := ConfigDb.npc.get_schedule(SEED_KEEPER_ID)
	var entries := ConfigDb.npc.get_schedule_entries(&"seed_keeper_normal")
	return _expect(
		schedule != null
		and schedule.plans == ["seed_keeper_normal"]
		and entries.size() == 4
		and entries[0]["region_id"] == &"root_surface"
		and entries[1]["spawn_id"] == &"forage_clearing"
		and entries[2]["spawn_id"] == &"market_stall_01"
		and ConfigDb.npc.get_move_speed() == 80.0
		and ConfigDb.npc.get_current_entry_index(&"seed_keeper_normal", 360.0) == 0
		and ConfigDb.npc.get_current_entry_index(&"seed_keeper_normal", 540.0) == 1
		and ConfigDb.npc.get_current_entry_index(&"seed_keeper_normal", 960.0) == 2
		and ConfigDb.npc.get_current_entry_index(&"seed_keeper_normal", 0.0) == 3,
		"正式 schedule_plan、schedule、时间跨午夜和全局速度合同不一致。"
	)


func _test_strict_config_failures() -> bool:
	var condition := {
		"type": GlobalConfig.CondType.BUILDING_LEVEL,
		"opt": GlobalConfig.CondOpt.GTE,
		"target_id": WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		"target_value": 2,
	}
	var conditional_base := _build_repo([{
		"id": "conditional_base",
		"conds": [condition],
		"entries": [_entry("6:00", "root_surface", "seed_keeper_home")],
	}])
	if not _expect(
		not conditional_base.validate_catalog(ConfigDb.ids, ConfigDb.facility).succeeded,
		"第一 schedule plan 带条件必须被拒绝。"
	):
		return false
	var illegal_time := _build_repo([{
		"id": "illegal_time",
		"conds": [],
		"entries": [_entry("6:0", "root_surface", "seed_keeper_home")],
	}])
	return _expect(
		not illegal_time.validate_catalog(ConfigDb.ids, ConfigDb.facility).succeeded,
		"非法时间和缺少严格 06:00 格式必须被拒绝。"
	)


func _test_condition_round_trip() -> bool:
	var condition := {
		"type": GlobalConfig.CondType.BUILDING_LEVEL,
		"opt": GlobalConfig.CondOpt.GTE,
		"target_id": WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		"target_value": 2,
	}
	var repo := _build_repo([
		{
			"id": "round_trip_base",
			"conds": [],
			"entries": [_entry("6:00", "root_surface", "seed_keeper_home")],
		},
		{
			"id": "round_trip_condition",
			"conds": [condition],
			"entries": [_entry("6:00", "root_surface", "market_stall_01")],
		},
	])
	if not _expect(repo.validate_catalog(ConfigDb.ids, ConfigDb.facility).succeeded, "条件往返测试配置必须合法。"):
		return false
	var original_repo := ConfigDb.npc
	var evaluator := GameConditionCtrl.new()
	var schedule_ctrl := NpcScheduleCtrl.new()
	ConfigDb.npc = repo
	schedule_ctrl.game_condition_ctrl = evaluator
	var key := Vector2i(GlobalConfig.CondType.BUILDING_LEVEL, WorldTreeCtrl.WORLD_TREE_FACILITY_ID)
	var first := schedule_ctrl.call("_build_selection", SEED_KEEPER_ID, {key: 1}) as SystemResult
	var second := schedule_ctrl.call("_build_selection", SEED_KEEPER_ID, {key: 2}) as SystemResult
	var third := schedule_ctrl.call("_build_selection", SEED_KEEPER_ID, {key: 1}) as SystemResult
	ConfigDb.npc = original_repo
	schedule_ctrl.free()
	evaluator.free()
	return _expect(
		first.succeeded
		and second.succeeded
		and third.succeeded
		and first.changes["plan_id"] == &"round_trip_base"
		and second.changes["plan_id"] == &"round_trip_condition"
		and third.changes["plan_id"] == &"round_trip_base",
		"日程条件必须支持 false -> true -> false 往返选择。"
	)


func _test_clock_selection_and_waiting() -> bool:
	_reset_session_state()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(main_save.initialize_new_session(46201).succeeded, "日程测试无法初始化 Main。"):
		return false
	main_save.set_session_visible(true)
	var roster := main.get_node("ServicesRoot/NpcRosterCtrl") as NpcRosterCtrl
	if not _return_seed_keeper(main_save, roster):
		return false
	var schedule := main.get_node("ServicesRoot/NpcScheduleCtrl")
	if not _expect(
		schedule.call("get_current_plan_id", SEED_KEEPER_ID) == &"seed_keeper_normal"
		and schedule.call("get_current_entry_index", SEED_KEEPER_ID) == 0,
		"06:00 必须选择基础计划第一条。"
	):
		return false
	if not _set_clock_minutes(540.0):
		return false
	var refresh := schedule.call("refresh_from_clock", true) as SystemResult
	if not _expect(
		refresh.succeeded
		and schedule.call("get_current_entry_index", SEED_KEEPER_ID) == 1
		and schedule.call("get_wait_reason", SEED_KEEPER_ID) == &"TARGET_REGION_UNREGISTERED",
		"09:00 目标区域未注册时必须静默等待且不加载区域。"
	):
		return false
	if not _set_clock_minutes(960.0):
		return false
	if not _expect(
		(schedule.call("refresh_from_clock", true) as SystemResult).succeeded
		and schedule.call("get_current_entry_index", SEED_KEEPER_ID) == 2,
		"16:00 必须稳定选择市集条目。"
	):
		return false
	main.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	return true


func _build_repo(plan_rows: Array) -> NpcConfigRepo:
	var plan_ids: Array[String] = []
	for raw_plan: Variant in plan_rows:
		plan_ids.append(String((raw_plan as Dictionary)["id"]))
	return NpcConfigRepo.new(
		ConfigDb._tables.TbNpcInfo,
		ConfigDb._tables.TbDialog,
		ConfigDb._tables.TbNpcUnlock,
		GlobalConfig.NpcTbSchedule.new([{"id": SEED_KEEPER_ID, "plans": plan_ids}]),
		GlobalConfig.NpcTbSchedulePlan.new(plan_rows),
		GlobalConfig.NpcTbNpcSetting.new([{"id": "default", "move_speed": 80.0}])
	)


func _entry(time: String, region_id: String, spawn_id: String) -> Dictionary:
	return {"time": time, "region_id": region_id, "spawn_id": spawn_id}


func _set_clock_minutes(minutes: float) -> bool:
	var data := GameClockService.get_save_data()
	data["minute_of_day"] = minutes
	var result := GameClockService.load_save_data(data)
	return _expect(result.succeeded, "测试时钟无法恢复到 %s。" % minutes)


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
