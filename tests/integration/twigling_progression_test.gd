extends Node

# WT-086 成长配置、连续升级、原子扩容、反馈和高等级恢复专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const TWIGLING_SCENE := preload("res://scenes/actors/twiglings/twigling.tscn")


class FailingExpandItemContainer:
	extends ItemContainerComp


	func build_expand_plan(_additional_count: int) -> SystemResult:
		return SystemResult.failure("测试容器拒绝扩容。")


func _ready() -> void:
	if not _expect(ConfigDb.twigling.validate_catalog().succeeded, "正式小人成长配置应该完整有效。"):
		return
	if not _test_invalid_catalogs():
		return
	if not _expect(SaveService.CURRENT_SCHEMA_VERSION == 18, "WT-046B1 必须使用 schema 18。"):
		return
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var region := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var marker := _add_marker(region, "ProgressionSpawn", Vector2(240, 200))
	var created := roster.try_create_twigling(30000, marker)
	if not _expect(created.succeeded, "成长测试应该创建采集小人。"):
		return
	var twigling := created.changes["twigling"] as TwiglingCtrl
	if not _expect(_has_progression(twigling, 1, 0, 100, 1, 80.0), "新小人应该使用 Lv1 成长配置。"):
		return
	if not _expect(not twigling.is_max_level(), "Lv1 小人不应该处于最高等级。"):
		return
	if not _expect(twigling.inventory.try_add_item(1000, 1), "成长测试应该准备原槽物品。"):
		return
	var observed := {
		"signal_count": 0,
		"slot_signal_count": 0,
		"final_state_seen": false,
		"reentrant_result": null,
	}
	twigling.inventory.slot_count_changed.connect(func(_previous: int, _current: int) -> void:
		observed["slot_signal_count"] = int(observed["slot_signal_count"]) + 1
		observed["final_state_seen"] = _has_progression(twigling, 2, 0, 100, 2, 100.0)
	)
	twigling.progression_changed.connect(
		func(_previous: int, current: int, _exp: int, _required: int) -> void:
			observed["signal_count"] = int(observed["signal_count"]) + 1
			if current == 2:
				observed["reentrant_result"] = twigling.try_add_exp(1)
	)
	FeedbackService.set_message("成长测试反馈哨兵")
	if not _expect(not twigling.try_add_exp(0).succeeded, "零经验应该无副作用失败。"):
		return
	if not _expect(twigling.try_add_exp(40).succeeded, "普通经验增加应该成功。"):
		return
	if not _expect(_has_progression(twigling, 1, 40, 100, 1, 80.0), "普通经验不能提前升级。"):
		return
	if not _expect(FeedbackService.get_latest_message() == "成长测试反馈哨兵", "普通经验不能发布升级反馈。"):
		return
	if not _expect(twigling.try_add_exp(60).succeeded, "达到门槛应该升级。"):
		return
	if not _expect(bool(observed["final_state_seen"]) and int(observed["slot_signal_count"]) == 1,
		"扩容监听者必须观察到完整 Lv2 状态。"):
		return
	var preserved_stack := twigling.inventory.get_stack(0)
	if not _expect(preserved_stack != null and preserved_stack.item_id == 1000 and preserved_stack.amount == 1,
		"背包扩容必须保留原槽位和物品。"):
		return
	var reentrant_result := observed["reentrant_result"] as SystemResult
	if not _expect(reentrant_result != null and not reentrant_result.succeeded, "成长信号回调不能重入。"):
		return
	if not _expect(FeedbackService.get_latest_message().contains("Lv2"), "升级应该发布最终等级反馈。"):
		return
	if not _expect(twigling.try_add_exp(250).succeeded, "一次经验结算应该支持连续升级并封顶。"):
		return
	if not _expect(_has_progression(twigling, 3, 0, 0, 3, 130.0), "连续升级应该应用最终 Lv3 配置。"):
		return
	if not _expect(twigling.is_max_level(), "Lv3 应该是采集小人的最高等级。"):
		return
	var signals_at_cap := int(observed["signal_count"])
	if not _expect(twigling.try_add_exp(10).succeeded, "封顶后正经验请求应该幂等成功。"):
		return
	if not _expect(int(observed["signal_count"]) == signals_at_cap and twigling.get_current_exp() == 0,
		"封顶经验不能变化或发信号。"):
		return
	if not _test_multi_output_harvest(main, roster, region):
		return
	if not _test_type_specific_curve(roster, region):
		return
	if not await _test_expand_failure(region):
		return
	if not await _test_high_level_restore(region, twigling.get_save_data()):
		return
	main.queue_free()
	await get_tree().process_frame
	FeedbackService.reset_session_state()
	print("[WorldTreeTest] WT-086 twigling progression passed")
	get_tree().quit(0)


func _test_invalid_catalogs() -> bool:
	var missing_level := _build_test_repo([
		[1, {"move_speed": 80.0, "slot_count": 1, "upgrade_exp": 100}],
		[3, {"move_speed": 100.0, "slot_count": 2, "upgrade_exp": 0}],
	])
	var zero_middle := _build_test_repo([
		[1, {"move_speed": 80.0, "slot_count": 1, "upgrade_exp": 0}],
		[2, {"move_speed": 100.0, "slot_count": 2, "upgrade_exp": 0}],
	])
	var nonzero_max := _build_test_repo([
		[1, {"move_speed": 80.0, "slot_count": 1, "upgrade_exp": 100}],
		[2, {"move_speed": 100.0, "slot_count": 2, "upgrade_exp": 100}],
	])
	var shrinking_slots := _build_test_repo([
		[1, {"move_speed": 80.0, "slot_count": 2, "upgrade_exp": 100}],
		[2, {"move_speed": 100.0, "slot_count": 1, "upgrade_exp": 0}],
	])
	var rejected := not missing_level.validate_catalog().succeeded and not zero_middle.validate_catalog().succeeded
	rejected = rejected and not nonzero_max.validate_catalog().succeeded
	rejected = rejected and not shrinking_slots.validate_catalog().succeeded
	return _expect(rejected, "缺级、非法门槛和容量回退都必须被配置校验拒绝。")


func _build_test_repo(level_infos: Array) -> TwiglingConfigRepo:
	var type_data := {
		"id": 39999,
		"name": "成长测试类型",
		"radius": 8.0,
		"idle_settle_speed": 20.0,
		"work_kind": GlobalConfig.WorkKind.GATHER,
		"level_infos": level_infos,
	}
	return TwiglingConfigRepo.new(GlobalConfig.TwiglingTbType.new([type_data]))


func _test_multi_output_harvest(main: Node, roster: TwiglingRosterCtrl, region: RegionCtrl) -> bool:
	var marker := _add_marker(region, "MultiOutputSpawn", Vector2(360, 200))
	var created := roster.try_create_twigling(30000, marker)
	if not _expect(created.succeeded, "多产物经验测试应该创建采集小人。"):
		return false
	var twigling := created.changes["twigling"] as TwiglingCtrl
	if not _expect(twigling.try_add_exp(150).succeeded, "多产物测试应该先准备带溢出经验的 Lv2 容量。"):
		return false
	if not _expect(_has_progression(twigling, 2, 50, 100, 2, 100.0), "升级溢出经验应该保留在 Lv2。"):
		return false
	var order := TwiglingHarvestOrder.new()
	order.order_id = &"twigling_progression_multi_output"
	order.assigned_twigling_id = twigling.actor_instance_id
	order.output_snapshot = [ItemStack.new(1000, 2), ItemStack.new(1001, 1)]
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var harvest_work_ctrl := task_ctrl.harvest_work_ctrl as TwiglingHarvestWorkCtrl
	var committed := harvest_work_ctrl._commit_round_outputs(order)
	var correct_exp := twigling.get_level() == 2 and twigling.get_current_exp() == 53
	return _expect(committed.succeeded and correct_exp, "多产物采集应该按完整产物包总数量结算经验。")


func _test_type_specific_curve(roster: TwiglingRosterCtrl, region: RegionCtrl) -> bool:
	var marker := _add_marker(region, "CraftProgressionSpawn", Vector2(480, 200))
	var created := roster.try_create_twigling(30001, marker)
	if not _expect(created.succeeded, "分类型成长测试应该创建制作小人。"):
		return false
	var twigling := created.changes["twigling"] as TwiglingCtrl
	if not _expect(_has_progression(twigling, 1, 0, 100, 4, 80.0), "制作小人应该使用自己的 Lv1 容量。"):
		return false
	if not _expect(twigling.try_add_exp(100).succeeded, "制作小人应该按自己的成长曲线升级。"):
		return false
	return _expect(_has_progression(twigling, 2, 0, 0, 6, 100.0), "制作小人应该使用自己的最高等级容量。")


func _test_expand_failure(region: RegionCtrl) -> bool:
	var candidate := TWIGLING_SCENE.instantiate() as TwiglingCtrl
	var original_inventory := candidate.inventory
	candidate.remove_child(original_inventory)
	original_inventory.free()
	var failing_inventory := FailingExpandItemContainer.new()
	failing_inventory.name = "Inventory"
	candidate.add_child(failing_inventory)
	candidate.inventory = failing_inventory
	var prepared := candidate.prepare_instance(30000, &"twigling_progression_failure")
	if not _expect(prepared.succeeded, "失败注入小人应该完成 Lv1 准备。"):
		candidate.free()
		return false
	region.actors.add_child(candidate)
	var observed := {"signal_count": 0}
	candidate.progression_changed.connect(
		func(_previous: int, _current: int, _exp: int, _required: int) -> void:
			observed["signal_count"] = int(observed["signal_count"]) + 1
	)
	var result := candidate.try_add_exp(100)
	var unchanged: bool = _has_progression(candidate, 1, 0, 100, 1, 80.0)
	unchanged = unchanged and int(observed["signal_count"]) == 0
	candidate.queue_free()
	await get_tree().process_frame
	return _expect(not result.succeeded and unchanged, "扩容计划失败必须原子保留旧成长状态。")


func _test_high_level_restore(region: RegionCtrl, save_data: Dictionary) -> bool:
	var restored := TWIGLING_SCENE.instantiate() as TwiglingCtrl
	var prepared := restored.prepare_instance(30000, &"twigling_progression_restore", int(save_data["level"]))
	if not _expect(prepared.succeeded, "恢复必须先按存档等级准备小人。"):
		restored.free()
		return false
	region.actors.add_child(restored)
	FeedbackService.set_message("读档反馈哨兵")
	if not _expect(restored.can_load_save_data(save_data).succeeded, "高等级小人快照应该通过预检。"):
		restored.queue_free()
		return false
	if not _expect(restored.load_save_data(save_data).succeeded, "高等级小人快照应该完成静默恢复。"):
		restored.queue_free()
		return false
	var restored_state := _has_progression(restored, 3, 0, 0, 3, 130.0)
	var feedback_unchanged := FeedbackService.get_latest_message() == "读档反馈哨兵"
	restored.queue_free()
	await get_tree().process_frame
	return _expect(restored_state and feedback_unchanged, "高等级恢复必须先扩容且不能发布成长反馈。")


func _has_progression(
	twigling: TwiglingCtrl,
	level: int,
	exp: int,
	required_exp: int,
	slot_count: int,
	move_speed: float
) -> bool:
	return twigling.get_level() == level and twigling.get_current_exp() == exp \
		and twigling.get_required_exp() == required_exp and twigling.inventory.get_slot_count() == slot_count \
		and is_equal_approx(twigling.get_move_speed(), move_speed)


func _add_marker(region: RegionCtrl, marker_name: String, marker_position: Vector2) -> Marker2D:
	var marker := Marker2D.new()
	marker.name = marker_name
	marker.position = marker_position
	region.actors.add_child(marker)
	return marker


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
