extends Node

# NightService 世界树注册、夜晚升级编排和日期推进的集成测试。

# 为测试设施生成唯一的运行时实例 ID。
var _fixture_index: int = 0

# 记录 night_started 信号发出的当前天数。
var _started_days: Array[int] = []

# 记录 night_completed 信号发出的结算摘要。
var _completed_summaries: Array[Dictionary] = []


# 依次验证无升级夜晚、待升级夜晚、重复结算、注销和重复注册。形参：无。
func _ready() -> void:
	GameClockService.reset_clock()
	FeedbackService.clear_message()
	NightService.night_started.connect(_on_night_started)
	NightService.night_completed.connect(_on_night_completed)

	var fixture := _make_fixture()
	if not _test_registration(fixture):
		return
	if not _test_night_without_pending_upgrade(fixture):
		return
	if not _test_pending_upgrade_completes_once(fixture):
		return
	if not _test_world_tree_unregisters(fixture):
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
	var controller := fixture.controller as WorldTreeController
	var sleep_ctx := fixture.sleep_ctx as InteractionCtx
	return _expect(
		NightService.has_world_tree()
		and NightService.validate_world_tree_registration()
		and InteractionService._dispatcher.has_handler(GlobalConfig.InteractAct.SLEEP)
		and InteractionService._dispatcher.can_execute(sleep_ctx).succeeded
		and controller.get_current_level() == 1,
		"NightService 或 SLEEP 处理器没有正确注册。"
	)


# 验证没有 pending 升级时只推进一天且世界树等级不变。
# fixture：当前测试使用的世界树节点集合。
func _test_night_without_pending_upgrade(fixture: Dictionary) -> bool:
	var controller := fixture.controller as WorldTreeController
	var result := InteractionService._dispatcher.dispatch(fixture.sleep_ctx as InteractionCtx)
	if not _expect(result.succeeded, "没有 pending 升级时夜晚结算应该成功。"):
		return false
	if not _expect(GameClockService.get_day() == 2 and controller.get_current_level() == 1, "普通夜晚应该推进一天且不改变世界树等级。"):
		return false
	if not _expect(_started_days == [1], "第一次 night_started 应该携带第 1 天。"):
		return false
	return _expect_summary(_completed_summaries[0], 1, 2, 1, 1, false, "第 2 天清晨：一夜平静过去。")


# 验证 pending 升级在夜晚完成一次，扩容保留淡水且后续夜晚不重复升级。
# fixture：当前测试使用的世界树节点集合。
func _test_pending_upgrade_completes_once(fixture: Dictionary) -> bool:
	var controller := fixture.controller as WorldTreeController
	var player_items := fixture.player_items as ItemContainerComp
	var water := fixture.water as ItemContainerComp
	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 20)

	var submitted := controller.try_submit_upgrade(player_items)
	if not _expect(submitted.succeeded and water.get_amount(1001) == 10, "提交升级后应该立即扣除材料和 10 份淡水。"):
		return false

	var upgrade_night := InteractionService._dispatcher.dispatch(fixture.sleep_ctx as InteractionCtx)
	if not _expect(upgrade_night.succeeded, "带有 pending 升级的夜晚结算应该成功。"):
		return false
	if not _expect(GameClockService.get_day() == 3 and controller.get_current_level() == 2, "夜晚应该完成二级升级并推进到第 3 天。"):
		return false
	if not _expect(not controller.has_pending_upgrade() and water.get_amount(1001) == 10, "升级完成后应该清空 pending 并保留剩余淡水。"):
		return false
	if not _expect(water.try_add_item(1001, 70) and not water.try_add_item(1001, 1), "升级后的世界树水槽容量应该是 80。"):
		return false
	if not _expect_summary(_completed_summaries[1], 2, 3, 1, 2, true, "第 3 天清晨：世界树成长至 Lv2。"):
		return false

	var following_night := InteractionService._dispatcher.dispatch(fixture.sleep_ctx as InteractionCtx)
	if not _expect(following_night.succeeded, "升级后的下一夜仍应正常结算。"):
		return false
	if not _expect(GameClockService.get_day() == 4 and controller.get_current_level() == 2, "第二次夜晚不能重复升级。"):
		return false
	if not _expect(water.get_amount(1001) == 80, "第二次夜晚不能改变世界树淡水。"):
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


# 验证目标等级缺少 storage 时不会推进日期、覆盖反馈或发出夜晚信号。形参：无。
func _test_missing_storage_preflight_is_atomic() -> bool:
	var fixture := _make_fixture()
	var facility := fixture.facility as FacilityComp
	var controller := fixture.controller as WorldTreeController
	var water := fixture.water as ItemContainerComp
	var level_two_slots := ConfigDb.facility.get_storage_slots(1000, 2, &"water")
	water.reconfigure_slots(level_two_slots)
	facility.level = 2
	controller.pending_upgrade_level = 3

	var previous_day := GameClockService.get_day()
	var previous_started_count := _started_days.size()
	var previous_completed_count := _completed_summaries.size()
	FeedbackService.set_message("预检失败前的反馈")

	var result := InteractionService._dispatcher.dispatch(fixture.sleep_ctx as InteractionCtx)
	if not _expect(not result.succeeded, "目标等级缺少 storage 时夜晚结算必须失败。"):
		return false
	if not _expect(GameClockService.get_day() == previous_day, "storage 缺失时不能推进日期。"):
		return false
	if not _expect(facility.level == 2 and controller.pending_upgrade_level == 3, "storage 缺失时不能修改世界树等级或 pending。"):
		return false
	if not _expect(FeedbackService.get_latest_message() == "预检失败前的反馈", "storage 缺失时不能覆盖已有反馈。"):
		return false
	if not _expect(_started_days.size() == previous_started_count and _completed_summaries.size() == previous_completed_count, "storage 缺失时不能发出夜晚信号。"):
		return false

	var root := fixture.root as Node
	root.free()
	return true


# 验证现有淡水无法适配目标容量时不会丢水或部分推进夜晚。形参：无。
func _test_incompatible_storage_preflight_is_atomic() -> bool:
	var fixture := _make_fixture()
	var facility := fixture.facility as FacilityComp
	var controller := fixture.controller as WorldTreeController
	var water := fixture.water as ItemContainerComp
	var oversized_slot := GlobalConfig.StorageSlotInfo.new({
		"slot_id": 0,
		"max_stack": 100,
		"item_ids": [1001],
		"item_types": [],
	})
	var oversized_slots: Array[GlobalConfig.StorageSlotInfo] = [oversized_slot]
	water.reconfigure_slots(oversized_slots)
	water.try_add_item(1001, 81)
	controller.pending_upgrade_level = 2

	var previous_day := GameClockService.get_day()
	var previous_started_count := _started_days.size()
	var previous_completed_count := _completed_summaries.size()
	FeedbackService.set_message("容量预检失败前的反馈")

	var result := InteractionService._dispatcher.dispatch(fixture.sleep_ctx as InteractionCtx)
	if not _expect(not result.succeeded, "现有淡水无法适配目标容量时夜晚结算必须失败。"):
		return false
	if not _expect(GameClockService.get_day() == previous_day, "容量预检失败时不能推进日期。"):
		return false
	if not _expect(facility.level == 1 and controller.pending_upgrade_level == 2, "容量预检失败时不能修改世界树等级或 pending。"):
		return false
	if not _expect(water.get_amount(1001) == 81, "容量预检失败时不能截断或丢失淡水。"):
		return false
	if not _expect(FeedbackService.get_latest_message() == "容量预检失败前的反馈", "容量预检失败时不能覆盖已有反馈。"):
		return false
	if not _expect(_started_days.size() == previous_started_count and _completed_summaries.size() == previous_completed_count, "容量预检失败时不能发出夜晚信号。"):
		return false

	var root := fixture.root as Node
	root.free()
	return true


# 验证已注册世界树时第二次注册会被拒绝；本项放在最后，避免检测标记污染其他用例。形参：无。
func _test_duplicate_registration_is_rejected() -> bool:
	var fixture := _make_fixture()
	var duplicate_controller := WorldTreeController.new()
	var registered := NightService.register_world_tree(duplicate_controller)
	duplicate_controller.free()

	if not _expect(not registered and not NightService.validate_world_tree_registration(), "NightService 没有拒绝第二个世界树注册。"):
		return false

	var root := fixture.root as Node
	root.free()
	return true


# 创建一套使用正式配置的世界树控制器、中央水槽和玩家背包。形参：无。
func _make_fixture() -> Dictionary:
	_fixture_index += 1
	var root := Node.new()
	root.name = "NightServiceFixture%d" % _fixture_index

	var facility := FacilityComp.new()
	facility.name = "FacilityComp"
	facility.facility_id = WorldTreeController.WORLD_TREE_FACILITY_ID
	facility.level = 1
	facility.instance_id = StringName("night_service_test_%04d" % _fixture_index)
	root.add_child(facility)

	var water := ItemContainerComp.new()
	water.name = "WaterContainer"
	root.add_child(water)

	var binder := FacilityStorageBinder.new()
	binder.name = "WaterStorageBinder"
	binder.facility_comp = facility
	binder.storage_key = &"water"
	binder.container = water
	root.add_child(binder)

	var controller := WorldTreeController.new()
	controller.name = "WorldTreeController"
	controller.facility_comp = facility
	controller.water_container = water
	controller.water_storage_binder = binder
	root.add_child(controller)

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
		1006,
		1,
		StringName("sleep_test_%04d" % _fixture_index),
		&"main",
		GlobalConfig.InteractCmd.PRIMARY
	)
	sleep_ctx.set_action(GlobalConfig.InteractAct.SLEEP)

	add_child(root)
	return {
		"root": root,
		"facility": facility,
		"water": water,
		"controller": controller,
		"player_items": player_items,
		"sleep_ctx": sleep_ctx,
	}


# 验证一条夜晚完成摘要的全部稳定字段。
# summary：NightService 发出的摘要。
# previous_day：预期结算前天数。
# current_day：预期结算后天数。
# upgrade_completed：本夜是否预期完成升级。
# previous_level：结算前的预期世界树等级。
# current_level：结算后的预期世界树等级。
# feedback_message：预期写入并随摘要发出的清晨反馈。
func _expect_summary(
	summary: Dictionary,
	previous_day: int,
	current_day: int,
	previous_level: int,
	current_level: int,
	upgrade_completed: bool,
	feedback_message: String
) -> bool:
	var world_tree: Dictionary = summary.get("world_tree", {})
	return _expect(
		summary.get("previous_day", 0) == previous_day
		and summary.get("current_day", 0) == current_day
		and world_tree.get("previous_level", 0) == previous_level
		and world_tree.get("current_level", 0) == current_level
		and world_tree.get("upgrade_completed", false) == upgrade_completed
		and summary.get("feedback_message", "") == feedback_message
		and FeedbackService.get_latest_message() == feedback_message,
		"NightService 发出的夜晚摘要字段错误。"
	)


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
