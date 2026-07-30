# WT-010 区域效果测试：覆盖正式场景双向绑定、复合效果、失效目标和移除生命周期。

extends Node

# 正式地表区域场景。
const ROOT_SURFACE_SCENE: PackedScene = preload("res://scenes/world/root_surface/root_surface_formal.tscn")

# 正式世界树中部区域场景。
const WORLD_TREE_MIDDLE_SCENE: PackedScene = preload("res://scenes/world/world_tree_middle/world_tree_middle.tscn")

# 正式后山区域场景。
const BACK_MOUNTAIN_SCENE: PackedScene = preload("res://scenes/world/back_mountain/back_mountain.tscn")

# 正式 Main 场景，用于验证 RegionHost 的设施登记和解锁同步顺序。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")


# 记录普通区域 sync 调用并允许构造失败。
class SpyWorldUnlock extends WorldUnlockCtrl:
	var sync_calls: Array[StringName] = []
	var fail_sync: bool = false

	func sync_region(region: RegionCtrl) -> SystemResult:
		sync_calls.append(region.region_id)
		if fail_sync:
			return SystemResult.failure("测试同步失败。")
		return SystemResult.success("测试同步成功。")


# 验证正式区域合同和独立效果组件行为。
# 形参：无。
func _ready() -> void:
	if not _test_formal_region_contracts():
		return
	if not await _test_effect_components():
		return
	if not await _test_region_host_registration_order():
		return

	print("[WorldTreeTest] WT-010 world unlock region passed")
	get_tree().quit(0)


# 验证三个正式区域的配置与场景效果不存在任一方向孤儿。
# 形参：无。
func _test_formal_region_contracts() -> bool:
	var scenes: Array[PackedScene] = [ROOT_SURFACE_SCENE, WORLD_TREE_MIDDLE_SCENE, BACK_MOUNTAIN_SCENE]
	var expected_region_ids: Array[StringName] = [&"root_surface", &"world_tree_middle", &"back_mountain"]

	for index in range(scenes.size()):
		var region := scenes[index].instantiate() as RegionCtrl
		var expected_region_id := expected_region_ids[index]
		if not _expect(region != null and region.region_id == expected_region_id, "正式区域根节点或 region_id 无效。"):
			return false
		if not _expect(is_instance_valid(region.region_unlock_ctrl), "正式区域缺少 RegionUnlockCtrl。"):
			return false
		if not _expect(region.region_unlock_ctrl.get_parent() == region, "RegionUnlockCtrl 必须是区域根节点直接子节点。"):
			return false

		var configured_ids := ConfigDb.world.get_ids_by_region(expected_region_id)
		var validation := region.region_unlock_ctrl.validate_bindings(region, configured_ids)
		if not _expect(validation.succeeded, "正式区域解锁双向绑定失败：%s" % validation.message):
			return false

		if expected_region_id == &"root_surface":
			var expected_ids: Array[StringName] = [
				&"back_mountain_access",
				&"root_ruins_hint",
				&"root_surface_restored_patch",
			]
			if not _expect(configured_ids == expected_ids, "地表首批三个稳定解锁 ID 不完整。"):
				return false
			if not _expect(region.region_unlock_ctrl.effects.size() == 3, "地表应该登记三个正式解锁效果。"):
				return false
		else:
			if not _expect(configured_ids.is_empty(), "无解锁内容的正式区域不应提前配置规则。"):
				return false
			if not _expect(region.region_unlock_ctrl.effects.is_empty(), "无解锁内容的正式区域应该使用空效果数组。"):
				return false

		region.free()

	for unlock_id: StringName in ConfigDb.world.get_all_ids():
		var info := ConfigDb.world.get_info(unlock_id)
		for condition: GlobalConfig.Condition in info.conds:
			var supported := (
				condition.type == GlobalConfig.CondType.BUILDING_LEVEL
				and condition.opt == GlobalConfig.CondOpt.GTE
				and condition.target_id == WorldTreeCtrl.WORLD_TREE_FACILITY_ID
			)
			if not _expect(supported, "正式世界解锁配置包含首版不支持的条件。"):
				return false

	return true


# 验证一个 ID 驱动多个显示效果、失效目标预检和完整节点移除。
# 形参：无。
func _test_effect_components() -> bool:
	var fixture := Node2D.new()
	fixture.name = "WorldUnlockEffectFixture"

	var first_target := Node2D.new()
	first_target.hide()
	fixture.add_child(first_target)
	var second_target := Node2D.new()
	second_target.hide()
	fixture.add_child(second_target)

	var first_reveal := WorldUnlockRevealComp.new()
	first_reveal.unlock_id = &"multi_effect"
	first_reveal.target = first_target
	fixture.add_child(first_reveal)
	var second_reveal := WorldUnlockRevealComp.new()
	second_reveal.unlock_id = &"multi_effect"
	second_reveal.target = second_target
	fixture.add_child(second_reveal)

	var region_unlock := RegionUnlockCtrl.new()
	region_unlock.effects = [first_reveal, second_reveal]
	fixture.add_child(region_unlock)
	add_child(fixture)

	var multi_validation := region_unlock.can_apply_unlocks([&"multi_effect"])
	if not _expect(multi_validation.succeeded, "同一解锁 ID 的多个有效效果应该通过预检。"):
		return false
	var multi_apply := region_unlock.apply_unlocks([&"multi_effect"])
	if not _expect(multi_apply.succeeded and first_target.visible and second_target.visible, "一个 ID 没有应用全部登记效果。"):
		return false
	if not _expect(region_unlock.apply_unlocks([&"multi_effect"]).succeeded, "重复应用显示效果应该幂等成功。"):
		return false

	var invalid_reveal := WorldUnlockRevealComp.new()
	invalid_reveal.unlock_id = &"invalid_reveal"
	if not _expect(not invalid_reveal.can_apply_effect().succeeded, "缺少 target 的 Reveal 必须在预检阶段失败。"):
		return false
	invalid_reveal.free()

	var invalid_remove_target := Node2D.new()
	var nested_remove := WorldUnlockRemoveComp.new()
	nested_remove.unlock_id = &"invalid_remove"
	nested_remove.target = invalid_remove_target
	invalid_remove_target.add_child(nested_remove)
	if not _expect(not nested_remove.can_apply_effect().succeeded, "RemoveComp 位于 target 子树中时必须失败。"):
		return false
	invalid_remove_target.free()

	var remove_target := Node2D.new()
	remove_target.name = "RemovableRoot"
	fixture.add_child(remove_target)
	var child_visual := Node2D.new()
	remove_target.add_child(child_visual)
	var remove_effect := WorldUnlockRemoveComp.new()
	remove_effect.unlock_id = &"remove_root"
	remove_effect.target = remove_target
	fixture.add_child(remove_effect)
	if not _expect(remove_effect.can_apply_effect().succeeded, "合法完整节点移除效果应该通过预检。"):
		return false
	remove_effect.apply_effect()
	if not _expect(remove_effect.is_effect_applied() and remove_target.is_queued_for_deletion(), "RemoveComp 没有提交完整节点删除。"):
		return false

	await get_tree().process_frame
	if not _expect(not is_instance_valid(remove_target), "RemoveComp 没有在帧末释放目标及其子树。"):
		return false

	fixture.free()
	return true


# 验证普通区域先登记设施再 sync，失败回滚；读档候选只登记设施并进入缓存。
# 形参：无。
func _test_region_host_registration_order() -> bool:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var save_ctrl := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(save_ctrl.initialize_new_session(46046).succeeded, "区域顺序测试无法初始化正式会话。"):
		return false
	var host := save_ctrl.region_host_ctrl
	var registry := main.get_node("ServicesRoot/FacilityRegistryCtrl") as FacilityRegistryCtrl
	var original_unlock := host.world_unlock_ctrl
	var spy := SpyWorldUnlock.new()
	host.world_unlock_ctrl = spy
	var registered_ids: Array[StringName] = []
	host.region_registered.connect(func(region: RegionCtrl) -> void: registered_ids.append(region.region_id))

	spy.fail_sync = true
	var back_spawn := host.get_default_spawn_id(&"back_mountain")
	var failed_region := host._prepare_region(&"back_mountain", back_spawn, true)
	if not _expect(
		failed_region == null
		and spy.sync_calls == [&"back_mountain"]
		and host.get_registered_region(&"back_mountain") == null
		and not registry._regions_by_id.has(&"back_mountain")
		and registered_ids.is_empty(),
		"普通区域 sync 失败后必须注销设施、不写缓存且不发 region_registered。"
	):
		return false

	spy.fail_sync = false
	var restore_candidate := host._prepare_region(&"back_mountain", back_spawn, false)
	if not _expect(
		is_instance_valid(restore_candidate)
		and spy.sync_calls == [&"back_mountain"]
		and host.get_registered_region(&"back_mountain") == restore_candidate
		and registry._regions_by_id.get(&"back_mountain") == restore_candidate
		and registered_ids == [&"back_mountain"],
		"读档候选区域必须登记设施并进入缓存，但不能执行普通 sync。"
	):
		return false

	var middle_spawn := host.get_default_spawn_id(&"world_tree_middle")
	var ordinary_region := host._prepare_region(&"world_tree_middle", middle_spawn, true)
	if not _expect(
		is_instance_valid(ordinary_region)
		and spy.sync_calls == [&"back_mountain", &"world_tree_middle"]
		and registry._regions_by_id.get(&"world_tree_middle") == ordinary_region
		and registered_ids == [&"back_mountain", &"world_tree_middle"],
		"普通后续区域必须在设施登记成功后执行一次 sync 并进入缓存。"
	):
		return false

	host.world_unlock_ctrl = original_unlock
	spy.free()
	main.queue_free()
	await get_tree().process_frame
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()
	return true


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
