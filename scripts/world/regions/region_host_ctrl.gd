extends Node2D
class_name RegionHostCtrl

# 永久区域控制器：独占区域目录、缓存、活动区域和完整旅行事务。

# 区域旅行完整提交后发出。
signal travel_completed(source_region: StringName, destination_region: StringName, destination_spawn: StringName)

# 区域旅行异步失败并完成回滚后发出。
signal travel_failed(destination_region: StringName, destination_spawn: StringName, reason: String)

# 一个区域角色同步完成重挂和到达定位后发出。
# actor：已经处于目标区域最终状态的角色。
# source_region：旅行前区域 ID。
# destination_region：旅行后区域 ID。
signal region_actor_travel_completed(actor: RegionActorCtrl, source_region: StringName, destination_region: StringName)

# 新区域完成解锁同步并正式进入缓存后发出。
# region：已经成功注册的区域。
signal region_registered(region: RegionCtrl)

# 正式区域或旅行入口进入运行时索引后发出。
signal region_routes_changed()

# 初始地表区域和出生点 ID。
const ROOT_SURFACE_REGION_ID: StringName = &"root_surface"
const INITIAL_SPAWN_ID: StringName = &"initial"

# Main 启动时必须预加载的嫩枝巢庭内部区域和玩家落点。
const TWIG_NEST_REGION_ID: StringName = &"twigling_nest"
const TWIG_NEST_ENTRY_SPAWN_ID: StringName = &"player_entry"

# 淡出和淡入各自使用的秒数。
const FADE_DURATION_SECONDS := 0.15

# 首次访问时可实例化的区域目录。
const REGION_SCENES: Dictionary[StringName, PackedScene] = {
	&"world_tree_middle": preload("res://scenes/world/world_tree_middle/world_tree_middle.tscn"),
	&"back_mountain": preload("res://scenes/world/back_mountain/back_mountain.tscn"),
	&"twigling_nest": preload("res://scenes/world/twigling_nest/twigling_nest.tscn"),
}

# 读档准备区域时使用的已冻结默认出生点。
const REGION_DEFAULT_SPAWNS: Dictionary[StringName, StringName] = {
	&"root_surface": &"initial",
	&"world_tree_middle": &"from_root_surface",
	&"back_mountain": &"from_root_surface",
	&"twigling_nest": &"player_entry",
}

# Main 启动时已经存在的地表区域。
@export var initial_region: RegionCtrl = null

# Main 当前会话唯一的设施身份注册表。
@export var facility_registry_ctrl: FacilityRegistryCtrl = null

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

# Main 中唯一的世界树控制器，供巢庭组合淡水和夜晚装配使用。
@export var world_tree_ctrl: WorldTreeCtrl = null

# Main 中唯一的嫩枝名册。
@export var twigling_roster_ctrl: TwiglingRosterCtrl = null

# Main 永久持有的唯一动态 NPC 名册。
@export var npc_roster_ctrl: Node = null

# 地表唯一外部巢庭的领域控制器。
@export var twig_nest_ctrl: TwigNestCtrl = null

# 已访问区域的稳定缓存。
var _regions: Dictionary[StringName, RegionCtrl] = {}

# 当前唯一活动区域。
var _active_region: RegionCtrl = null

# 当前是否存在尚未完成的旅行事务。
var _traveling := false

# 正在同步提交区域旅行的 RegionActor runtime instance ID 集合。
var _actor_travel_locks: Dictionary[int, bool] = {}

# source region_id 到允许 RegionActor 使用的正式 TravelComp 列表。
var _region_actor_passages: Dictionary = {}

# 已经进入区域路线索引的 TravelComp runtime instance ID 集合。
var _indexed_travel_components: Dictionary[int, bool] = {}

# 当前会话资源布局与刷新使用的唯一世界种子；0 表示尚未准备会话。
var _world_seed: int = 0



# 注册初始地表，绑定永久对象并同步玩家和相机。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(initial_region), "RegionHostCtrl：缺少初始区域。")
	assert(is_instance_valid(facility_registry_ctrl), "RegionHostCtrl：缺少 FacilityRegistryCtrl。")
	assert(is_instance_valid(player), "RegionHostCtrl：缺少永久玩家。")
	assert(is_instance_valid(player.collect_ctrl), "RegionHostCtrl：永久玩家缺少 PlayerCollectCtrl。")
	assert(is_instance_valid(game_input_ctrl), "RegionHostCtrl：缺少 GameInputCtrl。")
	assert(is_instance_valid(player_interactor), "RegionHostCtrl：缺少 PlayerInteractor。")
	assert(is_instance_valid(camera_follow), "RegionHostCtrl：缺少 PixelCameraFollow。")
	assert(is_instance_valid(travel_fade), "RegionHostCtrl：缺少 TravelFade。")
	assert(is_instance_valid(world_unlock_ctrl), "RegionHostCtrl：缺少 WorldUnlockCtrl。")
	assert(is_instance_valid(world_tree_ctrl), "RegionHostCtrl：缺少 WorldTreeCtrl。")
	assert(is_instance_valid(twigling_roster_ctrl), "RegionHostCtrl：缺少 TwiglingRosterCtrl。")
	assert(is_instance_valid(npc_roster_ctrl), "RegionHostCtrl：缺少 NpcRosterCtrl。")
	assert(is_instance_valid(twig_nest_ctrl), "RegionHostCtrl：缺少 TwigNestCtrl。")
	assert(initial_region.get_parent() == self, "RegionHostCtrl：初始区域必须是 RegionHost 的直接子节点。")

	var contract_error := _get_region_contract_error(initial_region, ROOT_SURFACE_REGION_ID)
	assert(contract_error.is_empty(), contract_error)

	var initial_spawn := initial_region.get_spawn(INITIAL_SPAWN_ID)
	assert(is_instance_valid(initial_spawn), "RegionHostCtrl：初始区域缺少 initial Spawn。")

	var facility_registration := facility_registry_ctrl.register_region(initial_region)
	if not facility_registration.succeeded:
		GameLog.error(GameLog.FACILITY, facility_registration.message, {"region_id": ROOT_SURFACE_REGION_ID})
		assert(facility_registration.succeeded, facility_registration.message)
		return
	var unlock_initialization := NightService.initialize_world_unlock(initial_region)
	if not unlock_initialization.succeeded:
		var unregister_result := facility_registry_ctrl.unregister_region(initial_region)
		assert(unregister_result.succeeded, "RegionHostCtrl：初始区域设施回滚失败。")
		GameLog.error(GameLog.SYSTEM, unlock_initialization.message, {"region_id": ROOT_SURFACE_REGION_ID})
		assert(unlock_initialization.succeeded, unlock_initialization.message)
		return
	var npc_contract: SystemResult = npc_roster_ctrl.call("validate_startup_contract")
	if not npc_contract.succeeded:
		var unregister_result := facility_registry_ctrl.unregister_region(initial_region)
		assert(unregister_result.succeeded, "RegionHostCtrl：NPC 合同失败后的设施回滚失败。")
		assert(npc_contract.succeeded, npc_contract.message)
		return
	var npc_reconcile: SystemResult = npc_roster_ctrl.call("reconcile_from_conditions", false)
	if not npc_reconcile.succeeded:
		var unregister_result := facility_registry_ctrl.unregister_region(initial_region)
		assert(unregister_result.succeeded, "RegionHostCtrl：NPC 回归失败后的设施回滚失败。")
		assert(npc_reconcile.succeeded, npc_reconcile.message)
		return
	var npc_sync: SystemResult = npc_roster_ctrl.call("sync_region", initial_region)
	if not npc_sync.succeeded:
		var unregister_result := facility_registry_ctrl.unregister_region(initial_region)
		assert(unregister_result.succeeded, "RegionHostCtrl：NPC 同步失败后的设施回滚失败。")
		assert(npc_sync.succeeded, npc_sync.message)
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

	var nest_region := _prepare_region(TWIG_NEST_REGION_ID, TWIG_NEST_ENTRY_SPAWN_ID, false)
	assert(is_instance_valid(nest_region), "RegionHostCtrl：嫩枝巢庭内部区域预加载失败。")
	var nest_contract := _validate_twig_nest_region(nest_region)
	assert(nest_contract.succeeded, nest_contract.message)
	var nest_binding := twig_nest_ctrl.bind_runtime(world_tree_ctrl, twigling_roster_ctrl, nest_region)
	assert(nest_binding.succeeded, nest_binding.message)
	var steward := nest_contract.changes["steward"] as TwigStewardCtrl
	var steward_binding := steward.bind_twig_nest(twig_nest_ctrl)
	assert(steward_binding.succeeded, steward_binding.message)


# 无副作用检查一次区域旅行请求。
# actor：准备旅行的永久玩家或 RegionActor。
# destination_region：目标区域稳定 ID。
# destination_spawn：目标区域出生点稳定 ID。
# travel_comp：发起请求的正式通道；RegionActor 请求必须提供。
func can_travel(
	actor: Node2D,
	destination_region: StringName,
	destination_spawn: StringName,
	travel_comp: TravelComp = null
) -> SystemResult:
	if actor is RegionActorCtrl:
		return _can_region_actor_travel(actor as RegionActorCtrl, destination_region, destination_spawn, travel_comp)
	if not is_instance_valid(actor) or actor != player:
		return SystemResult.failure("当前对象不支持区域旅行。")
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
# actor：准备旅行的永久玩家或 RegionActor。
# destination_region：目标区域稳定 ID。
# destination_spawn：目标区域出生点稳定 ID。
# travel_comp：发起请求的正式通道；RegionActor 请求必须提供。
func request_travel(
	actor: Node2D,
	destination_region: StringName,
	destination_spawn: StringName,
	travel_comp: TravelComp = null
) -> SystemResult:
	if actor is RegionActorCtrl:
		return _request_region_actor_travel(actor as RegionActorCtrl, destination_region, destination_spawn, travel_comp)
	var validation := can_travel(actor, destination_region, destination_spawn, travel_comp)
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


# 验证睡眠过渡能否把玩家放回指定正式床醒来点。
# destination_region/wake_point：正式床所属区域和醒来 Marker。
func can_relocate_player_for_sleep(destination_region: StringName, wake_point: Marker2D) -> SystemResult:
	if _traveling:
		return SystemResult.failure("区域旅行尚未结束，不能开始睡眠回床。")
	if not is_instance_valid(_active_region):
		return SystemResult.failure("当前活动区域已经失效。")
	var destination := get_registered_region(destination_region)
	if not is_instance_valid(destination):
		return SystemResult.failure("正式床所属区域尚未登记。")
	if not is_instance_valid(wake_point) or not destination.is_ancestor_of(wake_point):
		return SystemResult.failure("正式床醒来 Marker 无效。")
	if not is_instance_valid(player) or not is_instance_valid(player.collect_ctrl):
		return SystemResult.failure("睡眠回床缺少有效玩家。")
	if not is_instance_valid(camera_follow) or not is_instance_valid(player_interactor):
		return SystemResult.failure("睡眠回床缺少相机或交互检测器。")
	return SystemResult.success("睡眠回床依赖有效。", {"destination": destination})


# 在睡眠黑屏和输入锁内同步把玩家提交到正式床醒来点。
# destination_region/wake_point：已经通过预检的正式床所属区域和醒来 Marker。
func relocate_player_for_sleep(destination_region: StringName, wake_point: Marker2D) -> SystemResult:
	var validation := can_relocate_player_for_sleep(destination_region, wake_point)
	if not validation.succeeded:
		return validation
	var destination := validation.changes["destination"] as RegionCtrl
	if _active_region != destination:
		_active_region.set_region_active(false)
		destination.set_region_active(true)
		_active_region = destination
		player.collect_ctrl.bind_region_drop_ctrl(destination.region_drop_ctrl)
	player.global_position = wake_point.global_position
	player.facing_direction = Vector2.RIGHT.rotated(wake_point.global_rotation).normalized()
	player.velocity = Vector2.ZERO
	camera_follow.bind_map_layers(destination.map_layers)
	camera_follow.snap_to_target()
	return SystemResult.success("玩家已经回到正式床醒来点。")


# 无副作用检查 RegionActor 是否存在到目标区域的完整正式路线。
# actor：准备规划路线的区域角色；destination_region：目标区域 ID。
func can_route_region_actor(actor: RegionActorCtrl, destination_region: StringName) -> SystemResult:
	if not is_instance_valid(actor) or actor.actor_instance_id.is_empty():
		return SystemResult.failure("区域角色身份无效。")
	var source_region := actor.get_region_ctrl()
	if not is_instance_valid(source_region) or not _regions.has(source_region.region_id):
		return SystemResult.failure("区域角色所属区域尚未注册。")
	if source_region.region_id == destination_region:
		return SystemResult.success("区域角色已经位于目标区域。", {"route": []})
	var route := get_region_actor_route(actor, destination_region)
	if route.is_empty():
		return SystemResult.failure("区域角色没有可用的完整区域路线。", {"reason": &"REGION_ROUTE_BLOCKED"})
	return SystemResult.success("区域角色区域路线有效。", {"route": route})


# 无副作用检查两个已缓存区域之间是否存在完整正式路线。
# source_region：路线起点区域；destination_region：路线终点区域。
func can_route_regions(source_region: StringName, destination_region: StringName) -> SystemResult:
	if source_region.is_empty() or destination_region.is_empty():
		return SystemResult.failure("区域路线起点或终点无效。")
	if source_region == destination_region:
		return SystemResult.success("区域路线不需要旅行。", {"route": []})
	var route := get_region_route(source_region, destination_region)
	if route.is_empty():
		return SystemResult.failure("两个区域之间没有可用正式路线。", {"reason": &"REGION_ROUTE_BLOCKED"})
	return SystemResult.success("区域路线有效。", {"route": route})


# 按稳定入口顺序返回两个已缓存区域之间的最短正式路线。
# source_region：路线起点区域；destination_region：路线终点区域。
func get_region_route(source_region: StringName, destination_region: StringName) -> Array[TravelComp]:
	var empty: Array[TravelComp] = []
	if source_region == destination_region:
		return empty
	if not _regions.has(source_region) or not _regions.has(destination_region):
		return empty
	var queue: Array[StringName] = [source_region]
	var visited: Dictionary[StringName, bool] = {source_region: true}
	var paths: Dictionary = {source_region: []}
	while not queue.is_empty():
		var current := queue.pop_front() as StringName
		var current_path: Array = paths[current]
		for passage: TravelComp in _get_sorted_region_actor_passages(current):
			var next_region := passage.destination_region
			if visited.has(next_region) or not _regions.has(next_region):
				continue
			var next_path: Array[TravelComp] = []
			for previous: TravelComp in current_path:
				next_path.append(previous)
			next_path.append(passage)
			if next_region == destination_region:
				return next_path
			visited[next_region] = true
			paths[next_region] = next_path
			queue.append(next_region)
	return empty


# 按稳定入口顺序返回从区域角色当前位置到目标区域的最短路线。
# actor：提供当前区域的区域角色；destination_region：目标区域 ID。
func get_region_actor_route(actor: RegionActorCtrl, destination_region: StringName) -> Array[TravelComp]:
	var empty: Array[TravelComp] = []
	if not is_instance_valid(actor):
		return empty
	var source_region := actor.get_region_ctrl()
	if not is_instance_valid(source_region) or source_region.region_id == destination_region:
		return empty
	return get_region_route(source_region.region_id, destination_region)


# 无副作用检查 RegionActor 能否使用指定正式通道同步换区。
# actor：准备旅行的区域角色。
# destination_region：目标区域稳定 ID。
# destination_spawn：目标区域出生点稳定 ID。
# travel_comp：角色已经到达并通过交互预检的旅行组件。
func _can_region_actor_travel(
	actor: RegionActorCtrl,
	destination_region: StringName,
	destination_spawn: StringName,
	travel_comp: TravelComp
) -> SystemResult:
	if not is_instance_valid(actor) or actor.actor_instance_id.is_empty():
		return SystemResult.failure("区域角色身份无效。")
	if _traveling or _actor_travel_locks.has(actor.get_instance_id()):
		return SystemResult.failure("区域旅行事务正在进行。")
	if not is_instance_valid(travel_comp) or not travel_comp.allow_region_actors:
		return SystemResult.failure("当前通道不允许区域角色使用。")
	if destination_region.is_empty() or destination_spawn.is_empty():
		return SystemResult.failure("区域角色旅行目的地配置不完整。")
	if travel_comp.destination_region != destination_region or travel_comp.destination_spawn != destination_spawn:
		return SystemResult.failure("区域角色旅行请求与通道目的地不一致。")
	var source_region := actor.get_region_ctrl()
	if not is_instance_valid(source_region) or travel_comp.get_region_ctrl() != source_region:
		return SystemResult.failure("区域角色与旅行通道不属于同一区域。")
	if source_region.is_region_active() != actor.is_high_fidelity_active():
		return SystemResult.failure("区域角色高精度状态与所属区域不一致。")
	if source_region.region_id == destination_region or not has_region_definition(destination_region):
		return SystemResult.failure("区域角色旅行目的地无效。")
	var cached_destination := get_registered_region(destination_region)
	if cached_destination == null:
		return SystemResult.success("区域角色可以准备目标区域。")
	if not is_instance_valid(cached_destination.region_navigation_ctrl):
		return SystemResult.failure("目标区域缺少导航控制器。")
	if not cached_destination.region_navigation_ctrl.is_initialized():
		return SystemResult.failure("目标区域导航尚未初始化。")
	var destination_marker := cached_destination.get_spawn(destination_spawn)
	if not is_instance_valid(destination_marker):
		return SystemResult.failure("目标区域缺少指定出生点。")
	return cached_destination.region_navigation_ctrl.find_arrival_position(
		destination_marker,
		{},
		travel_comp.region_actor_arrival_radius_cells
	)


# 同步提交 RegionActor 重挂事务，不切换玩家活动区域、相机、UI 或输入。
# actor：准备旅行的区域角色。
# destination_region：目标区域稳定 ID。
# destination_spawn：目标区域出生点稳定 ID。
# travel_comp：已经通过正式交互链的通道组件。
func _request_region_actor_travel(
	actor: RegionActorCtrl,
	destination_region: StringName,
	destination_spawn: StringName,
	travel_comp: TravelComp
) -> SystemResult:
	var validation := _can_region_actor_travel(actor, destination_region, destination_spawn, travel_comp)
	if not validation.succeeded:
		return validation
	var actor_runtime_id := actor.get_instance_id()
	var source_region := actor.get_region_ctrl()
	var source_parent := actor.get_parent()
	var source_position := actor.global_position
	var source_facing := actor.get_region_actor_facing()
	var source_high_fidelity := actor.is_high_fidelity_active()
	var source_region_id := source_region.region_id
	_actor_travel_locks[actor_runtime_id] = true

	var destination := _prepare_region(destination_region, destination_spawn)
	if not is_instance_valid(destination) or not destination.region_navigation_ctrl.is_initialized():
		_actor_travel_locks.erase(actor_runtime_id)
		return SystemResult.failure("区域角色目标区域准备失败。")
	if not is_instance_valid(actor) or not is_instance_valid(source_region) or not is_instance_valid(source_parent):
		_actor_travel_locks.erase(actor_runtime_id)
		return SystemResult.failure("区域角色旅行源快照在目标准备期间失效。")
	var source_unchanged := actor.get_region_ctrl() == source_region and actor.get_parent() == source_parent
	source_unchanged = source_unchanged and source_region.is_region_active() == actor.is_high_fidelity_active()
	var passage_unchanged := is_instance_valid(travel_comp) and travel_comp.get_region_ctrl() == source_region
	passage_unchanged = passage_unchanged and travel_comp.allow_region_actors
	passage_unchanged = passage_unchanged and travel_comp.destination_region == destination_region
	passage_unchanged = passage_unchanged and travel_comp.destination_spawn == destination_spawn
	if _traveling or not source_unchanged or not passage_unchanged:
		_actor_travel_locks.erase(actor_runtime_id)
		return SystemResult.failure("区域角色旅行源状态在目标准备期间发生变化。")
	var destination_marker := destination.get_spawn(destination_spawn)
	if not is_instance_valid(destination_marker):
		_actor_travel_locks.erase(actor_runtime_id)
		return SystemResult.failure("区域角色目标区域缺少指定出生点。")
	var arrival := destination.region_navigation_ctrl.find_arrival_position(
		destination_marker,
		{},
		travel_comp.region_actor_arrival_radius_cells
	)
	if not arrival.succeeded:
		_actor_travel_locks.erase(actor_runtime_id)
		return arrival

	var result := _commit_region_actor_travel(actor, destination, destination_marker, arrival.changes["position"])
	if not result.succeeded:
		_rollback_region_actor_travel(
			actor,
			source_parent,
			source_position,
			source_facing,
			source_high_fidelity
		)
		_actor_travel_locks.erase(actor_runtime_id)
		GameLog.error(GameLog.SYSTEM, "区域角色旅行提交失败并已回滚。", {"reason": result.message})
		return result

	_actor_travel_locks.erase(actor_runtime_id)
	region_actor_travel_completed.emit(actor, source_region_id, destination.region_id)
	return SystemResult.success("区域角色旅行已经完成。", {"destination_region": String(destination.region_id)})


# 执行 RegionActor 旅行的最终重挂、定位、朝向和高精度同步。
# actor：已持有旅行锁的区域角色。
# destination：已初始化导航的目标区域。
# destination_marker：目标 Spawn Marker。
# arrival_position：预检选定的世界坐标。
func _commit_region_actor_travel(
	actor: RegionActorCtrl,
	destination: RegionCtrl,
	destination_marker: Marker2D,
	arrival_position: Vector2
) -> SystemResult:
	if actor is TwiglingCtrl:
		(actor as TwiglingCtrl).nav_ctrl.reset_after_region_travel()
	actor.reparent(destination.actors, true)
	actor.global_position = arrival_position
	actor.set_region_actor_facing(Vector2.RIGHT.rotated(destination_marker.global_rotation).normalized())
	actor.set_high_fidelity_active(destination.is_region_active())
	if actor.get_region_ctrl() != destination or actor.get_parent() != destination.actors:
		return SystemResult.failure("区域角色重挂后的区域归属无效。")
	if not destination.region_navigation_ctrl.is_world_position_walkable(actor.global_position):
		return SystemResult.failure("区域角色到达位置在提交期间失效。")
	return SystemResult.success("区域角色旅行提交完成。")


# 尽最大努力恢复失败的 RegionActor 旅行快照。
# actor：提交失败的区域角色。
# source_parent：旅行前所属区域 Actors。
# source_position：旅行前世界坐标。
# source_facing：旅行前朝向。
# source_high_fidelity：旅行前高精度状态。
func _rollback_region_actor_travel(
	actor: RegionActorCtrl,
	source_parent: Node,
	source_position: Vector2,
	source_facing: Vector2,
	source_high_fidelity: bool
) -> void:
	if not is_instance_valid(actor) or not is_instance_valid(source_parent):
		return
	if actor.get_parent() != source_parent:
		actor.reparent(source_parent, true)
	actor.global_position = source_position
	actor.set_region_actor_facing(source_facing)
	actor.set_high_fidelity_active(source_high_fidelity)
	if actor is TwiglingCtrl:
		(actor as TwiglingCtrl).nav_ctrl.reset_after_region_travel()


# 返回当前活动区域 ID。
# 形参：无。
func get_active_region_id() -> StringName:
	return _active_region.region_id if is_instance_valid(_active_region) else &""
# 为新游戏生成或接受世界种子，并初始化全部启动时已缓存区域。
# world_seed_override：测试可传入稳定非零种子；正式新游戏传 0 自动生成。
func initialize_new_session(world_seed_override: int = 0) -> SystemResult:
	if _world_seed != 0:
		return SystemResult.failure("区域会话已经准备。")
	var seed_value := world_seed_override if world_seed_override != 0 else _generate_world_seed()
	if seed_value <= 0:
		return SystemResult.failure("无法生成有效 world_seed。")
	_world_seed = seed_value
	for region: RegionCtrl in get_registered_regions():
		var navigation_result := region.region_navigation_ctrl.initialize(region)
		if not navigation_result.succeeded:
			_world_seed = 0
			return navigation_result
		var initialization := region.region_resource_ctrl.initialize_new_region(_world_seed)
		if not initialization.succeeded:
			_world_seed = 0
			return initialization
		var target_validation := region.region_navigation_ctrl.validate_region_targets()
		if not target_validation.succeeded:
			_world_seed = 0
			return target_validation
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


# 在永久解锁同步恢复后，按稳定区域顺序建立全部最终导航网格。
# 形参：无。
func initialize_navigation_for_restore() -> SystemResult:
	for region: RegionCtrl in get_registered_regions():
		if not is_instance_valid(region) or not is_instance_valid(region.region_navigation_ctrl):
			return SystemResult.failure("已访问区域缺少导航控制器。")
		var initialization := region.region_navigation_ctrl.initialize(region)
		if not initialization.succeeded:
			return SystemResult.failure("区域 %s 导航初始化失败：%s" % [region.region_id, initialization.message])
	return SystemResult.success("全部已访问区域导航已经初始化。")


# 验证全部已访问区域的 Spawn 与 TravelPoint 最终可走。
# 形参：无。
func validate_navigation_contracts() -> SystemResult:
	for region: RegionCtrl in get_registered_regions():
		if not is_instance_valid(region) or not is_instance_valid(region.region_navigation_ctrl):
			return SystemResult.failure("已访问区域缺少导航控制器。")
		var validation := region.region_navigation_ctrl.validate_region_targets()
		if not validation.succeeded:
			return SystemResult.failure("区域 %s 导航合同无效：%s" % [region.region_id, validation.message])
	return SystemResult.success("全部已访问区域导航合同有效。")


# 在最终导航上决定玩家保留保存坐标或回退到活动区域默认 Spawn。
# session_data：已经通过 can_load_save_data() 的区域会话快照。
# saved_position：玩家存档中的世界坐标。
func build_player_restore_position(session_data: Dictionary, saved_position: Vector2) -> SystemResult:
	var active_region_id := StringName(String(session_data.get("active_region_id", "")))
	var fallback_spawn_id := StringName(String(session_data.get("fallback_spawn_id", "")))
	var active_region := get_registered_region(active_region_id)
	if not is_instance_valid(active_region) or not active_region.region_navigation_ctrl.is_initialized():
		return SystemResult.failure("玩家最终区域导航尚未准备。")
	var navigation := active_region.region_navigation_ctrl
	var final_position := saved_position
	var adjusted := false
	if not active_region.contains_local_position(saved_position) or not navigation.can_use_spawn_position(saved_position):
		var fallback_spawn := active_region.get_spawn(fallback_spawn_id)
		if not is_instance_valid(fallback_spawn) or not navigation.can_use_spawn_position(fallback_spawn.global_position):
			return SystemResult.failure("玩家保存坐标失效且回退出生点不可用。")
		final_position = fallback_spawn.global_position
		adjusted = true
	return SystemResult.success("玩家恢复位置已经确定。", {
		"region": active_region,
		"position": final_position,
		"adjusted": adjusted,
	})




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
# 返回当前会话的稳定 world_seed；未初始化时为 0。
# 形参：无。
func get_world_seed() -> int:
	return _world_seed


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

	if initialize_resources:
		var navigation_result := region.region_navigation_ctrl.initialize(region)
		if not navigation_result.succeeded:
			GameLog.error(GameLog.SYSTEM, navigation_result.message, {"region_id": region_id})
			region.free()
			return null
		var initialization := region.region_resource_ctrl.initialize_new_region(_world_seed)
		if not initialization.succeeded:
			GameLog.error(GameLog.COLLECTION, initialization.message, {"region_id": region_id})
			region.free()
			return null
		var target_validation := region.region_navigation_ctrl.validate_region_targets()
		if not target_validation.succeeded:
			GameLog.error(GameLog.SYSTEM, target_validation.message, {"region_id": region_id})
			region.free()
			return null

	var facility_registration := facility_registry_ctrl.register_region(region)
	if not facility_registration.succeeded:
		GameLog.error(GameLog.FACILITY, facility_registration.message, {"region_id": region_id})
		region.free()
		return null
	if initialize_resources:
		var sync_result := world_unlock_ctrl.sync_region(region)
		if not sync_result.succeeded:
			var unregister_result := facility_registry_ctrl.unregister_region(region)
			assert(unregister_result.succeeded, "RegionHostCtrl：区域设施回滚失败。")
			GameLog.error(GameLog.SYSTEM, sync_result.message, {"region_id": region_id})
			region.free()
			return null
	var npc_sync: SystemResult = npc_roster_ctrl.call("sync_region", region)
	if not npc_sync.succeeded:
		var unregister_result := facility_registry_ctrl.unregister_region(region)
		assert(unregister_result.succeeded, "RegionHostCtrl：NPC 同步失败后的设施回滚失败。")
		GameLog.error(GameLog.SYSTEM, npc_sync.message, {"region_id": region_id})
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
	if not is_instance_valid(region.region_navigation_ctrl):
		return "区域缺少有效 RegionNavigationCtrl。"
	if region.region_navigation_ctrl.get_parent() != region:
		return "RegionNavigationCtrl 必须是区域根节点的直接子节点。"
	return ""


# 验证嫩枝巢庭内部区域的专属 Marker、唯一枝管家和返回通道合同。
# region：已经通过通用 RegionCtrl 合同并加入缓存的内部区域。
func _validate_twig_nest_region(region: RegionCtrl) -> SystemResult:
	if not is_instance_valid(region) or region.region_id != TWIG_NEST_REGION_ID:
		return SystemResult.failure("嫩枝巢庭内部区域身份无效。")
	if not is_instance_valid(region.get_spawn(TWIG_NEST_ENTRY_SPAWN_ID)):
		return SystemResult.failure("嫩枝巢庭缺少 PlayerEntry。")
	if not is_instance_valid(region.spawn_points.get_node_or_null("BirthSpawnPoint")):
		return SystemResult.failure("嫩枝巢庭缺少 BirthSpawnPoint。")
	var release_points := region.spawn_points.get_node_or_null("ReleasePoints") as Node2D
	if not is_instance_valid(release_points):
		return SystemResult.failure("嫩枝巢庭缺少 ReleasePoints。")
	var release_count := 0
	for child: Node in release_points.get_children():
		if child is Marker2D:
			release_count += 1
	if release_count == 0:
		return SystemResult.failure("嫩枝巢庭至少需要一个 ReleasePoint。")

	var stewards: Array[TwigStewardCtrl] = []
	for child: Node in region.actors.get_children():
		if child is TwigStewardCtrl:
			stewards.append(child as TwigStewardCtrl)
	if stewards.size() != 1:
		return SystemResult.failure("嫩枝巢庭必须包含唯一枝管家。")
	var return_passage := region.get_node_or_null("Interactables/RootSurfaceReturn")
	if not is_instance_valid(return_passage):
		return SystemResult.failure("嫩枝巢庭缺少地表返回通道。")
	return SystemResult.success("嫩枝巢庭内部区域合同有效。", {"steward": stewards[0]})


# 递归绑定一个区域内的全部旅行组件。
# node：当前正在检查的区域节点。
func _bind_travel_components(node: Node) -> void:
	if node is TravelComp:
		var passage := node as TravelComp
		passage.bind_region_host(self)
		var runtime_id := passage.get_instance_id()
		if not _indexed_travel_components.has(runtime_id):
			_indexed_travel_components[runtime_id] = true
			var region := passage.get_region_ctrl()
			if is_instance_valid(region) and passage.allow_region_actors:
				if not _region_actor_passages.has(region.region_id):
					_region_actor_passages[region.region_id] = []
				(_region_actor_passages[region.region_id] as Array).append(passage)
				var interactable: InteractableComp = passage.get_interactable()
				if is_instance_valid(interactable) \
					and not interactable.interaction_state_changed.is_connected(_on_region_route_availability_changed):
					interactable.interaction_state_changed.connect(_on_region_route_availability_changed)
				region_routes_changed.emit()

	for child: Node in node.get_children():
		_bind_travel_components(child)


# 返回指定区域内按稳定入口实例 ID排序的 RegionActor 旅行入口。
# region_id：入口所属源区域 ID。
func _get_sorted_region_actor_passages(region_id: StringName) -> Array[TravelComp]:
	var result: Array[TravelComp] = []
	for passage: TravelComp in (_region_actor_passages.get(region_id, []) as Array):
		if not is_instance_valid(passage) or not _is_region_actor_passage_valid(passage):
			continue
		result.append(passage)
	result.sort_custom(func(left: TravelComp, right: TravelComp) -> bool:
		var left_id := String(left.get_stable_instance_id())
		var right_id := String(right.get_stable_instance_id())
		return left_id < right_id
	)
	return result


# 验证路线边的静态交互身份、目标区域和目标出生点。
# passage：准备加入路线的正式 TravelComp。
func _is_region_actor_passage_valid(passage: TravelComp) -> bool:
	if not is_instance_valid(passage) or not passage.allow_region_actors:
		return false
	var source_region := passage.get_region_ctrl()
	var interactable: InteractableComp = passage.get_interactable()
	if not is_instance_valid(source_region) or not is_instance_valid(interactable):
		return false
	if not interactable.enabled or interactable.action_target != passage:
		return false
	if not is_instance_valid(interactable.source_comp) or not interactable.source_comp.is_interaction_source_valid():
		return false
	if passage.destination_region.is_empty() or passage.destination_spawn.is_empty():
		return false
	var destination := _regions.get(passage.destination_region) as RegionCtrl
	return is_instance_valid(destination) and destination.get_spawn(passage.destination_spawn) != null


# 正式入口可用性变化后通知任务系统重新规划路线。
# 形参：无。
func _on_region_route_availability_changed() -> void:
	region_routes_changed.emit()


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
