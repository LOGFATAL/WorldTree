extends Node2D
class_name RegionHostCtrl

# 永久区域控制器：独占区域目录、缓存、活动区域和完整旅行事务。

# 区域旅行完整提交后发出。
signal travel_completed(source_region: StringName, destination_region: StringName, destination_spawn: StringName)

# 区域旅行异步失败并完成回滚后发出。
signal travel_failed(destination_region: StringName, destination_spawn: StringName, reason: String)

# 新区域完成解锁同步并正式进入缓存后发出。
# region：已经成功注册的区域。
signal region_registered(region: RegionCtrl)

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

# 读档准备区域时使用的已冻结默认出生点。
const REGION_DEFAULT_SPAWNS: Dictionary[StringName, StringName] = {
	&"root_surface": &"initial",
	&"world_tree_middle": &"from_root_surface",
	&"back_mountain": &"from_root_surface",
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

# Main 永久持有的世界解锁规则控制器。
@export var world_unlock_ctrl: WorldUnlockCtrl = null

# 已访问区域的稳定缓存。
var _regions: Dictionary[StringName, RegionCtrl] = {}

# 当前唯一活动区域。
var _active_region: RegionCtrl = null

# 当前是否存在尚未完成的旅行事务。
var _traveling := false
# 当前会话资源布局与刷新使用的唯一世界种子；0 表示尚未准备会话。
var _world_seed: int = 0



# 注册初始地表，绑定永久对象并同步玩家和相机。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(initial_region), "RegionHostCtrl：缺少初始区域。")
	assert(is_instance_valid(player), "RegionHostCtrl：缺少永久玩家。")
	assert(is_instance_valid(player.collect_ctrl), "RegionHostCtrl：永久玩家缺少 PlayerCollectCtrl。")
	assert(is_instance_valid(game_input_ctrl), "RegionHostCtrl：缺少 GameInputCtrl。")
	assert(is_instance_valid(player_interactor), "RegionHostCtrl：缺少 PlayerInteractor。")
	assert(is_instance_valid(camera_follow), "RegionHostCtrl：缺少 PixelCameraFollow。")
	assert(is_instance_valid(travel_fade), "RegionHostCtrl：缺少 TravelFade。")
	assert(is_instance_valid(world_unlock_ctrl), "RegionHostCtrl：缺少 WorldUnlockCtrl。")
	assert(initial_region.get_parent() == self, "RegionHostCtrl：初始区域必须是 RegionHost 的直接子节点。")

	var contract_error := _get_region_contract_error(initial_region, ROOT_SURFACE_REGION_ID)
	assert(contract_error.is_empty(), contract_error)

	var initial_spawn := initial_region.get_spawn(INITIAL_SPAWN_ID)
	assert(is_instance_valid(initial_spawn), "RegionHostCtrl：初始区域缺少 initial Spawn。")

	var sync_result := world_unlock_ctrl.sync_region(initial_region)
	if not sync_result.succeeded:
		GameLog.error(GameLog.SYSTEM, sync_result.message, {"region_id": ROOT_SURFACE_REGION_ID})
		assert(sync_result.succeeded, sync_result.message)
		return

	_regions[ROOT_SURFACE_REGION_ID] = initial_region
	_active_region = initial_region
	_bind_travel_components(initial_region)
	initial_region.region_drop_ctrl.bind_player(player)
	player.collect_ctrl.bind_region_drop_ctrl(initial_region.region_drop_ctrl)
	initial_region.set_region_active(true)

	player.global_position = initial_spawn.global_position
	camera_follow.bind_target(player)
	camera_follow.bind_map_layers(initial_region.map_layers)
	camera_follow.snap_to_target()

	_set_fade_alpha(0.0)
	travel_fade.hide()
	region_registered.emit(initial_region)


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
	var dependency_error := _get_transaction_error(source_region, destination, destination_marker)
	if not dependency_error.is_empty():
		return SystemResult.failure("旅行运行时依赖已经失效：%s" % dependency_error)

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
# 为新游戏生成或接受世界种子，并初始化首个已访问区域。
# world_seed_override：测试可传入稳定非零种子；正式新游戏传 0 自动生成。
func initialize_new_session(world_seed_override: int = 0) -> SystemResult:
	if _world_seed != 0:
		return SystemResult.failure("区域会话已经准备。")
	var seed_value := world_seed_override if world_seed_override != 0 else _generate_world_seed()
	if seed_value <= 0:
		return SystemResult.failure("无法生成有效 world_seed。")
	_world_seed = seed_value
	var initialization := initial_region.region_resource_ctrl.initialize_new_region(_world_seed)
	if not initialization.succeeded:
		_world_seed = 0
		return initialization
	return SystemResult.success("新区域会话已经初始化。")


# 为读档会话写入保存的世界种子，并让全部已访问区域进入恢复准备状态。
# world_seed：存档 session 中的稳定非零种子。
func prepare_resource_restore(world_seed: int) -> SystemResult:
	if world_seed <= 0:
		return SystemResult.failure("存档 world_seed 无效。")
	if _world_seed != 0 and _world_seed != world_seed:
		return SystemResult.failure("区域会话 world_seed 与存档不一致。")
	_world_seed = world_seed
	for region: RegionCtrl in get_registered_regions():
		if not is_instance_valid(region) or not is_instance_valid(region.region_resource_ctrl):
			return SystemResult.failure("已访问区域缺少 RegionResourceCtrl。")
		var preparation := region.region_resource_ctrl.prepare_restore(_world_seed)
		if not preparation.succeeded:
			return SystemResult.failure("区域 %s 无法准备资源恢复：%s" % [region.region_id, preparation.message])
	return SystemResult.success("区域资源恢复环境已经准备。")




# 返回当前活动区域的唯一掉落控制器；区域失效时返回 null。
# 形参：无。
func get_active_region_drop_ctrl() -> RegionDropCtrl:
	if not is_instance_valid(_active_region) or not is_instance_valid(_active_region.region_drop_ctrl):
		return null
	return _active_region.region_drop_ctrl


# 返回当前是否正在执行旅行事务。
# 形参：无。
func is_traveling() -> bool:
	return _traveling


# 判断区域 ID 是否存在正式场景定义。
# region_id：需要查询的稳定区域 ID。
func has_region_definition(region_id: StringName) -> bool:
	return region_id == ROOT_SURFACE_REGION_ID or REGION_SCENES.has(region_id)


# 返回已经注册的区域；缓存无效或不存在时返回 null。
# region_id：需要查询的稳定区域 ID。
func get_registered_region(region_id: StringName) -> RegionCtrl:
	var candidate: Variant = _regions.get(region_id)
	return candidate as RegionCtrl if is_instance_valid(candidate) else null


# 按 region_id 升序返回全部区域，包括用于暴露失效缓存的 null。
# 形参：无。
func get_registered_regions() -> Array[RegionCtrl]:
	var region_ids: Array[StringName] = []
	for region_id: StringName in _regions:
		region_ids.append(region_id)
	region_ids.sort_custom(Callable(self, "_string_name_precedes"))

	var regions: Array[RegionCtrl] = []
	for region_id: StringName in region_ids:
		var candidate: Variant = _regions.get(region_id)
		regions.append(candidate as RegionCtrl if is_instance_valid(candidate) else null)
	return regions


# 按 region_id 文本升序返回全部已访问区域 ID。
# 形参：无。
func get_registered_region_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for region_id: StringName in _regions:
		result.append(region_id)
	result.sort_custom(Callable(self, "_string_name_precedes"))
	return result


# 返回指定区域用于读档越界回退的默认出生点 ID。
# region_id：需要查询的正式区域 ID。
func get_default_spawn_id(region_id: StringName) -> StringName:
	return REGION_DEFAULT_SPAWNS.get(region_id, &"") as StringName


# 为隐藏 Main 同步准备全部已访问区域，新增区域保持停用。
# region_ids：经过文件层验证、按文本升序排列的已访问区域 ID。
func prepare_visited_regions(region_ids: Array) -> SystemResult:
	if _traveling:
		return SystemResult.failure("旅行事务中不能准备读档区域。")
	for raw_region_id: Variant in region_ids:
		if not raw_region_id is String or String(raw_region_id).is_empty():
			return SystemResult.failure("存档包含非法区域 ID。")
		var region_id := StringName(String(raw_region_id))
		if not has_region_definition(region_id):
			return SystemResult.failure("存档区域在当前版本中没有定义。")
		var spawn_id := get_default_spawn_id(region_id)
		if spawn_id.is_empty():
			return SystemResult.failure("存档区域缺少默认出生点合同。")
		var region := get_registered_region(region_id)
		if region == null:
			region = _prepare_region(region_id, spawn_id, false)
		if not is_instance_valid(region) or not is_instance_valid(region.get_spawn(spawn_id)):
			return SystemResult.failure("存档区域准备失败。")
		if region != _active_region:
			region.set_region_active(false)
	return SystemResult.success("已访问区域已经准备完成。")


# 导出活动区域、回退出生点和稳定排序后的已访问区域。
# 形参：无。
func get_save_data() -> Dictionary:
	var active_region_id := get_active_region_id()
	return {
		"active_region_id": String(active_region_id),
		"fallback_spawn_id": String(get_default_spawn_id(active_region_id)),
		"visited_region_ids": get_registered_region_ids().map(func(id: StringName) -> String: return String(id)),
		"world_seed": _world_seed,
	}

# 无副作用地验证区域会话、回退出生点和玩家保存坐标。
# data：存档 session 分区。
# player_position：已经通过玩家领域预检的保存坐标。
func can_load_save_data(data: Dictionary, player_position: Vector2) -> SystemResult:
	if data.size() != 4 or not data.has_all(["active_region_id", "fallback_spawn_id", "visited_region_ids", "world_seed"]):
		return SystemResult.failure("区域会话存档字段无效。")
	if not data["active_region_id"] is String or not data["fallback_spawn_id"] is String:
		return SystemResult.failure("区域会话 ID 必须是 String。")
	if not data["visited_region_ids"] is Array:
		return SystemResult.failure("已访问区域必须是 Array。")

	var active_region_id := StringName(String(data["active_region_id"]))
	var fallback_spawn_id := StringName(String(data["fallback_spawn_id"]))
	var active_region := get_registered_region(active_region_id)
	if not is_instance_valid(active_region):
		return SystemResult.failure("活动区域尚未完成读档准备。")
	if not _is_saved_positive_integer(data["world_seed"]):
		return SystemResult.failure("存档 world_seed 无效。")
	if _world_seed != int(data["world_seed"]):
		return SystemResult.failure("当前区域会话 world_seed 与存档不一致。")
	if not is_instance_valid(active_region.get_spawn(fallback_spawn_id)):
		return SystemResult.failure("活动区域缺少存档指定的回退出生点。")

	var registered_ids: Array[String] = []
	for region_id: StringName in get_registered_region_ids():
		registered_ids.append(String(region_id))
	if registered_ids != data["visited_region_ids"]:
		return SystemResult.failure("已准备区域与存档 visited_region_ids 不一致。")
	if is_nan(player_position.x) or is_inf(player_position.x) or is_nan(player_position.y) or is_inf(player_position.y):
		return SystemResult.failure("玩家保存坐标不是有限数值。")
	return SystemResult.success("区域会话存档有效。")


# 静默恢复活动区域、玩家越界回退和相机边界。
# data：已经通过 can_load_save_data() 预检的 session 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data, player.position)
	if not validation.succeeded:
		return validation

	var active_region_id := StringName(String(data["active_region_id"]))
	var fallback_spawn_id := StringName(String(data["fallback_spawn_id"]))
	var active_region := get_registered_region(active_region_id)
	for region: RegionCtrl in get_registered_regions():
		region.set_region_active(region == active_region)
	_active_region = active_region
	player.collect_ctrl.bind_region_drop_ctrl(active_region.region_drop_ctrl)

	if not active_region.contains_local_position(player.position):
		var fallback_spawn := active_region.get_spawn(fallback_spawn_id)
		player.global_position = fallback_spawn.global_position
	camera_follow.bind_target(player)
	camera_follow.bind_map_layers(active_region.map_layers)
	camera_follow.snap_to_target()
	return SystemResult.success("区域会话已经恢复。")


# 从缓存取得目标，或验证并缓存首次访问的区域实例。
# region_id：准备取得或创建的区域 ID。
# spawn_id：首次创建时必须存在的出生点 ID。
# initialize_resources：true 按新游戏首次访问初始化；false 保留空状态等待读档。
func _prepare_region(region_id: StringName, spawn_id: StringName, initialize_resources: bool = true) -> RegionCtrl:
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
	region.region_drop_ctrl.bind_player(player)
	region.set_region_active(false)

	if region.get_spawn(spawn_id) == null:
		GameLog.error(GameLog.SYSTEM, "目标区域缺少指定出生点。", {"region_id": region_id, "spawn_id": spawn_id})
		region.free()
		return null

	var sync_result := world_unlock_ctrl.sync_region(region)
	if not sync_result.succeeded:
		GameLog.error(GameLog.SYSTEM, sync_result.message, {"region_id": region_id})
		region.free()
		return null

	if initialize_resources:
		var initialization := region.region_resource_ctrl.initialize_new_region(_world_seed)
		if not initialization.succeeded:
			GameLog.error(GameLog.COLLECTION, initialization.message, {"region_id": region_id})
			region.free()
			return null

	_regions[region_id] = region
	_bind_travel_components(region)
	region_registered.emit(region)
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
			source_region,
			destination,
			destination_region,
			destination_spawn,
			source_position,
			source_facing,
			failure_reason
		)
		return

	var valid_source := source_region as RegionCtrl
	var valid_destination := destination as RegionCtrl
	var valid_marker := destination_marker as Marker2D
	valid_source.set_region_active(false)
	valid_destination.set_region_active(true)
	_active_region = valid_destination
	player.collect_ctrl.bind_region_drop_ctrl(valid_destination.region_drop_ctrl)

	player.global_position = valid_marker.global_position
	player.facing_direction = Vector2.RIGHT.rotated(valid_marker.global_rotation).normalized()
	camera_follow.bind_map_layers(valid_destination.map_layers)
	camera_follow.snap_to_target()

	await get_tree().physics_frame

	failure_reason = _get_transaction_error(source_region, destination, destination_marker)
	if not failure_reason.is_empty():
		await _rollback_travel(
			source_region,
			destination,
			destination_region,
			destination_spawn,
			source_position,
			source_facing,
			failure_reason
		)
		return

	player_interactor.set_detection_enabled(true)
	game_input_ctrl.suppress_interact_until_release()
	await _fade_to_alpha(0.0)

	failure_reason = _get_transaction_error(source_region, destination, destination_marker)
	if not failure_reason.is_empty():
		await _rollback_travel(
			source_region,
			destination,
			destination_region,
			destination_spawn,
			source_position,
			source_facing,
			failure_reason
		)
		return

	_finish_travel(true, source_region_id, destination_region, destination_spawn, "")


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


# 把异步失败的旅行恢复到可用区域，并最终结束旅行事务。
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
	_restore_travel_snapshot(source_region, destination, destination_spawn, source_position, source_facing)

	await _fade_to_alpha(0.0)

	# 淡入期间区域仍可能失效，因此终结前再做一次最佳努力恢复。
	_restore_travel_snapshot(source_region, destination, destination_spawn, source_position, source_facing)
	_finish_travel(false, &"", destination_region, destination_spawn, reason)


# 尽可能恢复源区域；源区域失效时保留仍可用的目标区域。
# source_region：旅行开始时的源区域。
# destination：本次旅行准备使用的目标区域。
# destination_spawn：目标区域的到达点 ID。
# source_position：旅行开始前的玩家位置。
# source_facing：旅行开始前的玩家朝向。
func _restore_travel_snapshot(
	source_region: Variant,
	destination: Variant,
	destination_spawn: StringName,
	source_position: Vector2,
	source_facing: Vector2
) -> void:
	if is_instance_valid(source_region):
		var valid_source := source_region as RegionCtrl
		if is_instance_valid(destination):
			(destination as RegionCtrl).set_region_active(false)
		valid_source.set_region_active(true)
		_active_region = valid_source
		if is_instance_valid(player) and is_instance_valid(player.collect_ctrl):
			player.collect_ctrl.bind_region_drop_ctrl(valid_source.region_drop_ctrl)

		if is_instance_valid(player):
			player.global_position = source_position
			player.facing_direction = source_facing
		if is_instance_valid(camera_follow) and is_instance_valid(valid_source.map_layers):
			camera_follow.bind_map_layers(valid_source.map_layers)
			camera_follow.snap_to_target()
		return

	if is_instance_valid(destination):
		var valid_destination := destination as RegionCtrl
		valid_destination.set_region_active(true)
		_active_region = valid_destination
		if is_instance_valid(player) and is_instance_valid(player.collect_ctrl):
			player.collect_ctrl.bind_region_drop_ctrl(valid_destination.region_drop_ctrl)

		var fallback_marker := valid_destination.get_spawn(destination_spawn)
		if is_instance_valid(player) and is_instance_valid(fallback_marker):
			player.global_position = fallback_marker.global_position
			player.facing_direction = Vector2.RIGHT.rotated(fallback_marker.global_rotation).normalized()
		if is_instance_valid(camera_follow) and is_instance_valid(valid_destination.map_layers):
			camera_follow.bind_map_layers(valid_destination.map_layers)
			camera_follow.snap_to_target()
		return

	_active_region = null


# 幂等结束当前旅行，恢复仍然有效的控制接口并只发送一个最终信号。
# succeeded：true 发送完成信号，false 发送失败信号。
# source_region_id：成功旅行的源区域 ID。
# destination_region：本次请求的目标区域 ID。
# destination_spawn：本次请求的目标出生点 ID。
# reason：失败原因；成功时为空。
func _finish_travel(
	succeeded: bool,
	source_region_id: StringName,
	destination_region: StringName,
	destination_spawn: StringName,
	reason: String
) -> void:
	if not _traveling:
		return

	# 先解除事务锁，即使后续某个可选恢复接口异常也不会永久卡住旅行。
	_traveling = false

	if is_instance_valid(game_input_ctrl):
		game_input_ctrl.suppress_interact_until_release()
		game_input_ctrl.set_input_blocked(false)
	if is_instance_valid(player):
		player.set_movement_enabled(true)
	if is_instance_valid(player_interactor):
		player_interactor.set_detection_enabled(true)
	if is_instance_valid(travel_fade):
		_set_fade_alpha(0.0)
		travel_fade.hide()

	if succeeded:
		travel_completed.emit(source_region_id, destination_region, destination_spawn)
	else:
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
	if not is_instance_valid(region.region_unlock_ctrl):
		return "区域缺少有效 RegionUnlockCtrl。"
	if region.region_unlock_ctrl.get_parent() != region:
		return "RegionUnlockCtrl 必须是区域根节点的直接子节点。"
	if not is_instance_valid(region.region_save_ctrl):
		return "区域缺少有效 RegionSaveCtrl。"
	if region.region_save_ctrl.get_parent() != region:
		return "RegionSaveCtrl 必须是区域根节点的直接子节点。"
	if not is_instance_valid(region.region_drop_ctrl):
		return "区域缺少有效 RegionDropCtrl。"
	if region.region_drop_ctrl.get_parent() != region:
		return "RegionDropCtrl 必须是区域根节点的直接子节点。"
	if not is_instance_valid(region.region_resource_ctrl):
		return "区域缺少有效 RegionResourceCtrl。"
	if region.region_resource_ctrl.get_parent() != region:
		return "RegionResourceCtrl 必须是区域根节点的直接子节点。"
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
	if not is_instance_valid(travel_fade):
		return

	var fade_color := Color.BLACK
	fade_color.a = clampf(alpha_value, 0.0, 1.0)
	travel_fade.color = fade_color


# 把遮罩颜色平滑过渡到指定透明度。
# alpha_value：目标透明度，范围为 0 到 1。
func _fade_to_alpha(alpha_value: float) -> void:
	var fade := travel_fade
	if not is_instance_valid(fade):
		return

	var target_color := Color.BLACK
	target_color.a = clampf(alpha_value, 0.0, 1.0)
	fade.show()

	var tween := create_tween()
	tween.bind_node(fade)
	tween.tween_property(fade, "color", target_color, FADE_DURATION_SECONDS)

	# Fade 失效时仍由独立计时器唤醒旅行事务。
	await get_tree().create_timer(FADE_DURATION_SECONDS).timeout
	if is_instance_valid(fade):
		fade.color = target_color


# 按 StringName 的文本内容提供稳定字典序。
# left_id：左侧稳定 ID。
# right_id：右侧稳定 ID。
func _string_name_precedes(left_id: StringName, right_id: StringName) -> bool:
	return String(left_id) < String(right_id)

# 生成可安全写入 JSON 整数范围的非零世界种子。
# 形参：无。
func _generate_world_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi_range(1, 2147483647)


# 判断 JSON 数值是否为可安全转成 int 的严格正整数。
# value：待验证的存档数值。
func _is_saved_positive_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number > 0.0
