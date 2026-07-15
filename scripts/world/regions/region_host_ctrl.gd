extends Node2D
class_name RegionHostCtrl

# 永久区域控制器：独占区域目录、缓存、活动区域和完整旅行事务。

# 区域旅行完整提交后发出。
signal travel_completed(source_region: StringName, destination_region: StringName, destination_spawn: StringName)

# 区域旅行异步失败并完成回滚后发出。
signal travel_failed(destination_region: StringName, destination_spawn: StringName, reason: String)

# 初始地表区域和出生点 ID。
const ROOT_SURFACE_REGION_ID: StringName = &"root_surface"
const INITIAL_SPAWN_ID: StringName = &"initial"

# 淡出和淡入各自使用的秒数。
const FADE_DURATION_SECONDS := 0.15

# 首次访问时可实例化的区域目录。
const REGION_SCENES: Dictionary[StringName, PackedScene] = {
	&"world_tree_middle": preload("res://scenes/world/world_tree_middle/world_tree_middle.tscn"),
	&"back_mountain": preload("res://scenes/world/back_mountain/back_mountain.tscn"),
}

# Main 启动时已经存在的地表区域。
@export var initial_region: RegionCtrl = null

# Main 永久持有的唯一玩家。
@export var player: PlayerCtrl = null

# Main 场景级输入控制器。
@export var game_input_ctrl: GameInputCtrl = null

# 永久玩家的世界交互检测器。
@export var player_interactor: PlayerInteractor = null

# Main 永久持有的相机跟随控制器。
@export var camera_follow: PixelCameraFollow = null

# UiRoot 下覆盖全屏的黑色过渡遮罩。
@export var travel_fade: ColorRect = null

# 已访问区域的稳定缓存。
var _regions: Dictionary[StringName, RegionCtrl] = {}

# 当前唯一活动区域。
var _active_region: RegionCtrl = null

# 当前是否存在尚未完成的旅行事务。
var _traveling := false


# 注册初始地表，绑定永久对象并同步玩家和相机。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(initial_region), "RegionHostCtrl：缺少初始区域。")
	assert(is_instance_valid(player), "RegionHostCtrl：缺少永久玩家。")
	assert(is_instance_valid(player.collect_ctrl), "RegionHostCtrl：永久玩家缺少 CollectCtrl。")
	assert(is_instance_valid(game_input_ctrl), "RegionHostCtrl：缺少 GameInputCtrl。")
	assert(is_instance_valid(player_interactor), "RegionHostCtrl：缺少 PlayerInteractor。")
	assert(is_instance_valid(camera_follow), "RegionHostCtrl：缺少 PixelCameraFollow。")
	assert(is_instance_valid(travel_fade), "RegionHostCtrl：缺少 TravelFade。")
	assert(initial_region.get_parent() == self, "RegionHostCtrl：初始区域必须是 RegionHost 的直接子节点。")

	var contract_error := _get_region_contract_error(initial_region, ROOT_SURFACE_REGION_ID)
	assert(contract_error.is_empty(), contract_error)

	var initial_spawn := initial_region.get_spawn(INITIAL_SPAWN_ID)
	assert(is_instance_valid(initial_spawn), "RegionHostCtrl：初始区域缺少 initial Spawn。")

	_regions[ROOT_SURFACE_REGION_ID] = initial_region
	_active_region = initial_region
	_bind_travel_components(initial_region)
	initial_region.set_region_active(true)

	player.global_position = initial_spawn.global_position
	camera_follow.bind_target(player)
	camera_follow.bind_map_layers(initial_region.map_layers)
	camera_follow.snap_to_target()

	_set_fade_alpha(0.0)
	travel_fade.hide()


# 无副作用检查一次区域旅行请求。
# actor：准备旅行的世界对象，WT-019 当前只接受永久玩家。
# destination_region：目标区域稳定 ID。
# destination_spawn：目标区域出生点稳定 ID。
func can_travel(
	actor: Node2D,
	destination_region: StringName,
	destination_spawn: StringName
) -> SystemResult:
	if not is_instance_valid(actor) or actor != player:
		return SystemResult.failure("当前只允许永久玩家切换区域。")
	if _traveling:
		return SystemResult.failure("正在切换区域。")
	if not is_instance_valid(_active_region):
		return SystemResult.failure("当前活动区域已经失效。")
	if destination_region.is_empty() or destination_spawn.is_empty():
		return SystemResult.failure("传送目的地配置不完整。")
	if destination_region == _active_region.region_id:
		return SystemResult.failure("目标区域就是当前区域。")
	if UiStateService.is_modal_open():
		return SystemResult.failure("请先关闭当前界面。")

	if _regions.has(destination_region):
		var cached_region := _regions.get(destination_region) as RegionCtrl
		if not is_instance_valid(cached_region):
			GameLog.error(GameLog.SYSTEM, "区域缓存引用已经失效。", {"region_id": destination_region})
			return SystemResult.failure("目标区域缓存已经失效。")
		if cached_region.get_spawn(destination_spawn) == null:
			return SystemResult.failure("目标区域缺少指定出生点。")
	elif not REGION_SCENES.has(destination_region):
		return SystemResult.failure("目标区域没有登记。")

	return SystemResult.success("可以切换区域。")


# 同步准备目标、冻结玩家并启动内部异步旅行事务。
# actor：准备旅行的世界对象。
# destination_region：目标区域稳定 ID。
# destination_spawn：目标区域出生点稳定 ID。
func request_travel(
	actor: Node2D,
	destination_region: StringName,
	destination_spawn: StringName
) -> SystemResult:
	var validation := can_travel(actor, destination_region, destination_spawn)
	if not validation.succeeded:
		return validation

	var destination := _prepare_region(destination_region, destination_spawn)
	if not is_instance_valid(destination):
		return SystemResult.failure("目标区域准备失败。")

	var destination_marker := destination.get_spawn(destination_spawn)
	if not is_instance_valid(destination_marker):
		return SystemResult.failure("目标区域缺少指定出生点。")

	var source_region := _active_region
	var source_region_id := source_region.region_id
	var source_position := player.global_position
	var source_facing := player.facing_direction

	_traveling = true
	game_input_ctrl.set_input_blocked(true)
	player.set_movement_enabled(false)
	player.collect_ctrl.cancel_current("区域切换已取消采集。", false)
	player_interactor.set_detection_enabled(false)
	_set_fade_alpha(0.0)
	travel_fade.show()

	call_deferred(
		&"_run_travel_transaction",
		source_region,
		source_region_id,
		destination,
		destination_region,
		destination_spawn,
		destination_marker,
		source_position,
		source_facing
	)
	return SystemResult.success("开始区域切换。")


# 返回当前活动区域 ID。
# 形参：无。
func get_active_region_id() -> StringName:
	return _active_region.region_id if is_instance_valid(_active_region) else &""


# 返回当前是否正在执行旅行事务。
# 形参：无。
func is_traveling() -> bool:
	return _traveling


# 从缓存取得目标，或验证并缓存首次访问的区域实例。
# region_id：准备取得或创建的区域 ID。
# spawn_id：首次创建时必须存在的出生点 ID。
func _prepare_region(region_id: StringName, spawn_id: StringName) -> RegionCtrl:
	if _regions.has(region_id):
		var cached_region := _regions.get(region_id) as RegionCtrl
		if not is_instance_valid(cached_region):
			GameLog.error(GameLog.SYSTEM, "区域缓存引用已经失效。", {"region_id": region_id})
			return null
		return cached_region

	var scene := REGION_SCENES.get(region_id) as PackedScene
	if scene == null:
		return null

	var instance := scene.instantiate()
	var region := instance as RegionCtrl
	if region == null:
		GameLog.error(GameLog.SYSTEM, "区域场景根节点没有继承 RegionCtrl。", {"region_id": region_id})
		instance.free()
		return null

	var contract_error := _get_region_contract_error(region, region_id)
	if not contract_error.is_empty():
		GameLog.error(GameLog.SYSTEM, contract_error, {"region_id": region_id})
		region.free()
		return null

	add_child(region)
	region.set_region_active(false)

	if region.get_spawn(spawn_id) == null:
		GameLog.error(GameLog.SYSTEM, "目标区域缺少指定出生点。", {"region_id": region_id, "spawn_id": spawn_id})
		region.free()
		return null

	_bind_travel_components(region)
	_regions[region_id] = region
	return region


# 执行淡出、黑屏提交、物理同步和淡入。
# 各形参均为 request_travel() 同步阶段保存的稳定事务快照。
func _run_travel_transaction(
	source_region: Variant,
	source_region_id: StringName,
	destination: Variant,
	destination_region: StringName,
	destination_spawn: StringName,
	destination_marker: Variant,
	source_position: Vector2,
	source_facing: Vector2
) -> void:
	await _fade_to_alpha(1.0)

	var failure_reason := _get_transaction_error(source_region, destination, destination_marker)
	if not failure_reason.is_empty():
		await _rollback_travel(
			source_region, destination, destination_region, destination_spawn,
			source_position, source_facing, failure_reason
		)
		return

	var valid_source := source_region as RegionCtrl
	var valid_destination := destination as RegionCtrl
	var valid_marker := destination_marker as Marker2D
	valid_source.set_region_active(false)
	valid_destination.set_region_active(true)
	_active_region = valid_destination

	player.global_position = valid_marker.global_position
	player.facing_direction = Vector2.RIGHT.rotated(valid_marker.global_rotation).normalized()
	camera_follow.bind_map_layers(valid_destination.map_layers)
	camera_follow.snap_to_target()

	await get_tree().physics_frame

	failure_reason = _get_transaction_error(source_region, destination, destination_marker)
	if not failure_reason.is_empty():
		await _rollback_travel(
			source_region, destination, destination_region, destination_spawn,
			source_position, source_facing, failure_reason
		)
		return

	player_interactor.set_detection_enabled(true)
	player.suppress_interact_until_release()
	await _fade_to_alpha(0.0)
	travel_fade.hide()

	player.set_movement_enabled(true)
	game_input_ctrl.set_input_blocked(false)
	_traveling = false
	travel_completed.emit(source_region_id, destination_region, destination_spawn)


# 在异步阶段检查事务所需节点是否仍然有效。
# source_region：旅行开始时的活动区域。
# destination：已经准备并缓存的目标区域。
# destination_marker：本次到达的出生点。
func _get_transaction_error(
	source_region: Variant,
	destination: Variant,
	destination_marker: Variant
) -> String:
	if not is_instance_valid(source_region):
		return "源区域在旅行期间失效。"
	if not is_instance_valid(destination):
		return "目标区域在旅行期间失效。"
	if not is_instance_valid(destination_marker):
		return "目标出生点在旅行期间失效。"
	if not is_instance_valid(player):
		return "永久玩家在旅行期间失效。"
	if not is_instance_valid(camera_follow):
		return "永久相机在旅行期间失效。"
	if not is_instance_valid(game_input_ctrl) or not is_instance_valid(player_interactor):
		return "玩家控制接口在旅行期间失效。"
	if not is_instance_valid(travel_fade):
		return "旅行遮罩在旅行期间失效。"
	return ""


# 把异步失败的旅行恢复到源区域和源玩家状态。
# 其余形参为原事务的目标信息、玩家快照和失败原因。
func _rollback_travel(
	source_region: Variant,
	destination: Variant,
	destination_region: StringName,
	destination_spawn: StringName,
	source_position: Vector2,
	source_facing: Vector2,
	reason: String
) -> void:
	if is_instance_valid(destination):
		(destination as RegionCtrl).set_region_active(false)

	if is_instance_valid(source_region):
		var valid_source := source_region as RegionCtrl
		valid_source.set_region_active(true)
		_active_region = valid_source

	if is_instance_valid(player):
		player.global_position = source_position
		player.facing_direction = source_facing

	if is_instance_valid(camera_follow) and is_instance_valid(source_region):
		camera_follow.bind_map_layers((source_region as RegionCtrl).map_layers)
		camera_follow.snap_to_target()

	if is_instance_valid(player_interactor):
		player_interactor.set_detection_enabled(true)
	if is_instance_valid(player):
		player.suppress_interact_until_release()

	if is_instance_valid(travel_fade):
		await _fade_to_alpha(0.0)
		travel_fade.hide()

	if is_instance_valid(player):
		player.set_movement_enabled(true)
	if is_instance_valid(game_input_ctrl):
		game_input_ctrl.set_input_blocked(false)

	_traveling = false
	travel_failed.emit(destination_region, destination_spawn, reason)


# 验证区域场景根节点的静态合同。
# region：需要验证的区域根节点。
# expected_region_id：区域目录期望的稳定 ID。
func _get_region_contract_error(region: RegionCtrl, expected_region_id: StringName) -> String:
	if not is_instance_valid(region):
		return "区域实例无效。"
	if region.region_id != expected_region_id:
		return "区域场景的 region_id 与目录不一致。"
	if not is_instance_valid(region.map_layers) or not region.map_layers.has_method("get_map_size_pixels"):
		return "区域缺少有效 MapLayers。"
	if not is_instance_valid(region.actors):
		return "区域缺少 Actors。"
	if not is_instance_valid(region.spawn_points):
		return "区域缺少 SpawnPoints。"
	return ""


# 递归绑定一个区域内的全部旅行组件。
# node：当前正在检查的区域节点。
func _bind_travel_components(node: Node) -> void:
	if node is TravelComp:
		(node as TravelComp).bind_region_host(self)

	for child: Node in node.get_children():
		_bind_travel_components(child)


# 立即设置遮罩透明度，不播放 Tween。
# alpha_value：0 为透明，1 为完全黑屏。
func _set_fade_alpha(alpha_value: float) -> void:
	var fade_color := Color.BLACK
	fade_color.a = clampf(alpha_value, 0.0, 1.0)
	travel_fade.color = fade_color


# 把遮罩颜色平滑过渡到指定透明度。
# alpha_value：目标透明度，范围为 0 到 1。
func _fade_to_alpha(alpha_value: float) -> void:
	if not is_instance_valid(travel_fade):
		return

	var target_color := Color.BLACK
	target_color.a = clampf(alpha_value, 0.0, 1.0)
	travel_fade.show()

	var tween := create_tween()
	tween.tween_property(travel_fade, "color", target_color, FADE_DURATION_SECONDS)
	await tween.finished
