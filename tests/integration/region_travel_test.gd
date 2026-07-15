extends Node

# WT-019 正式 Main、四条旅行通道、区域缓存和失败回滚的集成测试。

# 测试直接实例化的正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 异步旅行事务允许使用的最长等待时间。
const TRAVEL_TIMEOUT_MSEC: int = 3000

# 正式污水净化配方 ID。
const RECIPE_ID: int = 1000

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

	if not _test_initial_contract():
		return
	if not await _test_manual_routes_and_persistent_state():
		return
	if not await _test_auto_routes():
		return
	if not await _test_modal_duplicate_and_cache():
		return
	if not await _test_async_rollback():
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
	if not _expect(_host.get_child_count() == 1, "启动时中部和后山不应该提前实例化。"):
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
		&"facility_2000_0001",
		&"world_tree_middle",
		&"from_root_surface",
		InteractableComp.ActivationMode.MANUAL,
		GlobalConfig.InteractCmd.PRIMARY
	):
		return false
	return _expect_passage(
		automatic,
		&"facility_2000_0003",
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
	var output := normal_purifier.get_node("OutputContainer") as ItemContainerComp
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
	if not _expect(output.get_total_amount() > 0 and processing.state == ProcessingComp.State.RUNNING, "地表隐藏期间加工必须继续推进。"):
		return false
	if not _expect(repair_facility.level == 1, "地表隐藏期间修复状态必须保留。"):
		return false

	processing.request_stop()
	processing._process(processing.active_duration)
	var return_passage := middle.get_node("Interactables/RootSurfaceReturn") as Node2D
	if not _expect_passage(
		return_passage,
		&"facility_2000_0002",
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


# 验证地表北部和后山南部都通过 AUTO 指令进入同一旅行链。
# 形参：无。
func _test_auto_routes() -> bool:
	var root_surface := _host.initial_region
	var north_path := "Interactables/NorthBackMountainPassage/MainInteractable"
	var north_passage := root_surface.get_node(north_path) as InteractableComp
	var auto_has_no_prompt := not north_passage.is_manual_activation() and north_passage.get_prompt_text().is_empty()
	if not _expect(auto_has_no_prompt, "自动入口不能显示手动提示。"):
		return false

	north_passage._on_body_entered(_player)
	if not await _wait_for_region(&"back_mountain"):
		return false
	var back_mountain := _host.get_node("BackMountain") as RegionCtrl
	if not _expect_arrival(back_mountain, &"from_root_surface"):
		return false
	var south_passage := back_mountain.get_node("Interactables/RootSurfaceSouthExit") as Node2D
	if not _expect_passage(
		south_passage,
		&"facility_2000_0004",
		&"root_surface",
		&"from_back_mountain",
		InteractableComp.ActivationMode.AUTO_BODY_ENTER,
		GlobalConfig.InteractCmd.AUTO
	):
		return false

	(south_passage.get_node("MainInteractable") as InteractableComp)._on_body_entered(_player)
	if not await _wait_for_region(&"root_surface"):
		return false
	if not _expect_arrival(root_surface, &"from_back_mountain"):
		return false
	return _expect_region_inactive(back_mountain)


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
	var facility := passage.get_node("FacilityComp") as FacilityComp
	var travel := passage.get_node("TravelComp") as TravelComp
	var interactable := passage.get_node("MainInteractable") as InteractableComp
	var shape := passage.get_node("MainInteractable/CollisionShape2D") as CollisionShape2D
	var circle := shape.shape as CircleShape2D
	var info := ConfigDb.facility.get_interact_info(2000, &"main", cmd)

	if not _expect(facility.facility_id == 2000 and facility.level == 1, "旅行通道应该共用 facility 2000 Lv1。"):
		return false
	if not _expect(facility.instance_id == instance_id, "旅行通道实例 ID 与正式装配不一致。"):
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
	var recipe_info := ConfigDb.facility.get_processing_recipe(1001, 1, RECIPE_ID)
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
