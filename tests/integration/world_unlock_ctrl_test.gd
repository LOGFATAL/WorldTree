# WT-010 世界解锁规则测试：覆盖预期值、AND、跨级、批次排序、幂等和正式地表效果。

extends Node

# 测试直接实例化的正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 首批正式解锁中用于验证多条件 AND 的稳定 ID。
const DELAYED_UNLOCK_ID: StringName = &"back_mountain_access"

# 首批正式解锁中用于验证空摘要的稳定 ID。
const EMPTY_SUMMARY_UNLOCK_ID: StringName = &"root_ruins_hint"


# 验证首批正式规则从预检到区域效果的完整状态变化。
# 形参：无。
func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame

	var world_unlock := main.get_node("ServicesRoot/WorldUnlockCtrl") as WorldUnlockCtrl
	var root_surface := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var world_tree := root_surface.get_node("SetPieces/WorldTreeRoot/WorldTreeCtrl") as WorldTreeCtrl
	var facility := root_surface.get_node("SetPieces/WorldTreeRoot/FacilityComp") as FacilityComp
	var delayed_info := ConfigDb.world.get_info(DELAYED_UNLOCK_ID)
	var empty_summary_info := ConfigDb.world.get_info(EMPTY_SUMMARY_UNLOCK_ID)
	var original_delayed_conditions: Array[GlobalConfig.Condition] = []
	original_delayed_conditions.assign(delayed_info.conds)
	var original_empty_summary := empty_summary_info.summary_text

	if not _expect(NightService.validate_world_unlock_registration(), "正式 Main 没有完成世界解锁唯一注册。"):
		return
	if not _expect(world_unlock.get_active_unlock_ids().is_empty(), "Lv1 新游戏不应该提前激活首批复苏解锁。"):
		return

	var candidates := ConfigDb.world.get_ids_by_dependency(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID
	)
	var expected_ids: Array[StringName] = [
		&"back_mountain_access",
		&"root_ruins_hint",
		&"root_surface_restored_patch",
	]
	if not _expect(candidates == expected_ids, "世界解锁依赖索引没有按稳定 ID 文本升序返回。"):
		return
	var base_level := _get_max_required_level(candidates)
	var jump_level := base_level + 1
	delayed_info.conds.append(GlobalConfig.Condition.new({
		"type": GlobalConfig.CondType.BUILDING_LEVEL,
		"opt": GlobalConfig.CondOpt.GTE,
		"target_id": WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		"target_value": jump_level,
	}))
	empty_summary_info.summary_text = ""

	var level_two_matches: Array[StringName] = []
	var collect_result := world_unlock._collect_matching_unlock_ids(
		candidates,
		true,
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		base_level,
		true,
		level_two_matches
	)
	if not _expect(collect_result.succeeded, "预期值规则收集应该成功。"):
		return
	if not _expect(not level_two_matches.has(DELAYED_UNLOCK_ID), "AND 条件未全部满足时不能进入候选批次。"):
		return

	var roots := root_surface.get_node("SetPieces/BackMountainRoots")
	var restored_patch := root_surface.get_node("SetPieces/RestoredPatchVisual") as Sprite2D
	var ruins_hint := root_surface.get_node("SetPieces/RootRuinsHintVisual") as Sprite2D
	var preflight := world_unlock.can_apply_condition_change(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		jump_level
	)
	if not _expect(preflight.succeeded, "跨级世界解锁预检应该成功。"):
		return
	if not _expect(world_unlock.get_active_unlock_ids().is_empty(), "预检不能修改活动解锁缓存。"):
		return
	var effects_unchanged := not roots.is_queued_for_deletion() and not restored_patch.visible and not ruins_hint.visible
	if not _expect(effects_unchanged, "预检不能修改区域效果。"):
		return

	var applied_signals: Array[Array] = []
	world_unlock.unlocks_applied.connect(
		func(unlock_ids: Array[StringName]) -> void: applied_signals.append(unlock_ids.duplicate())
	)
	facility.set_level(jump_level)
	var batch := world_unlock.apply_condition_change(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID
	)
	if not _expect(batch != null, "跨级世界解锁提交不应该返回 null。"):
		return
	if not _expect(batch.newly_unlocked_ids == candidates, "跨级提交没有补齐全部首次满足的解锁。"):
		return
	if not _expect(batch.summary_messages == _get_expected_summary_messages(candidates), "解锁摘要排序或空摘要过滤错误。"):
		return
	if not _expect(applied_signals.size() == 1 and applied_signals[0] == candidates, "解锁提交应该只发送一次完整批次信号。"):
		return
	if not _expect(roots.is_queued_for_deletion() and restored_patch.visible and ruins_hint.visible, "正式提交没有应用全部地表效果。"):
		return
	for unlock_id: StringName in candidates:
		if not _expect(world_unlock.is_unlocked(unlock_id), "正式提交没有激活解锁 %s。" % unlock_id):
			return

	var repeated_batch := world_unlock.apply_condition_change(
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID
	)
	if not _expect(repeated_batch != null and repeated_batch.newly_unlocked_ids.is_empty(), "重复提交应该返回合法空批次。"):
		return
	if not _expect(applied_signals.size() == 1, "重复提交不能再次发送 unlocks_applied。"):
		return

	world_unlock.acknowledge_unlocks(candidates)
	world_unlock.acknowledge_unlocks(candidates)
	world_unlock.rebuild_from_sources(false)
	if not _expect(applied_signals.size() == 1, "重复确认后重建不能重新播放历史解锁。"):
		return
	if not _expect(world_unlock.sync_region(root_surface).succeeded, "已解锁地表首次重复同步失败。"):
		return
	if not _expect(world_unlock.sync_region(root_surface).succeeded, "已解锁地表第二次重复同步失败。"):
		return

	await get_tree().process_frame
	if not _expect(not is_instance_valid(roots), "RemoveComp 应该在帧末释放完整枯根节点。"):
		return
	root_surface.set_region_active(false)
	root_surface.set_region_active(true)
	if not _expect(root_surface.is_region_active(), "枯根释放后区域激活状态应该仍可恢复。"):
		return

	delayed_info.conds.assign(original_delayed_conditions)
	empty_summary_info.summary_text = original_empty_summary
	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-010 world unlock ctrl passed")
	get_tree().quit(0)


# 返回一批正式规则要求的最高世界树等级。
# unlock_ids：需要检查的稳定解锁 ID。
func _get_max_required_level(unlock_ids: Array[StringName]) -> int:
	var result := 0
	for unlock_id: StringName in unlock_ids:
		for condition: GlobalConfig.Condition in ConfigDb.world.get_info(unlock_id).conds:
			result = maxi(result, condition.target_value)
	return result


# 按正式优先级返回非空摘要。
# unlock_ids：本批首次解锁的稳定 ID。
func _get_expected_summary_messages(unlock_ids: Array[StringName]) -> Array[String]:
	var sorted_ids: Array[StringName] = []
	sorted_ids.assign(unlock_ids)
	sorted_ids.sort_custom(Callable(self, "_summary_id_precedes"))

	var result: Array[String] = []
	for unlock_id: StringName in sorted_ids:
		var message := ConfigDb.world.get_info(unlock_id).summary_text
		if not message.is_empty():
			result.append(message)
	return result


# 比较两个解锁摘要的正式排序。
# left_id：左侧解锁 ID。
# right_id：右侧解锁 ID。
func _summary_id_precedes(left_id: StringName, right_id: StringName) -> bool:
	var left_info := ConfigDb.world.get_info(left_id)
	var right_info := ConfigDb.world.get_info(right_id)
	if left_info.summary_priority != right_info.summary_priority:
		return left_info.summary_priority > right_info.summary_priority
	return String(left_id) < String(right_id)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
