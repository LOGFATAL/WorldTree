extends Node

# WT-038 修复、付费培育和夜晚等待重试的失败原子性与同步重入专项测试。

# 正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 当前测试使用的设施修复组件。
var _repair: FacilityRepairComp = null

# 当前测试使用的巢庭领域控制器。
var _nest: TwigNestCtrl = null

# 当前测试使用的巢庭设施身份。
var _facility: FacilityComp = null

# 当前测试使用的玩家背包。
var _player_inventory: ItemContainerComp = null

# 当前测试使用的世界树中央水槽。
var _world_water: ItemContainerComp = null

# 当前测试使用的正式嫩枝名册。
var _roster: TwiglingRosterCtrl = null

# 当前测试使用的内部巢庭区域。
var _nest_region: RegionCtrl = null

# 修复等级信号回调中发起的重入结果。
var _repair_reentry_result: SystemResult = null

# 修复等级信号是否观察到全部最终状态。
var _repair_observed_final_state: bool = false

# 培育提交信号回调中发起的重入结果。
var _cultivation_reentry_result: SystemResult = null

# 培育提交信号是否观察到全部最终状态。
var _cultivation_observed_final_state: bool = false


# 初始化正式会话并依次验证修复、培育和夜晚等待事务。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "TwigNestAtomicityTest：ConfigDb 应该已经加载。"):
		return
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	if not _expect(region_host.initialize_new_session(380039).succeeded, "事务测试无法初始化正式区域会话。"):
		return

	var weather_ctrl := main.get_node("ServicesRoot/WeatherCtrl") as WeatherCtrl
	assert(weather_ctrl.initialize_new_game(380039).succeeded, "TwigNestAtomicityTest：天气初始化失败。")

	var root_surface := region_host.get_registered_region(&"root_surface")
	var nest_root := root_surface.get_node("Interactables/TwigNest01")
	var world_tree := root_surface.get_node("SetPieces/WorldTreeRoot/WorldTreeCtrl") as WorldTreeCtrl
	_repair = nest_root.get_node("FacilityRepairComp") as FacilityRepairComp
	_nest = nest_root.get_node("TwigNestCtrl") as TwigNestCtrl
	_facility = nest_root.get_node("FacilityComp") as FacilityComp
	_player_inventory = main.get_node("WorldRoot/ActorsRoot/Player/Inventory") as ItemContainerComp
	_world_water = world_tree.water_container
	_roster = main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	_nest_region = region_host.get_registered_region(&"twigling_nest")

	if not _test_repair_failure_and_reentry():
		return
	if not _test_cultivation_failure_and_reentry():
		return
	if not _test_waiting_for_space_and_retry():
		return

	print("[WorldTreeTest] WT-038 twig nest atomicity passed")
	get_tree().quit(0)


# 验证材料不足不改变状态，等级信号重入失败且监听者只看到完整修复结果。
# 形参：无。
func _test_repair_failure_and_reentry() -> bool:
	var costs := _repair.get_repair_costs()
	if not _expect(not costs.is_empty() and _player_inventory.try_add_items(costs), "应该能准备完整修复材料。"):
		return false
	var shortage_item := costs[0]
	if not _expect(_player_inventory.try_remove_item(shortage_item.item_id, 1), "应该能构造少一件材料的状态。"):
		return false
	var inventory_before := _player_inventory.get_slot_save_data()
	var failed_result := _repair.try_repair(_player_inventory)
	if not _expect(not failed_result.succeeded, "材料不足时修复必须失败。"):
		return false
	if not _expect(_player_inventory.get_slot_save_data() == inventory_before, "修复失败不能改变玩家背包。"):
		return false
	if not _expect(_facility.level == 0 and _nest.get_pending_count() == 0, "修复失败不能改变等级或 pending。"):
		return false
	if not _expect(_player_inventory.try_add_item(shortage_item.item_id, 1), "应该能补齐最后一件修复材料。"):
		return false

	_facility.level_changed.connect(_on_repair_level_changed)
	var repair_result := _repair.try_repair(_player_inventory)
	_facility.level_changed.disconnect(_on_repair_level_changed)
	if not _expect(repair_result.succeeded, "完整材料应该成功修复巢庭。"):
		return false
	if not _expect(_repair_observed_final_state, "等级监听者必须同时看到 Lv1、TRAVEL 和 FIRST_FREE。"):
		return false
	if not _expect(_repair_reentry_result != null and not _repair_reentry_result.succeeded, "修复回调重入必须失败。"):
		return false
	var inventory_after := _player_inventory.get_slot_save_data()
	var repeated_result := _repair.try_repair(_player_inventory)
	if not _expect(not repeated_result.succeeded, "已经修复的巢庭不能重复修复。"):
		return false
	return _expect(_player_inventory.get_slot_save_data() == inventory_after, "重复修复不能再次扣除材料。")


# 验证首次出生前和材料不足时不扣费，并验证付费提交回调重入的最终状态可见性。
# 形参：无。
func _test_cultivation_failure_and_reentry() -> bool:
	var before_first_birth := _nest.try_submit_cultivation(_player_inventory)
	if not _expect(not before_first_birth.succeeded, "首次免费出生完成前不能付费培育。"):
		return false
	var first_night := NightService.resolve_night()
	if not _expect(first_night.succeeded and _roster.get_twiglings().size() == 1, "首次免费出生应该成功。"):
		return false

	var player_before := _player_inventory.get_slot_save_data()
	var water_before := _world_water.get_slot_save_data()
	var shortage_result := _nest.try_submit_cultivation(_player_inventory)
	if not _expect(not shortage_result.succeeded, "培育成本不足时提交必须失败。"):
		return false
	if not _expect(_player_inventory.get_slot_save_data() == player_before, "培育失败不能改变玩家背包。"):
		return false
	if not _expect(_world_water.get_slot_save_data() == water_before, "培育失败不能改变中央水槽。"):
		return false
	if not _expect(_nest.get_pending_kind() == TwigNestCtrl.PendingKind.NONE, "培育失败不能建立 pending。"):
		return false
	if not _prepare_exact_cultivation_costs():
		return false

	_nest.cultivation_submitted.connect(_on_cultivation_submitted)
	var cultivation_result := _nest.try_submit_cultivation(_player_inventory)
	_nest.cultivation_submitted.disconnect(_on_cultivation_submitted)
	if not _expect(cultivation_result.succeeded, "完整组合成本应该成功提交培育。"):
		return false
	if not _expect(_cultivation_observed_final_state, "培育监听者必须同时看到完整扣费和 PAID pending。"):
		return false
	if not _expect(
		_cultivation_reentry_result != null and not _cultivation_reentry_result.succeeded,
		"培育提交回调重入必须失败。"
	):
		return false
	var player_after := _player_inventory.get_slot_save_data()
	var water_after := _world_water.get_slot_save_data()
	var repeated_result := _nest.try_submit_cultivation(_player_inventory)
	if not _expect(not repeated_result.succeeded, "已有 pending 时重复培育必须失败。"):
		return false
	var unchanged := _player_inventory.get_slot_save_data() == player_after
	unchanged = unchanged and _world_water.get_slot_save_data() == water_after
	return _expect(unchanged, "重复培育不能再次扣除任一成本来源。")


# 验证全部释放点被占用时保留 pending 并推进日期，释放空间后下一夜完成出生。
# 形参：无。
func _test_waiting_for_space_and_retry() -> bool:
	var blockers: Array[RegionActorCtrl] = []
	var release_index := 1
	for child: Node in _nest.release_points_root.get_children():
		var release_point := child as Marker2D
		if release_point == null:
			continue
		var blocker := _create_release_point_blocker(release_point, release_index)
		blockers.append(blocker)
		release_index += 1
	var day_before := GameClockService.get_day()
	var waiting_result := NightService.resolve_night()
	if not _expect(waiting_result.succeeded, "释放点全占用时夜晚其他阶段仍应成功。"):
		return false
	var nest_summary := waiting_result.changes["twig_nest"] as Dictionary
	if not _expect(nest_summary["status"] == "waiting_for_space", "夜晚摘要应该记录等待释放空间。"):
		return false
	if not _expect(GameClockService.get_day() == day_before + 1, "等待空间不能阻止日期推进。"):
		return false
	if not _expect(_roster.get_twiglings().size() == 1, "等待空间时不能创建重叠嫩枝。"):
		return false
	if not _expect(_nest.get_pending_kind() == TwigNestCtrl.PendingKind.PAID, "等待空间时必须保留 PAID pending。"):
		return false

	for blocker: RegionActorCtrl in blockers:
		blocker.free()
	var retry_result := NightService.resolve_night()
	if not _expect(retry_result.succeeded, "释放空间后的下一夜应该成功重试出生。"):
		return false
	if not _expect(_roster.get_twiglings().size() == 2, "重试夜晚应该只创建一只新嫩枝。"):
		return false
	return _expect(_nest.get_pending_kind() == TwigNestCtrl.PendingKind.NONE, "重试成功后应该清空 pending。")


# 按水网前规则让玩家准备全部成本，并在中央水槽保留不可远程使用的淡水。
# 形参：无。
func _prepare_exact_cultivation_costs() -> bool:
	var player_costs: Array[ItemStack] = []
	var water_cost := 0
	for cost: ItemStack in _nest.get_current_cultivation_costs():
		if cost.item_id == TwigNestCtrl.WATER_ITEM_ID:
			water_cost += cost.amount
		else:
			player_costs.append(cost.copy())
	if not player_costs.is_empty() and not _player_inventory.try_add_items(player_costs):
		return _expect(false, "玩家背包无法准备当前普通培育材料。")
	if water_cost <= 0:
		return true
	if not _world_water.try_add_item(TwigNestCtrl.WATER_ITEM_ID, 1):
		return _expect(false, "中央水槽无法准备水网前不可远程使用的淡水。")
	if not _player_inventory.try_add_item(TwigNestCtrl.WATER_ITEM_ID, water_cost):
		return _expect(false, "玩家背包无法准备全部培育淡水。")
	return true


# 在指定释放点创建只参与占用检测的测试区域角色。
# release_point：准备占用的正式释放点。
# index：测试角色稳定 ID 使用的序号。
func _create_release_point_blocker(release_point: Marker2D, index: int) -> RegionActorCtrl:
	var blocker := RegionActorCtrl.new()
	blocker.actor_instance_id = StringName("test_release_blocker_%d" % index)
	var collision := CollisionShape2D.new()
	blocker.add_child(collision)
	blocker.body_collision = collision
	blocker.position = _nest_region.actors.to_local(release_point.global_position)
	_nest_region.actors.add_child(blocker)
	blocker.set_high_fidelity_active(false)
	return blocker


# 在设施等级信号中验证所有修复结果可见，并尝试一次同步重入。
# _previous_level：修复前等级。
# current_level：修复后等级。
func _on_repair_level_changed(_previous_level: int, current_level: int) -> void:
	var interactable := _repair.interactable_comp
	_repair_observed_final_state = current_level == 1
	_repair_observed_final_state = _repair_observed_final_state and interactable.slot == &"main"
	var action_target_ready := interactable.action_target == _repair.main_action_target
	_repair_observed_final_state = _repair_observed_final_state and action_target_ready
	_repair_observed_final_state = _repair_observed_final_state and not _repair.broken_visual.visible
	_repair_observed_final_state = _repair_observed_final_state and _repair.active_visual.visible
	_repair_observed_final_state = _repair_observed_final_state and not _nest.is_first_birth_completed()
	var first_pending_ready := _nest.get_pending_kind() == TwigNestCtrl.PendingKind.FIRST_FREE
	_repair_observed_final_state = _repair_observed_final_state and first_pending_ready
	_repair_reentry_result = _repair.try_repair(_player_inventory)


# 在培育领域信号中验证全部成本和 pending 已提交，并尝试一次同步重入。
# kind：本次提交的 pending 类型。
# type_id：本次提交的嫩枝类型 ID。
func _on_cultivation_submitted(kind: TwigNestCtrl.PendingKind, type_id: int) -> void:
	_cultivation_observed_final_state = kind == TwigNestCtrl.PendingKind.PAID
	_cultivation_observed_final_state = _cultivation_observed_final_state and type_id == _nest.get_pending_type_id()
	_cultivation_observed_final_state = _cultivation_observed_final_state and _all_cultivation_costs_consumed()
	_cultivation_reentry_result = _nest.try_submit_cultivation(_player_inventory)


# 判断当前配置涉及的全部培育成本是否已经从正式来源扣完。
# 形参：无。
func _all_cultivation_costs_consumed() -> bool:
	for cost: ItemStack in _nest.get_current_cultivation_costs():
		if cost.item_id == TwigNestCtrl.WATER_ITEM_ID:
			if _nest.get_available_water(_player_inventory) != 0:
				return false
		elif _player_inventory.get_amount(cost.item_id) != 0:
			return false
	return true


# 验证测试条件，失败时输出说明并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
