extends Node

# NightService 世界树注册、夜晚升级编排和日期推进的集成测试。

# 不执行旅行事务的测试区域宿主：只为 NightService 夹具提供正式区域目录合同。
class EmptyRegionHost extends RegionHostCtrl:
	# 测试夹具不装配正式旅行依赖，因此跳过父类启动流程。
	# 形参：无。
	func _ready() -> void:
		pass

	# 判断世界解锁配置引用的区域是否属于正式目录。
	# region_id：需要验证的区域稳定 ID。
	func has_region_definition(region_id: StringName) -> bool:
		return region_id in [&"root_surface", &"world_tree_middle", &"back_mountain"]

	# 测试夹具没有已注册区域效果。
	# 形参：无。
	func get_registered_regions() -> Array[RegionCtrl]:
		return []

# 跳过正式 RegionCtrl 装配，只保留 FacilityRegistry 所需的区域身份。
class TestRegion extends RegionCtrl:
	func _ready() -> void:
		pass


# 记录显式初始化次数，并通过正式 GameConditionCtrl 验证设施必须先登记。
class TestWorldUnlock extends WorldUnlockCtrl:
	var initialize_calls: int = 0

	func initialize_region(initial_region: RegionCtrl) -> SystemResult:
		initialize_calls += 1
		if initial_region != region_host_ctrl.initial_region:
			return SystemResult.failure("测试初始区域身份不一致。")
		var condition := GlobalConfig.Condition.new({
			"type": GlobalConfig.CondType.BUILDING_LEVEL,
			"opt": GlobalConfig.CondOpt.GTE,
			"target_id": WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
			"target_value": 1,
		})
		var evaluation := game_condition_ctrl.evaluate(condition)
		if not evaluation.succeeded:
			return evaluation
		return SystemResult.success("测试世界解锁已经初始化。")


class TestNpcRoster extends Node:
	var _next_plan_id := 1

	func _ready() -> void:
		assert(NightService.register_npc_roster(self))

	func _exit_tree() -> void:
		NightService.unregister_npc_roster(self)

	func build_condition_change_plan(
		_condition_type: int,
		_target_id: int,
		_prospective_value: int,
		_emit_feedback: bool
	) -> SystemResult:
		var plan := {"plan_id": _next_plan_id}
		_next_plan_id += 1
		return SystemResult.success("", {"plan": plan})

	func commit_return_plan(_plan: Dictionary) -> SystemResult:
		return SystemResult.success("", {"feedback_messages": [], "returned_npc_ids": []})

	func cancel_return_plan(_plan: Dictionary) -> void:
		pass


class TestNpcSchedule extends Node:
	var _next_plan_id := 1

	func _ready() -> void:
		assert(NightService.register_npc_schedule(self))

	func _exit_tree() -> void:
		NightService.unregister_npc_schedule(self)

	func build_condition_change_plan(
		_condition_type: int,
		_target_id: int,
		_prospective_value: int
	) -> SystemResult:
		var plan := {"plan_id": _next_plan_id}
		_next_plan_id += 1
		return SystemResult.success("", {"plan": plan})

	func commit_condition_change_plan(_plan: Dictionary) -> SystemResult:
		return SystemResult.success()

	func cancel_condition_change_plan(_plan: Dictionary) -> void:
		pass


# 为测试设施生成唯一的运行时实例 ID。
var _fixture_index: int = 0

# 记录 night_started 信号发出的当前天数。
var _started_days: Array[int] = []

# 记录 night_completed 信号发出的结算摘要。
var _completed_summaries: Array[Dictionary] = []


# 依次验证无升级夜晚、待升级夜晚、重复结算、注销和重复注册。形参：无。
func _ready() -> void:
	GameClockService.reset_clock()
	var weather := WeatherCtrl.new()
	add_child(weather)
	assert(weather.initialize_new_game(7319).succeeded, "NightServiceTest：天气初始化失败。")
	assert(NightService.register_weather_ctrl(weather), "NightServiceTest：天气注册失败。")
	FeedbackService.clear_message()
	NightService.night_started.connect(_on_night_started)
	NightService.night_completed.connect(_on_night_completed)

	var fixture := _make_fixture(false)
	if not _test_registration(fixture):
		return
	if not _test_night_without_pending_upgrade(fixture):
		return
	if not _test_pending_upgrade_completes_once(fixture):
		return
	if not _test_world_tree_unregisters(fixture):
		return
	if not _test_world_unlock_first_remains_pending():
		return
	if not _test_missing_storage_preflight_is_atomic():
		return
	if not _test_incompatible_storage_preflight_is_atomic():
		return
	if not _test_duplicate_registration_is_rejected():
		return

	print("[WorldTreeTest] night service passed")
	get_tree().quit(0)


# 验证正式世界树已注册且关键依赖装配有效。
# fixture：当前测试使用的世界树节点集合。
func _test_registration(fixture: Dictionary) -> bool:
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var world_unlock := fixture.world_unlock as TestWorldUnlock
	var registry := fixture.registry as FacilityRegistryCtrl
	var initial_region := fixture.initial_region as RegionCtrl
	if not _expect(
		NightService.has_world_tree()
		and NightService.has_world_unlock()
		and NightService.validate_world_tree_registration()
		and not NightService.validate_world_unlock_registration()
		and world_unlock.initialize_calls == 0,
		"两个所有者注册后必须保持 pending，不能抢跑世界解锁初始化。"
	):
		return false

	var early_initialization := NightService.initialize_world_unlock(initial_region)
	if not _expect(
		not early_initialization.succeeded
		and world_unlock.initialize_calls == 1
		and not NightService.validate_world_unlock_registration()
		and world_unlock.get_active_unlock_ids().is_empty(),
		"设施登记前的显式初始化必须失败并保持 pending 与空 active IDs。"
	):
		return false
	if not _expect(registry.register_region(initial_region).succeeded, "初始区域设施应该能够显式登记。"):
		return false
	var initialization := NightService.initialize_world_unlock(initial_region)
	if not _expect(
		initialization.succeeded
		and world_unlock.initialize_calls == 2
		and NightService.validate_world_unlock_registration(),
		"设施登记后世界解锁初始化应该成功。"
	):
		return false
	var repeated := NightService.initialize_world_unlock(initial_region)
	return _expect(
		repeated.succeeded
		and world_unlock.initialize_calls == 2
		and InteractionService._dispatcher.has_handler(GlobalConfig.InteractAct.SLEEP)
		and ctrl.get_current_level() == 1,
		"世界解锁重复初始化必须幂等，且不能重复执行领域初始化。"
	)

# 验证没有 pending 升级时只推进一天且世界树等级不变。
# fixture：当前测试使用的世界树节点集合。
func _test_night_without_pending_upgrade(fixture: Dictionary) -> bool:
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var result := NightService.resolve_night()
	if not _expect(result.succeeded, "没有 pending 升级时夜晚结算应该成功。"):
		return false
	if not _expect(GameClockService.get_day() == 2 and ctrl.get_current_level() == 1, "普通夜晚应该推进一天且不改变世界树等级。"):
		return false
	if not _expect(_started_days == [1], "第一次 night_started 应该携带第 1 天。"):
		return false
	return _expect_summary(_completed_summaries[0], 1, 2, 1, 1, false, "第 2 天清晨：一夜平静过去。")


# 验证 pending 升级在夜晚完成一次，扩容保留淡水且后续夜晚不重复升级。
# fixture：当前测试使用的世界树节点集合。
func _test_pending_upgrade_completes_once(fixture: Dictionary) -> bool:
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var player_items := fixture.player_items as ItemContainerComp
	var water := fixture.water as ItemContainerComp
	var level_two_slot := ConfigDb.facility.get_storage_slot(WorldTreeCtrl.WORLD_TREE_FACILITY_ID, 2, &"water", 0)
	assert(level_two_slot != null, "NightServiceTest：缺少世界树 Lv2 water 配置。")
	var level_two_capacity := level_two_slot.max_stack
	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 20)

	var submitted := ctrl.try_submit_upgrade(player_items)
	if not _expect(submitted.succeeded and water.get_amount(1001) == 10, "提交升级后应该立即扣除 10 份淡水。"):
		return false
	if not _expect(player_items.get_amount(1003) == 1, "提交升级不能扣除无关的生命芽。"):
		return false

	var upgrade_night := NightService.resolve_night()
	if not _expect(upgrade_night.succeeded, "带有 pending 升级的夜晚结算应该成功。"):
		return false
	if not _expect(GameClockService.get_day() == 3 and ctrl.get_current_level() == 2, "夜晚应该完成二级升级并推进到第 3 天。"):
		return false
	if not _expect(not ctrl.has_pending_upgrade() and water.get_amount(1001) == 10, "升级完成后应该清空 pending 并保留剩余淡水。"):
		return false
	var capacity_applied := water.try_add_item(1001, level_two_capacity - 10)
	capacity_applied = capacity_applied and not water.try_add_item(1001, 1)
	if not _expect(capacity_applied, "升级后的世界树水槽容量应该与配置一致。"):
		return false
	var unlocked_ids := _get_expected_unlock_ids(2)
	var displayed_messages := _get_expected_displayed_messages(unlocked_ids)
	var upgrade_feedback := _build_expected_upgrade_feedback(3, 2, displayed_messages)
	if not _expect_summary(
		_completed_summaries[1],
		2,
		3,
		1,
		2,
		true,
		upgrade_feedback,
		unlocked_ids,
		displayed_messages
	):
		return false

	var following_night := NightService.resolve_night()
	if not _expect(following_night.succeeded, "升级后的下一夜仍应正常结算。"):
		return false
	if not _expect(GameClockService.get_day() == 4 and ctrl.get_current_level() == 2, "第二次夜晚不能重复升级。"):
		return false
	if not _expect(water.get_amount(1001) == level_two_capacity, "第二次夜晚不能改变世界树淡水。"):
		return false
	if not _expect(_started_days == [1, 2, 3], "night_started 的三次天数参数错误。"):
		return false
	return _expect_summary(_completed_summaries[2], 3, 4, 2, 2, false, "第 4 天清晨：一夜平静过去。")


# 验证世界树离开场景树后会从 NightService 注销。
# fixture：需要释放的世界树节点集合。
func _test_world_tree_unregisters(fixture: Dictionary) -> bool:
	var root := fixture.root as Node
	root.free()
	return _expect(not NightService.has_world_tree(), "世界树释放后没有从 NightService 注销。")


# 验证 WorldUnlock 先于 WorldTree 注册时同样保持 pending，直到设施显式登记。
# 形参：无。
func _test_world_unlock_first_remains_pending() -> bool:
	var fixture := _make_fixture(false, true)
	var world_unlock := fixture.world_unlock as TestWorldUnlock
	if not _expect(
		NightService.has_world_tree()
		and NightService.has_world_unlock()
		and not NightService.validate_world_unlock_registration()
		and world_unlock.initialize_calls == 0,
		"WorldUnlock 先注册时也不能在设施登记前求值条件。"
	):
		return false
	if not _initialize_fixture(fixture):
		return false
	var root := fixture.root as Node
	root.free()
	return true


# 验证目标等级缺少 storage 时不会推进日期、覆盖反馈或发出夜晚信号。形参：无。
func _test_missing_storage_preflight_is_atomic() -> bool:
	var fixture := _make_fixture()
	var facility := fixture.facility as FacilityComp
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var water := fixture.water as ItemContainerComp
	var level_two_slots := ConfigDb.facility.get_storage_slots(10000, 2, &"water")
	water.reconfigure_slots(level_two_slots)
	facility.level = 2
	ctrl.pending_upgrade_level = 3

	var previous_day := GameClockService.get_day()
	var previous_started_count := _started_days.size()
	var previous_completed_count := _completed_summaries.size()
	FeedbackService.set_message("预检失败前的反馈")

	var result := NightService.resolve_night()
	if not _expect(not result.succeeded, "目标等级缺少 storage 时夜晚结算必须失败。"):
		return false
	if not _expect(GameClockService.get_day() == previous_day, "storage 缺失时不能推进日期。"):
		return false
	if not _expect(facility.level == 2 and ctrl.pending_upgrade_level == 3, "storage 缺失时不能修改世界树等级或 pending。"):
		return false
	if not _expect(FeedbackService.get_latest_message() == "预检失败前的反馈", "storage 缺失时不能覆盖已有反馈。"):
		return false
	var signal_counts_unchanged := (
		_started_days.size() == previous_started_count
		and _completed_summaries.size() == previous_completed_count
	)
	if not _expect(signal_counts_unchanged, "storage 缺失时不能发出夜晚信号。"):
		return false

	var root := fixture.root as Node
	root.free()
	return true


# 验证现有淡水无法适配目标容量时不会丢水或部分推进夜晚。形参：无。
func _test_incompatible_storage_preflight_is_atomic() -> bool:
	var fixture := _make_fixture()
	var facility := fixture.facility as FacilityComp
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var water := fixture.water as ItemContainerComp
	var target_slot := ConfigDb.facility.get_storage_slot(WorldTreeCtrl.WORLD_TREE_FACILITY_ID, 2, &"water", 0)
	assert(target_slot != null, "NightServiceTest：缺少世界树目标等级 water 配置。")
	var incompatible_amount := target_slot.max_stack + 1
	var oversized_slot := GlobalConfig.StorageSlotInfo.new({
		"slot_id": 0,
		"max_stack": incompatible_amount,
		"item_ids": [1001],
		"item_types": [],
	})
	var oversized_slots: Array[GlobalConfig.StorageSlotInfo] = [oversized_slot]
	water.reconfigure_slots(oversized_slots)
	water.try_add_item(1001, incompatible_amount)
	ctrl.pending_upgrade_level = 2

	var previous_day := GameClockService.get_day()
	var previous_started_count := _started_days.size()
	var previous_completed_count := _completed_summaries.size()
	FeedbackService.set_message("容量预检失败前的反馈")

	var result := NightService.resolve_night()
	if not _expect(not result.succeeded, "现有淡水无法适配目标容量时夜晚结算必须失败。"):
		return false
	if not _expect(GameClockService.get_day() == previous_day, "容量预检失败时不能推进日期。"):
		return false
	if not _expect(facility.level == 1 and ctrl.pending_upgrade_level == 2, "容量预检失败时不能修改世界树等级或 pending。"):
		return false
	if not _expect(water.get_amount(1001) == incompatible_amount, "容量预检失败时不能截断或丢失淡水。"):
		return false
	if not _expect(FeedbackService.get_latest_message() == "容量预检失败前的反馈", "容量预检失败时不能覆盖已有反馈。"):
		return false
	var signal_counts_unchanged := (
		_started_days.size() == previous_started_count
		and _completed_summaries.size() == previous_completed_count
	)
	if not _expect(signal_counts_unchanged, "容量预检失败时不能发出夜晚信号。"):
		return false

	var root := fixture.root as Node
	root.free()
	return true


# 验证已注册世界树时第二次注册会被拒绝；本项放在最后，避免检测标记污染其他用例。形参：无。
func _test_duplicate_registration_is_rejected() -> bool:
	var fixture := _make_fixture()
	var duplicate_ctrl := WorldTreeCtrl.new()
	var registered := NightService.register_world_tree(duplicate_ctrl)
	duplicate_ctrl.free()

	if not _expect(not registered and not NightService.validate_world_tree_registration(), "NightService 没有拒绝第二个世界树注册。"):
		return false

	var root := fixture.root as Node
	root.free()
	return true


# 创建一套使用正式配置的世界树控制器、中央水槽和玩家背包。形参：无。
func _make_fixture(initialize_unlock: bool = true, world_unlock_first: bool = false) -> Dictionary:
	_fixture_index += 1
	var root := Node.new()
	root.name = "NightServiceFixture%d" % _fixture_index

	var registry := FacilityRegistryCtrl.new()
	registry.name = "FacilityRegistryCtrl"
	root.add_child(registry)
	var game_condition := GameConditionCtrl.new()
	game_condition.name = "GameConditionCtrl"
	game_condition.facility_registry_ctrl = registry
	root.add_child(game_condition)
	var npc_roster := TestNpcRoster.new()
	npc_roster.name = "NpcRosterCtrl"
	root.add_child(npc_roster)
	var npc_schedule := TestNpcSchedule.new()
	npc_schedule.name = "NpcScheduleCtrl"
	root.add_child(npc_schedule)

	var region_host := EmptyRegionHost.new()
	region_host.name = "RegionHost"
	var initial_region := TestRegion.new()
	initial_region.name = "InitialRegion"
	initial_region.region_id = &"root_surface"
	region_host.initial_region = initial_region
	region_host.add_child(initial_region)

	var world_unlock := TestWorldUnlock.new()
	world_unlock.name = "WorldUnlockCtrl"
	world_unlock.region_host_ctrl = region_host
	world_unlock.game_condition_ctrl = game_condition
	if world_unlock_first:
		root.add_child(world_unlock)
	root.add_child(region_host)
	if not world_unlock_first:
		root.add_child(world_unlock)

	var facility := FacilityComp.new()
	facility.name = "FacilityComp"
	facility.facility_id = WorldTreeCtrl.WORLD_TREE_FACILITY_ID
	facility.level = 1
	facility.instance_id = StringName("night_service_test_%04d" % _fixture_index)
	initial_region.add_child(facility)

	var water := ItemContainerComp.new()
	water.name = "WaterContainer"
	initial_region.add_child(water)
	var input := ItemContainerComp.new()
	input.name = "InputContainer"
	initial_region.add_child(input)

	var binder := FacilityStorageBinder.new()
	binder.name = "WaterStorageBinder"
	binder.facility_comp = facility
	binder.storage_key = &"water"
	binder.container = water
	initial_region.add_child(binder)
	var input_binder := FacilityStorageBinder.new()
	input_binder.name = "InputStorageBinder"
	input_binder.facility_comp = facility
	input_binder.storage_key = &"input"
	input_binder.container = input
	initial_region.add_child(input_binder)

	var processing := ProcessingComp.new()
	processing.name = "ProcessingComp"
	processing.facility_comp = facility
	processing.input_container = input
	processing.output_container = water
	initial_region.add_child(processing)

	var ctrl := WorldTreeCtrl.new()
	ctrl.name = "WorldTreeCtrl"
	ctrl.facility_comp = facility
	ctrl.water_container = water
	ctrl.input_container = input
	ctrl.water_storage_binder = binder
	ctrl.input_storage_binder = input_binder
	ctrl.processing_comp = processing
	initial_region.add_child(ctrl)

	var player_items := ItemContainerComp.new()
	player_items.name = "PlayerItems"
	player_items.initial_slot_count = 12
	root.add_child(player_items)

	var actor := Node.new()
	actor.name = "SleepActor"
	root.add_child(actor)
	var target := Node.new()
	target.name = "SleepTarget"
	root.add_child(target)

	var sleep_ctx := InteractionCtx.new(
		actor,
		target,
		null,
		facility,
		facility.get_interaction_object_id(),
		facility.get_interaction_instance_id(),
		&"main",
		GlobalConfig.InteractCmd.PRIMARY
	)
	sleep_ctx.set_action(GlobalConfig.InteractAct.SLEEP)

	add_child(root)
	var fixture := {
		"root": root,
		"registry": registry,
		"game_condition": game_condition,
		"initial_region": initial_region,
		"facility": facility,
		"water": water,
		"ctrl": ctrl,
		"world_unlock": world_unlock,
		"player_items": player_items,
		"sleep_ctx": sleep_ctx,
	}
	if initialize_unlock:
		assert(_initialize_fixture(fixture), "NightServiceTest：世界解锁夹具初始化失败。")
	return fixture


# 按 v1.2 顺序登记设施并显式完成世界解锁初始化。
# fixture：_make_fixture() 构造的 pending 夹具。
func _initialize_fixture(fixture: Dictionary) -> bool:
	var registry := fixture.registry as FacilityRegistryCtrl
	var initial_region := fixture.initial_region as RegionCtrl
	if not _expect(registry.register_region(initial_region).succeeded, "NightService 夹具区域设施登记失败。"):
		return false
	return _expect(
		NightService.initialize_world_unlock(initial_region).succeeded,
		"NightService 夹具世界解锁显式初始化失败。"
	)

# 验证一条夜晚完成摘要的全部稳定字段。
# summary：NightService 发出的摘要。
# previous_day：预期结算前天数。
# current_day：预期结算后天数。
# upgrade_completed：本夜是否预期完成升级。
# previous_level：结算前的预期世界树等级。
# current_level：结算后的预期世界树等级。
# feedback_message：预期写入并随摘要发出的清晨反馈。
# newly_unlocked_ids：本夜预期首次解锁的全部稳定 ID。
# displayed_messages：本夜预期实际显示的解锁摘要。
func _expect_summary(
	summary: Dictionary,
	previous_day: int,
	current_day: int,
	previous_level: int,
	current_level: int,
	upgrade_completed: bool,
	feedback_message: String,
	newly_unlocked_ids: Array[StringName] = [],
	displayed_messages: Array[String] = []
) -> bool:
	var world_tree: Dictionary = summary.get("world_tree", {})
	return _expect(
		summary.get("previous_day", 0) == previous_day
		and summary.get("current_day", 0) == current_day
		and world_tree.get("previous_level", 0) == previous_level
		and world_tree.get("current_level", 0) == current_level
		and world_tree.get("upgrade_completed", false) == upgrade_completed
		and summary.get("newly_unlocked_ids", []) == newly_unlocked_ids
		and summary.get("displayed_messages", []) == displayed_messages
		and summary.get("feedback_message", "") == feedback_message
		and FeedbackService.get_latest_message() == feedback_message,
		"NightService 发出的夜晚摘要字段错误。"
	)


# 返回指定世界树等级下应该首次满足的正式世界解锁 ID。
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


# 按正式优先级取得最多三条预期显示摘要。
# unlock_ids：本夜首次解锁的稳定 ID。
func _get_expected_displayed_messages(unlock_ids: Array[StringName]) -> Array[String]:
	var sorted_ids: Array[StringName] = []
	sorted_ids.assign(unlock_ids)
	sorted_ids.sort_custom(Callable(self, "_summary_id_precedes"))

	var result: Array[String] = []
	for unlock_id: StringName in sorted_ids:
		var message := ConfigDb.world.get_info(unlock_id).summary_text
		if not message.is_empty():
			result.append(message)
		if result.size() >= 3:
			break
	return result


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


# 构造带世界解锁列表的预期升级清晨反馈。
# day：日期推进后的天数。
# level：升级完成后的世界树等级。
# displayed_messages：预期显示的解锁摘要。
func _build_expected_upgrade_feedback(day: int, level: int, displayed_messages: Array[String]) -> String:
	var lines := PackedStringArray(["第 %d 天清晨：世界树成长至 Lv%d。" % [day, level]])
	for message: String in displayed_messages:
		lines.append("- %s" % message)
	return "\n".join(lines)


# 记录夜晚开始信号。
# day：正在结束的当前天数。
func _on_night_started(day: int) -> void:
	_started_days.append(day)


# 记录夜晚完成信号。
# summary：本次夜晚结算摘要。
func _on_night_completed(summary: Dictionary) -> void:
	_completed_summaries.append(summary.duplicate(true))


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
