extends Node

# WT-019 正式 Main、四条旅行通道、区域缓存和失败回滚的集成测试。

# 测试直接实例化的正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 异步旅行事务允许使用的最长等待时间。
const TRAVEL_TIMEOUT_MSEC: int = 3000

# 正式污水净化配方 ID。
const RECIPE_ID: int = 1000

# 自动入口测试把玩家放到入口外时使用的安全距离。
const AUTO_ENTRY_OUTSIDE_DISTANCE: float = 96.0

# 自动入口测试允许玩家移动的最长物理帧数。
const AUTO_ENTRY_MAX_PHYSICS_FRAMES: int = 60

# 当前测试使用的正式 Main。
var _main: Node = null

# Main 永久持有的区域宿主。
var _host: RegionHostCtrl = null

# Main 永久持有的唯一玩家。
var _player: PlayerCtrl = null

# 永久玩家的世界交互检测器。
var _interactor: PlayerInteractor = null

# Main 场景级输入控制器。
var _input_ctrl: GameInputCtrl = null

# Main 永久持有的相机跟随控制器。
var _camera_follow: PixelCameraFollow = null

# 覆盖正式 UI 的旅行过场遮罩。
var _travel_fade: ColorRect = null


# 场景就绪后依次验证正式区域旅行的完整验收矩阵。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在区域旅行测试开始前完成加载。"):
		return
	_reset_ui_state()
	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	await get_tree().process_frame
	_bind_runtime_refs()
	if not _expect(_host.initialize_new_session(7319).succeeded, "区域旅行测试应该初始化新游戏区域资源。"):
		return

	if not _test_initial_contract():
		return
	if not await _test_manual_routes_and_persistent_state():
		return
	if not await _test_first_restoration_unlocks_back_mountain():
		return
	if not await _test_auto_routes():
		return
	if not await _test_modal_duplicate_and_cache():
		return
	if not await _test_async_rollback():
		return
	if not await _test_fade_in_dependency_invalidation_matrix():
		return

	print("[WorldTreeTest] WT-019 region travel passed")
	get_tree().quit(0)


# 从正式 Main 场景取得后续测试需要的永久对象。
# 形参：无。
func _bind_runtime_refs() -> void:
	_host = _main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	_player = _main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	_interactor = _player.get_node("InteractionDetector") as PlayerInteractor
	_input_ctrl = _main.get_node("GameInputCtrl") as GameInputCtrl
	_camera_follow = _main.get_node("WorldRoot/CameraRig") as PixelCameraFollow
	_travel_fade = _main.get_node("UiRoot/TravelFade") as ColorRect


# 验证启动区域、永久玩家与相机，以及地表两条正式通道的配置合同。
# 形参：无。
func _test_initial_contract() -> bool:
	var root_surface := _host.initial_region
	if not _expect(_host.get_active_region_id() == &"root_surface", "启动活动区域应该是 root_surface。"):
		return false
	var twigling_nest := _host.get_registered_region(&"twigling_nest")
	if not _expect(is_instance_valid(twigling_nest) and not twigling_nest.is_region_active(), "启动时巢庭内部应该已经缓存并保持停用。"):
		return false
	if not _expect(_host.get_registered_region(&"world_tree_middle") == null, "启动时世界树中部不应该提前实例化。"):
		return false
	if not _expect(_host.get_registered_region(&"back_mountain") == null, "启动时后山不应该提前实例化。"):
		return false
	if not _expect(_main.find_children("*", "PlayerCtrl", true, false).size() == 1, "Main 中必须只有一个 PlayerCtrl。"):
		return false
	if not _expect(_main.find_children("*", "Camera2D", true, false).size() == 1, "Main 中必须只有一个 Camera2D。"):
		return false
	if not _expect(root_surface.find_children("*", "PlayerCtrl", true, false).is_empty(), "区域场景不能持有第二个玩家。"):
		return false
	if not _expect(root_surface.find_children("*", "Camera2D", true, false).is_empty(), "区域场景不能持有第二个相机。"):
		return false

	var manual := root_surface.get_node("Interactables/WorldTreeMiddleEntrance") as Node2D
	var automatic := root_surface.get_node("Interactables/NorthBackMountainPassage") as Node2D
	if not _expect_passage(
		manual,
		&"travel_point_0001",
		&"world_tree_middle",
		&"from_root_surface",
		InteractableComp.ActivationMode.MANUAL,
		GlobalConfig.InteractCmd.PRIMARY
	):
		return false
	return _expect_passage(
		automatic,
		&"travel_point_0003",
		&"back_mountain",
		&"from_root_surface",
		InteractableComp.ActivationMode.AUTO_BODY_ENTER,
		GlobalConfig.InteractCmd.AUTO
	)


# 验证手动进入和返回、非活动区域停用，以及加工和修复状态跨区域保留。
# 形参：无。
func _test_manual_routes_and_persistent_state() -> bool:
	var root_surface := _host.initial_region
	var entrance := root_surface.get_node("Interactables/WorldTreeMiddleEntrance/MainInteractable") as InteractableComp
	var normal_purifier := root_surface.get_node("Interactables/SimplePurifier01")
	var processing := normal_purifier.get_node("ProcessingComp") as ProcessingComp
	var input := normal_purifier.get_node("InputContainer") as ItemContainerComp
	var repair_purifier := root_surface.get_node("Interactables/RootWaterPurifierRuin01")
	var repair_facility := repair_purifier.get_node("FacilityComp") as FacilityComp
	var repair := repair_purifier.get_node("FacilityRepairComp") as FacilityRepairComp
	var repair_interactable := repair_purifier.get_node("MainInteractable") as InteractableComp
	var repair_costs := repair.get_repair_costs()

	if not _expect(_player.item_container.try_add_items(repair_costs), "旅行测试应该能够准备当前修复成本。"):
		return false
	var repaired := repair_interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(repaired.succeeded, "旅行前应该能够修复正式净水器。"):
		return false
	if not _expect(repair_facility.level == 1, "旅行前正式破损净水器应该已经修复。"):
		return false

	var long_run_inputs := _build_processing_items(false, 40)
	if not _expect(input.try_add_items(long_run_inputs), "地表净水器应该能够加入连续加工原料。"):
		return false
	if not _expect(processing.try_start(RECIPE_ID).succeeded, "地表净水器应该能够启动连续加工。"):
		return false
	var remaining_before_travel := processing.remaining_time

	var player_id := _player.get_instance_id()
	var camera_id := _camera_follow.get_instance_id()
	entrance.interact(_player)
	if not _expect(_is_runtime_frozen(), "手动旅行请求发出后应该同步冻结玩家控制。"):
		return false
	if not await _wait_for_region(&"world_tree_middle"):
		return false

	var middle := _host.get_node("WorldTreeMiddle") as RegionCtrl
	if not _expect_arrival(middle, &"from_root_surface"):
		return false
	if not _expect_region_inactive(root_surface):
		return false
	if not _expect(_player.get_instance_id() == player_id, "旅行不能替换永久玩家实例。"):
		return false
	if not _expect(_camera_follow.get_instance_id() == camera_id, "旅行不能替换永久相机实例。"):
		return false
	var processing_advanced := processing.remaining_time < remaining_before_travel
	processing_advanced = processing_advanced and processing.state == ProcessingComp.State.RUNNING
	if not _expect(processing_advanced, "地表隐藏期间加工时间必须继续推进。"):
		return false
	if not _expect(repair_facility.level == 1, "地表隐藏期间修复状态必须保留。"):
		return false

	processing.request_stop()
	processing._process(processing.active_duration)
	var return_passage := middle.get_node("Interactables/RootSurfaceReturn") as Node2D
	if not _expect_passage(
		return_passage,
		&"travel_point_0002",
		&"root_surface",
		&"from_world_tree_middle",
		InteractableComp.ActivationMode.MANUAL,
		GlobalConfig.InteractCmd.PRIMARY
	):
		return false
	(return_passage.get_node("MainInteractable") as InteractableComp).interact(_player)
	if not await _wait_for_region(&"root_surface"):
		return false
	if not _expect(_host.initial_region == root_surface and root_surface.is_region_active(), "返回地表必须复用初始区域实例。"):
		return false
	if not _expect_region_inactive(middle):
		return false
	if not _expect(repair_purifier.get_node("FacilityComp") == repair_facility, "修复设施实例不能在旅行后被替换。"):
		return false
	return _expect(repair_facility.level == 1 and repair_interactable.slot == &"main", "修复设施派生状态必须完整保留。")


# 通过正式夜晚升级移除北部枯根，再允许后续 AUTO 路线测试进入后山。
# 形参：无。
func _test_first_restoration_unlocks_back_mountain() -> bool:
	var root_surface := _host.initial_region
	var world_tree_root := root_surface.get_node("SetPieces/WorldTreeRoot")
	var world_tree := world_tree_root.get_node("WorldTreeCtrl") as WorldTreeCtrl
	var water := world_tree_root.get_node("WaterContainer") as ItemContainerComp
	var world_unlock := _main.get_node("ServicesRoot/WorldUnlockCtrl") as WorldUnlockCtrl
	var costs := world_tree.get_next_upgrade_costs()

	for item_id: int in costs:
		var amount: int = costs[item_id]
		if item_id == WorldTreeCtrl.WATER_ITEM_ID:
			if not _expect(water.try_add_item(item_id, amount), "旅行测试无法准备世界树升级淡水。"):
				return false
		elif not _expect(_player.item_container.try_add_item(item_id, amount), "旅行测试无法准备世界树升级材料。"):
			return false

	if not _expect(world_tree.try_submit_upgrade(_player.item_container).succeeded, "旅行测试无法提交首次世界树升级。"):
		return false
	var night_result := NightService.resolve_night()
	if not _expect(night_result.succeeded, "旅行测试无法完成首次复苏夜晚结算。"):
		return false

	await get_tree().process_frame
	if not _expect(world_unlock.is_unlocked(&"back_mountain_access"), "首次复苏没有解锁后山通路。"):
		return false
	if not _expect(not root_surface.has_node("SetPieces/BackMountainRoots"), "首次复苏没有移除后山入口枯根。"):
		return false
	if not _expect((root_surface.get_node("SetPieces/RestoredPatchVisual") as Sprite2D).visible, "首次复苏没有显示复苏地表。"):
		return false
	if not _expect((root_surface.get_node("SetPieces/RootRuinsHintVisual") as Sprite2D).visible, "首次复苏没有显示遗迹提示。"):
		return false
	return _expect(root_surface.has_node("Interactables/NorthBackMountainPassage"), "解锁只能移除枯根，不能删除旅行入口。")


# 验证地表北部和后山南部都由真实 body_entered 信号触发 AUTO 旅行。
# 形参：无。
func _test_auto_routes() -> bool:
	if not await _wait_until_travel_stops():
		return false

	var root_surface := _host.initial_region
	var north_path := "Interactables/NorthBackMountainPassage/MainInteractable"
	var north_passage := root_surface.get_node(north_path) as InteractableComp
	var auto_has_no_prompt := (
		not north_passage.is_manual_activation()
		and north_passage.get_prompt_text().is_empty()
	)
	if not _expect(auto_has_no_prompt, "自动入口不能显示手动提示。"):
		return false
	if not _test_auto_pending_revalidation(north_passage):
		return false

	var north_entries := {"count": 0}
	north_passage.body_entered.connect(
		func(body: Node2D) -> void:
			if body == _player:
				north_entries["count"] += 1
	)

	north_passage.enabled = false
	var entered_disabled_north := await _enter_auto_passage(
		north_passage,
		&"move_up",
		Vector2.DOWN
	)
	if not _expect(entered_disabled_north, "玩家应该通过真实移动进入禁用的北部入口。"):
		return false
	if not _expect(north_entries["count"] == 1, "禁用入口测试必须由真实 body_entered 触发。"):
		return false
	if not _expect(
		_host.get_active_region_id() == &"root_surface" and not _host.is_traveling(),
		"入口在延迟提交前被禁用时不得开始旅行。"
	):
		return false

	north_passage.enabled = true
	var entered_enabled_north := await _enter_auto_passage(
		north_passage,
		&"move_up",
		Vector2.DOWN
	)
	if not _expect(entered_enabled_north, "玩家应该通过真实移动重新进入启用的北部入口。"):
		return false
	if not _expect(
		north_entries["count"] == 2,
		"玩家离开后再次进入应该只新增一次物理进入事件：count=%s。" % north_entries["count"]
	):
		return false
	if not await _wait_for_region(&"back_mountain"):
		return false

	var back_mountain := _host.get_node("BackMountain") as RegionCtrl
	if not _expect_arrival(back_mountain, &"from_root_surface"):
		return false

	var south_passage_root := back_mountain.get_node("Interactables/RootSurfaceSouthExit") as Node2D
	if not _expect_passage(
		south_passage_root,
		&"travel_point_0004",
		&"root_surface",
		&"from_back_mountain",
		InteractableComp.ActivationMode.AUTO_BODY_ENTER,
		GlobalConfig.InteractCmd.AUTO
	):
		return false

	var south_passage := south_passage_root.get_node("MainInteractable") as InteractableComp
	var south_entries := {"count": 0}
	south_passage.body_entered.connect(
		func(body: Node2D) -> void:
			if body == _player:
				south_entries["count"] += 1
	)

	var entered_south := await _enter_auto_passage(
		south_passage,
		&"move_down",
		Vector2.UP
	)
	if not _expect(entered_south, "玩家应该通过真实移动进入后山南部出口。"):
		return false
	if not _expect(south_entries["count"] == 1, "后山出口必须由一次真实 body_entered 触发。"):
		return false
	if not await _wait_for_region(&"root_surface"):
		return false
	if not _expect_arrival(root_surface, &"from_back_mountain"):
		return false
	return _expect_region_inactive(back_mountain)


# 验证延迟提交时已经离开入口或已经释放的 Actor 不会启动旅行。
# passage：用于执行延迟复验的正式自动入口。
func _test_auto_pending_revalidation(passage: InteractableComp) -> bool:
	if not _expect(not passage.overlaps_body(_player), "延迟复验测试开始时玩家必须位于入口外。"):
		return false

	passage._auto_request_pending = true
	passage._pending_auto_actor = _player
	passage._commit_pending_auto_interaction()
	if not _expect(
		not _host.is_traveling() and not passage._auto_request_pending,
		"玩家在提交前离开入口时必须取消待处理旅行。"
	):
		return false

	var released_actor := PlayerCtrl.new()
	passage._auto_request_pending = true
	passage._pending_auto_actor = released_actor
	released_actor.free()
	passage._commit_pending_auto_interaction()
	return _expect(
		not _host.is_traveling()
		and not passage._auto_request_pending
		and passage._pending_auto_actor == null,
		"Actor 在提交前释放时必须清理待处理旅行。"
	)


# 先把玩家放在入口外，再通过正式移动输入走进自动入口。
# passage：需要通过真实物理重叠触发的自动入口。
# move_action：推动玩家朝入口移动的 InputMap action。
# outside_direction：入口指向测试起点的单位方向。
func _enter_auto_passage(
	passage: InteractableComp,
	move_action: StringName,
	outside_direction: Vector2
) -> bool:
	_player.velocity = Vector2.ZERO
	_player.global_position = (
		passage.global_position
		+ outside_direction.normalized() * AUTO_ENTRY_OUTSIDE_DISTANCE
	)

	var outside_confirmed := false
	for _frame_index in range(AUTO_ENTRY_MAX_PHYSICS_FRAMES):
		await get_tree().physics_frame
		await get_tree().process_frame
		if not passage.overlaps_body(_player):
			outside_confirmed = true
			break
	if not outside_confirmed:
		return false

	var entered := false
	Input.action_press(move_action)
	for _frame_index in range(AUTO_ENTRY_MAX_PHYSICS_FRAMES):
		await get_tree().physics_frame
		await get_tree().process_frame
		if passage.overlaps_body(_player):
			entered = true
			break
	Input.action_release(move_action)
	_player.velocity = Vector2.ZERO
	await get_tree().process_frame
	return entered


# 验证模态 UI 拒绝旅行、重复请求失败，并复用首次访问的区域实例。
# 形参：无。
func _test_modal_duplicate_and_cache() -> bool:
	var root_surface := _host.initial_region
	var middle := _host.get_node("WorldTreeMiddle") as RegionCtrl
	var middle_id := middle.get_instance_id()
	var source_position := _player.global_position
	var player_panel := _main.get_node("UiRoot/PlayerPanel") as PlayerPanelCtrl

	if not _expect(UiStateService.open_player_panel(_player).succeeded, "模态阻塞测试应该能够打开玩家面板。"):
		return false
	var modal_rejected := _host.request_travel(_player, &"world_tree_middle", &"from_root_surface")
	if not _expect(not modal_rejected.succeeded and not _host.is_traveling(), "模态 UI 打开时旅行必须无副作用失败。"):
		return false
	if not _expect(_player.global_position == source_position, "模态 UI 拒绝旅行不能移动玩家。"):
		return false
	if not _expect(player_panel.try_close_panel().succeeded, "模态阻塞测试应该能够安全关闭玩家面板。"):
		return false

	var invalid := _host.request_travel(_player, &"missing_region", &"missing_spawn")
	if not _expect(not invalid.succeeded and _host.get_active_region_id() == &"root_surface", "未知区域必须同步失败。"):
		return false
	var started := _host.request_travel(_player, &"world_tree_middle", &"from_root_surface")
	var duplicate := _host.request_travel(_player, &"back_mountain", &"from_root_surface")
	if not _expect(started.succeeded and not duplicate.succeeded, "旅行中第二个请求必须失败。"):
		return false
	if not _expect(_is_runtime_frozen(), "重复请求失败不能解除第一个事务的冻结状态。"):
		return false
	if not await _wait_for_region(&"world_tree_middle"):
		return false
	if not _expect((_host.get_node("WorldTreeMiddle") as RegionCtrl).get_instance_id() == middle_id, "再次访问中部必须复用缓存实例。"):
		return false

	var return_area := middle.get_node("Interactables/RootSurfaceReturn/MainInteractable") as InteractableComp
	return_area.interact(_player)
	if not await _wait_for_region(&"root_surface"):
		return false
	return _expect(_runtime_controls_restored(), "旅行完成后应该恢复输入、移动、检测和过场遮罩。")


# 验证异步阶段目标 Spawn 失效时完整回滚源区域、玩家、相机和控制状态。
# 形参：无。
func _test_async_rollback() -> bool:
	var root_surface := _host.initial_region
	var back_mountain := _host.get_node("BackMountain") as RegionCtrl
	var destination_marker := back_mountain.get_spawn(&"from_root_surface")
	var source_position := _player.global_position
	var source_facing := _player.facing_direction
	var observed := {"failures": 0}
	_host.travel_failed.connect(
		func(_region: StringName, _spawn: StringName, _reason: String) -> void: observed["failures"] += 1
	)

	var started := _host.request_travel(_player, &"back_mountain", &"from_root_surface")
	if not _expect(started.succeeded, "回滚测试应该成功启动旅行事务。"):
		return false
	destination_marker.queue_free()
	if not await _wait_until_travel_stops():
		return false
	if not _expect(observed["failures"] == 1, "异步目标失效应该发送一次 travel_failed。"):
		return false
	if not _expect(_host.get_active_region_id() == &"root_surface" and root_surface.is_region_active(), "回滚后源区域必须重新激活。"):
		return false
	if not _expect_region_inactive(back_mountain):
		return false
	var player_state_restored := _player.global_position == source_position and _player.facing_direction == source_facing
	if not _expect(player_state_restored, "回滚必须恢复玩家位置和朝向。"):
		return false
	if not _expect_camera_bound_to(root_surface):
		return false
	return _expect(_runtime_controls_restored(), "回滚后必须恢复输入、移动、检测和过场遮罩。")


# 验证淡入阶段任一永久依赖失效时，旅行事务仍会幂等失败并恢复剩余有效控制接口。
# 形参：无。
func _test_fade_in_dependency_invalidation_matrix() -> bool:
	var dependency_cases: Array[StringName] = [
		&"player",
		&"source_region",
		&"destination_region",
		&"input_ctrl",
		&"interactor",
		&"fade",
	]

	for dependency: StringName in dependency_cases:
		if not await _replace_main():
			return false

		var source_region := _host.initial_region
		var observed := {"failures": 0, "reason": ""}
		_host.travel_failed.connect(func(_region: StringName, _spawn: StringName, reason: String) -> void:
			observed["failures"] += 1
			observed["reason"] = reason
		)

		var started := _host.request_travel(_player, &"world_tree_middle", &"from_root_surface")
		if not _expect(started.succeeded, "%s 失效场景应该先成功启动旅行。" % dependency):
			return false
		if not await _wait_for_active_commit(&"world_tree_middle"):
			return false

		var destination_region := _host.get_node("WorldTreeMiddle") as RegionCtrl
		match dependency:
			&"player":
				_player.queue_free()
			&"source_region":
				source_region.queue_free()
			&"destination_region":
				destination_region.queue_free()
			&"input_ctrl":
				_input_ctrl.queue_free()
			&"interactor":
				_interactor.queue_free()
			&"fade":
				_travel_fade.queue_free()

		await get_tree().process_frame
		if not await _wait_until_travel_stops():
			return false
		var failure_reported: bool = int(observed["failures"]) == 1 and not String(observed["reason"]).is_empty()
		if not _expect(failure_reported, "%s 失效必须只发送一次明确失败。" % dependency):
			return false
		if not _expect(not _host.is_traveling(), "%s 失效后旅行锁必须解除。" % dependency):
			return false
		var input_restored := not is_instance_valid(_input_ctrl) or not bool(_input_ctrl.get("_input_blocked"))
		if not _expect(input_restored, "%s 失效后有效输入控制器必须解锁。" % dependency):
			return false
		if is_instance_valid(_player) and not _expect(_player.is_movement_enabled(), "%s 失效后有效玩家必须恢复移动。" % dependency):
			return false
		if is_instance_valid(_interactor) and not _expect(_interactor.monitoring, "%s 失效后有效 Interactor 必须恢复检测。" % dependency):
			return false
		if is_instance_valid(_travel_fade) and not _expect(not _travel_fade.visible, "%s 失效后有效 Fade 必须隐藏。" % dependency):
			return false

		var expected_region := &"world_tree_middle" if dependency == &"source_region" else &"root_surface"
		if not _expect(_host.get_active_region_id() == expected_region, "%s 失效后的最佳努力活动区域错误。" % dependency):
			return false

	return true


# 释放当前正式 Main 并创建一套全新的旅行运行时，隔离破坏性生命周期测试。
# 形参：无。
func _replace_main() -> bool:
	if is_instance_valid(_main):
		_main.free()

	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	await get_tree().process_frame
	_bind_runtime_refs()
	if not _expect(_host.initialize_new_session(7319).succeeded, "替换 Main 后应该重新初始化区域资源。"):
		return false
	return _expect(_host.get_active_region_id() == &"root_surface", "替换 Main 后应该重新进入地表区域。")


# 等待黑屏提交已经切换活动区域，但淡入事务仍未完成。
# expected_region：黑屏提交后应该成为活动状态的目标区域。
func _wait_for_active_commit(expected_region: StringName) -> bool:
	var deadline := Time.get_ticks_msec() + TRAVEL_TIMEOUT_MSEC
	while _host.is_traveling() and Time.get_ticks_msec() < deadline:
		var fade_in_started := _host.get_active_region_id() == expected_region and _interactor.monitoring
		if fade_in_started:
			return true
		await get_tree().process_frame
	return _expect(false, "旅行没有进入预期的淡入阶段。")


# 验证一个正式 TravelPassage 实例的设施身份、目的地、激活模式和 ConfigDb 路由。
# passage：准备检查的通道场景根节点。
# instance_id：当前地图实例的稳定 ID。
# destination_region：预期目标区域。
# destination_spawn：预期目标出生点。
# activation_mode：预期手动或自动激活模式。
# cmd：当前通道应该通过 ConfigDb 解析的指令。
func _expect_passage(
	passage: Node2D,
	instance_id: StringName,
	destination_region: StringName,
	destination_spawn: StringName,
	activation_mode: InteractableComp.ActivationMode,
	cmd: int
) -> bool:
	var source := passage.get_node("StaticInteractionSourceComp") as StaticInteractionSourceComp
	var travel := passage.get_node("TravelComp") as TravelComp
	var interactable := passage.get_node("MainInteractable") as InteractableComp
	var shape := passage.get_node("MainInteractable/CollisionShape2D") as CollisionShape2D
	var circle := shape.shape as CircleShape2D
	var info := ConfigDb.interaction.get_interact_info(100000, &"main", cmd)

	if not _expect(source.object_id == 100000, "旅行通道应该使用 SPECIAL 对象 ID 100000。"):
		return false
	if not _expect(source.get_interaction_object_kind() == GlobalConfig.ObjectKind.SPECIAL, "旅行通道必须解析为 SPECIAL。"):
		return false
	if not _expect(source.instance_id == instance_id, "旅行通道实例 ID 与正式装配不一致。"):
		return false
	if not _expect(travel.destination_region == destination_region, "旅行通道目标区域配置不一致。"):
		return false
	if not _expect(travel.destination_spawn == destination_spawn, "旅行通道目标 Spawn 配置不一致。"):
		return false
	if not _expect(interactable.activation_mode == activation_mode, "旅行通道激活模式配置不一致。"):
		return false
	if not _expect(interactable.slot == &"main" and interactable.action_target == travel, "旅行通道必须把 main 交给 TravelComp。"):
		return false
	if not _expect(circle != null and is_equal_approx(circle.radius, 48.0), "旅行通道应该使用半径 48 的圆形检测区。"):
		return false
	return _expect(info != null and info.action == GlobalConfig.InteractAct.TRAVEL, "旅行指令必须通过 ConfigDb 解析为 TRAVEL。")


# 验证玩家到达指定 Spawn，并采用 Marker2D 保存的朝向。
# region：当前旅行抵达的活动区域。
# spawn_id：本次旅行使用的出生点 ID。
func _expect_arrival(region: RegionCtrl, spawn_id: StringName) -> bool:
	var marker := region.get_spawn(spawn_id)
	if not _expect(is_instance_valid(marker), "目标区域缺少预期 Spawn。"):
		return false
	if not _expect(_player.global_position.is_equal_approx(marker.global_position), "玩家没有到达目标 Spawn 坐标。"):
		return false
	var expected_facing := Vector2.RIGHT.rotated(marker.global_rotation).normalized()
	if not _expect(_player.facing_direction.dot(expected_facing) > 0.999, "玩家没有采用目标 Marker 朝向。"):
		return false
	if not _expect(region.is_region_active() and region.visible, "目标区域应该处于活动和可见状态。"):
		return false
	return _expect_camera_bound_to(region)


# 验证非当前区域不渲染、不碰撞且不参与 Area2D 检测。
# region：应该被完整停用但继续保留在缓存中的区域。
func _expect_region_inactive(region: RegionCtrl) -> bool:
	if not _expect(not region.is_region_active() and not region.visible, "非当前区域应该隐藏并标记为未激活。"):
		return false
	for node: Node in region.find_children("*", "CollisionShape2D", true, false):
		if not _expect((node as CollisionShape2D).disabled, "非当前区域的 CollisionShape2D 必须停用。"):
			return false
	for node: Node in region.find_children("*", "CollisionPolygon2D", true, false):
		if not _expect((node as CollisionPolygon2D).disabled, "非当前区域的 CollisionPolygon2D 必须停用。"):
			return false
	for node: Node in region.find_children("*", "Area2D", true, false):
		var area := node as Area2D
		if not _expect(not area.monitoring and not area.monitorable, "非当前区域的 Area2D 必须停止双向检测。"):
			return false
	for node: Node in region.find_children("*", "TileMapLayer", true, false):
		if not _expect(not (node as TileMapLayer).collision_enabled, "非当前区域的 TileMapLayer 碰撞必须停用。"):
			return false
	return true


# 验证永久相机已经读取当前区域的地图尺寸。
# region：当前应该绑定到相机的活动区域。
func _expect_camera_bound_to(region: RegionCtrl) -> bool:
	var expected_size: Vector2 = region.map_layers.call("get_map_size_pixels")
	var current_size: Vector2 = _camera_follow.get("_map_size_pixels")
	return _expect(current_size == expected_size, "永久相机没有绑定当前区域 MapLayers。")


# 返回旅行同步冻结阶段是否已经阻止输入、移动和交互检测。
# 形参：无。
func _is_runtime_frozen() -> bool:
	return (
		_host.is_traveling()
		and bool(_input_ctrl.get("_input_blocked"))
		and not bool(_player.get("_movement_enabled"))
		and not _interactor.monitoring
		and _travel_fade.visible
	)


# 返回旅行完成或回滚后全部控制接口是否已经恢复。
# 形参：无。
func _runtime_controls_restored() -> bool:
	return (
		not _host.is_traveling()
		and not bool(_input_ctrl.get("_input_blocked"))
		and bool(_player.get("_movement_enabled"))
		and _interactor.monitoring
		and not _travel_fade.visible
	)


# 等待当前旅行结束，并验证最终活动区域。
# expected_region：事务完成后期望的活动区域 ID。
func _wait_for_region(expected_region: StringName) -> bool:
	if not await _wait_until_travel_stops():
		return false
	if not _expect(_host.get_active_region_id() == expected_region, "旅行结束后的活动区域不正确。"):
		return false
	return _expect(_runtime_controls_restored(), "旅行完成后运行时控制接口没有完整恢复。")


# 等待当前异步旅行结束，超时时使测试失败。
# 形参：无。
func _wait_until_travel_stops() -> bool:
	var deadline := Time.get_ticks_msec() + TRAVEL_TIMEOUT_MSEC
	while _host.is_traveling() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return _expect(not _host.is_traveling(), "区域旅行事务等待超时。")


# 按正式净水配方和设施批量倍率构建指定轮数的输入或输出物品。
# outputs：true 构建产物，false 构建原料。
# cycles：需要合并的加工轮数。
func _build_processing_items(outputs: bool, cycles: int) -> Array[ItemStack]:
	var recipe := ConfigDb.recipe.get_recipe(RECIPE_ID)
	var recipe_info := ConfigDb.facility.get_processing_recipe(11000, 1, RECIPE_ID)
	assert(recipe != null and recipe_info != null, "RegionTravelTest：正式加工配置缺失。")
	var pairs: Array[GlobalConfig.ItemPair] = recipe.outputs if outputs else recipe.inputs
	var result: Array[ItemStack] = []
	for pair: GlobalConfig.ItemPair in pairs:
		result.append(ItemStack.new(pair.id, pair.amount * recipe_info.batch_size * cycles))
	return result


# 把测试开始前残留的模态状态恢复为 NONE。
# 形参：无。
func _reset_ui_state() -> void:
	if UiStateService.is_modal_open():
		var result := UiStateService.commit_close(UiStateService.active_modal)
		assert(result.succeeded, "RegionTravelTest：清理模态状态失败。")


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
