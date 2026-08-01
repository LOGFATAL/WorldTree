extends Node
class_name NpcScheduleCtrl

# Main 唯一 NPC 日程所有者：编排当前目标、等待、服务、布场、离屏推进和位姿存档。

signal npc_schedule_changed(npc_id: int, plan_id: StringName, entry_index: int)
signal npc_wait_reason_changed(npc_id: int, reason: StringName)
signal npc_service_owner_changed(npc_id: int, owner: StringName)
signal npc_staging_owner_changed(npc_id: int, owner: StringName)

const SERVICE_TALK := &"TALK"
const SERVICE_TRADE := &"TRADE"
const WAIT_NONE := &""
const WAIT_UNBOUND := &"UNBOUND"
const WAIT_TARGET_REGION_UNREGISTERED := &"TARGET_REGION_UNREGISTERED"
const WAIT_LOCAL_ROUTE_BLOCKED := &"LOCAL_ROUTE_BLOCKED"
const WAIT_REGION_ROUTE_BLOCKED := &"REGION_ROUTE_BLOCKED"
const WAIT_TRAVEL_BUSY := &"TRAVEL_BUSY"
const CANCEL_SCHEDULE_CHANGED := &"SCHEDULE_CHANGED"
const CANCEL_SERVICE := &"SERVICE_ACQUIRED"
const CANCEL_STAGING := &"STAGING_APPLIED"
const INACTIVE_STEP_SECONDS := 0.5

@export var npc_roster_ctrl: NpcRosterCtrl = null
@export var region_host_ctrl: RegionHostCtrl = null
@export var game_condition_ctrl: GameConditionCtrl = null

var _states: Dictionary[int, Dictionary] = {}
var _service_owners: Dictionary[int, StringName] = {}
var _staging_owners: Dictionary[int, StringName] = {}
var _staging_targets: Dictionary[int, Dictionary] = {}
var _prepared_condition_plans: Dictionary[int, Dictionary] = {}
var _next_condition_plan_id := 1
var _inactive_accumulator := 0.0
var _initialized := false
var _motion_suspended := true
var _transaction_locked := false


func _ready() -> void:
	assert(is_instance_valid(npc_roster_ctrl), "NpcScheduleCtrl：缺少 NpcRosterCtrl。")
	assert(is_instance_valid(region_host_ctrl), "NpcScheduleCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(game_condition_ctrl), "NpcScheduleCtrl：缺少 GameConditionCtrl。")
	assert(get_parent() == npc_roster_ctrl.get_parent(), "NpcScheduleCtrl：必须与 NpcRosterCtrl 同属 ServicesRoot。")
	assert(NightService.register_npc_schedule(self), "NpcScheduleCtrl：注册到 NightService 失败。")
	npc_roster_ctrl.npc_instance_ready.connect(_on_npc_instance_ready)
	GameClockService.time_changed.connect(_on_time_changed)
	region_host_ctrl.region_registered.connect(_on_region_registered)
	region_host_ctrl.region_routes_changed.connect(_on_region_routes_changed)
	for npc_id: int in npc_roster_ctrl.get_returned_npc_ids():
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		if is_instance_valid(actor):
			_on_npc_instance_ready(npc_id, actor)


func _exit_tree() -> void:
	for npc_id: int in npc_roster_ctrl.get_returned_npc_ids():
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		if is_instance_valid(actor):
			actor.unbind_schedule_ctrl(self)
	NightService.unregister_npc_schedule(self)


func validate_startup_contract() -> SystemResult:
	if not ConfigDb.is_loaded() or ConfigDb.npc == null:
		return SystemResult.failure("NPC 日程配置尚未加载。")
	for npc_id: int in ConfigDb.npc.get_scheduled_npc_ids():
		if ConfigDb.npc.get_unlock(npc_id) == null:
			return SystemResult.failure("NPC %d 的日程没有动态名册合同。" % npc_id)
		var scene := ConfigDb.npc_scene_catalog.call("get_scene", npc_id) as PackedScene
		if scene == null:
			return SystemResult.failure("NPC %d 的日程没有 PackedScene。" % npc_id)
		var actor := scene.instantiate() as NpcActorCtrl
		if actor == null:
			return SystemResult.failure("NPC %d 的场景根节点必须是 NpcActorCtrl。" % npc_id)
		actor.free()
		var schedule := ConfigDb.npc.get_schedule(npc_id)
		for raw_plan_id: String in schedule.plans:
			for entry: Dictionary in ConfigDb.npc.get_schedule_entries(StringName(raw_plan_id)):
				var region_id := entry["region_id"] as StringName
				var spawn_id := entry["spawn_id"] as StringName
				if not region_host_ctrl.has_region_definition(region_id):
					return SystemResult.failure("NPC %d 日程引用了未知区域：%s。" % [npc_id, region_id])
				var region := region_host_ctrl.get_registered_region(region_id)
				if region != null and region.get_spawn(spawn_id) == null:
					return SystemResult.failure("NPC %d 日程引用了未知 Spawn：%s。" % [npc_id, spawn_id])
				if region != null and region.region_navigation_ctrl.is_initialized():
					var marker := region.get_spawn(spawn_id)
					if not region.region_navigation_ctrl.is_world_position_walkable(marker.global_position):
						return SystemResult.failure("NPC %d 日程 Spawn 不可走：%s。" % [npc_id, spawn_id])
	return SystemResult.success("NPC 日程启动合同有效。")


func initialize_session(emit_signals: bool = false) -> SystemResult:
	var validation := validate_startup_contract()
	if not validation.succeeded:
		return validation
	_initialized = true
	_motion_suspended = false
	var refresh := refresh_from_clock(emit_signals)
	if not refresh.succeeded:
		return refresh
	_drive_all()
	return SystemResult.success("NPC 日程会话已经初始化。")


func begin_restore() -> void:
	_motion_suspended = true
	_initialized = false
	_transaction_locked = false
	_inactive_accumulator = 0.0
	_prepared_condition_plans.clear()
	_service_owners.clear()
	_staging_owners.clear()
	_staging_targets.clear()
	_states.clear()


func finish_restore() -> SystemResult:
	var validation := validate_startup_contract()
	if not validation.succeeded:
		return validation
	_initialized = true
	_motion_suspended = false
	var refresh := refresh_from_clock(false)
	if not refresh.succeeded:
		return refresh
	_drive_all()
	return SystemResult.success("NPC 日程恢复已经完成。")


func get_current_plan_id(npc_id: int) -> StringName:
	return _states.get(npc_id, {}).get("plan_id", &"") as StringName


func get_current_entry_index(npc_id: int) -> int:
	return int(_states.get(npc_id, {}).get("entry_index", -1))


func get_wait_reason(npc_id: int) -> StringName:
	return _states.get(npc_id, {}).get("wait_reason", WAIT_UNBOUND) as StringName


func refresh_from_clock(emit_signals: bool) -> SystemResult:
	var selections: Dictionary[int, Dictionary] = {}
	for npc_id: int in ConfigDb.npc.get_scheduled_npc_ids():
		var selection := _build_selection(npc_id)
		if not selection.succeeded:
			return selection
		selections[npc_id] = selection.changes
	return _commit_selections(selections, emit_signals)


func build_condition_change_plan(
	condition_type: int,
	target_id: int,
	prospective_value: int
) -> SystemResult:
	if prospective_value < 0:
		return SystemResult.failure("NPC 日程条件预期值无效。")
	var overrides := {Vector2i(condition_type, target_id): prospective_value}
	var selections: Dictionary[int, Dictionary] = {}
	for npc_id: int in ConfigDb.npc.get_schedule_ids_by_dependency(condition_type, target_id):
		var selection := _build_selection(npc_id, overrides)
		if not selection.succeeded:
			return selection
		selections[npc_id] = selection.changes
	var plan := {
		"plan_id": _next_condition_plan_id,
		"condition_type": condition_type,
		"target_id": target_id,
		"prospective_value": prospective_value,
		"selections": selections,
	}
	_prepared_condition_plans[_next_condition_plan_id] = plan
	_next_condition_plan_id += 1
	return SystemResult.success("NPC 日程条件计划已经建立。", {"plan": plan})


func commit_condition_change_plan(plan: Dictionary) -> SystemResult:
	var plan_id := int(plan.get("plan_id", 0))
	if plan_id <= 0 or not _prepared_condition_plans.has(plan_id):
		return SystemResult.failure("NPC 日程条件计划已经失效。")
	var stored := _prepared_condition_plans[plan_id] as Dictionary
	var selections := stored["selections"] as Dictionary
	for npc_id: int in selections:
		var actual := _build_selection(npc_id)
		if not actual.succeeded or not _selection_equals(actual.changes, selections[npc_id]):
			_prepared_condition_plans.erase(plan_id)
			return SystemResult.failure("NPC 日程条件真相与预检计划不一致。")
	_prepared_condition_plans.erase(plan_id)
	return _commit_selections(selections, true)


func cancel_condition_change_plan(plan: Dictionary) -> void:
	var plan_id := int(plan.get("plan_id", 0))
	if plan_id > 0:
		_prepared_condition_plans.erase(plan_id)


func is_service_owned_by(npc_id: int, owner: StringName) -> bool:
	return _service_owners.get(npc_id, &"") == owner and not owner.is_empty()


func can_acquire_service(npc_id: int, owner: StringName) -> SystemResult:
	if owner not in [SERVICE_TALK, SERVICE_TRADE]:
		return SystemResult.failure("NPC 服务 owner 无效。")
	if not npc_roster_ctrl.is_returned(npc_id):
		return SystemResult.failure("NPC 尚未永久回归。")
	var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
	if not is_instance_valid(actor):
		return SystemResult.failure("NPC 唯一实例尚未出现。")
	var region := actor.get_region_ctrl()
	if not is_instance_valid(region) or not region.is_region_active():
		return SystemResult.failure("只能占用当前活动区域中的 NPC 服务。")
	var current := _service_owners.get(npc_id, &"") as StringName
	if not current.is_empty() and current != owner:
		return SystemResult.failure("NPC 正由其他服务占用。")
	return SystemResult.success("NPC 服务可以取得。")


func try_acquire_service(npc_id: int, owner: StringName) -> SystemResult:
	var validation := can_acquire_service(npc_id, owner)
	if not validation.succeeded:
		return validation
	if is_service_owned_by(npc_id, owner):
		return SystemResult.success("NPC 服务已经由同一 owner 持有。")
	var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
	actor.nav_ctrl.cancel_navigation(CANCEL_SERVICE)
	actor.clear_move_intent()
	_service_owners[npc_id] = owner
	npc_service_owner_changed.emit(npc_id, owner)
	return SystemResult.success("NPC 服务已经取得。")


func can_transfer_service(npc_id: int, expected_owner: StringName, new_owner: StringName) -> SystemResult:
	if expected_owner == new_owner or expected_owner.is_empty() or new_owner not in [SERVICE_TALK, SERVICE_TRADE]:
		return SystemResult.failure("NPC 服务转交 owner 无效。")
	if not is_service_owned_by(npc_id, expected_owner):
		return SystemResult.failure("NPC 服务转交的当前 owner 不匹配。")
	return SystemResult.success("NPC 服务可以原子转交。")


func try_transfer_service(npc_id: int, expected_owner: StringName, new_owner: StringName) -> SystemResult:
	var validation := can_transfer_service(npc_id, expected_owner, new_owner)
	if not validation.succeeded:
		return validation
	_service_owners[npc_id] = new_owner
	npc_service_owner_changed.emit(npc_id, new_owner)
	return SystemResult.success("NPC 服务已经原子转交。")


func can_release_service(npc_id: int, owner: StringName) -> SystemResult:
	if not is_service_owned_by(npc_id, owner):
		return SystemResult.failure("只有当前 owner 可以释放 NPC 服务。")
	return SystemResult.success("NPC 服务可以释放。")


func release_service(npc_id: int, owner: StringName) -> SystemResult:
	var validation := can_release_service(npc_id, owner)
	if not validation.succeeded:
		return validation
	_service_owners.erase(npc_id)
	npc_service_owner_changed.emit(npc_id, &"")
	if not _staging_owners.has(npc_id):
		_drive_actor(npc_id)
	return SystemResult.success("NPC 服务已经释放。")


func reset_service_owners(emit_signals: bool) -> void:
	var npc_ids: Array[int] = []
	npc_ids.assign(_service_owners.keys())
	npc_ids.sort()
	_service_owners.clear()
	if emit_signals:
		for npc_id: int in npc_ids:
			npc_service_owner_changed.emit(npc_id, &"")
	if not _motion_suspended:
		_drive_all()


func can_apply_staging(owner: StringName, targets: Array[NpcStagingTarget]) -> SystemResult:
	if owner.is_empty() or targets.is_empty() or _transaction_locked or region_host_ctrl.is_traveling():
		return SystemResult.failure("NPC 布场 owner、目标或事务状态无效。")
	var seen: Dictionary[int, bool] = {}
	var reservations: Dictionary[StringName, Dictionary] = {}
	var placements: Dictionary[int, Dictionary] = {}
	for target: NpcStagingTarget in targets:
		if target == null or target.npc_id <= 0 or seen.has(target.npc_id):
			return SystemResult.failure("NPC 布场目标包含空值、非法 ID 或重复 NPC。")
		if not npc_roster_ctrl.is_returned(target.npc_id):
			return SystemResult.failure("NPC %d 尚未永久回归。" % target.npc_id)
		var actor := npc_roster_ctrl.get_npc_actor(target.npc_id) as NpcActorCtrl
		if not is_instance_valid(actor) or _service_owners.has(target.npc_id):
			return SystemResult.failure("NPC %d 当前不能进入剧情布场。" % target.npc_id)
		var current_owner := _staging_owners.get(target.npc_id, &"") as StringName
		if not current_owner.is_empty() and current_owner != owner:
			return SystemResult.failure("NPC %d 正由其他剧情布场占用。" % target.npc_id)
		var region := region_host_ctrl.get_registered_region(target.region_id)
		if not is_instance_valid(region) or not region.region_navigation_ctrl.is_initialized():
			return SystemResult.failure("NPC %d 的剧情目标区域尚未准备。" % target.npc_id)
		var marker := region.get_spawn(target.spawn_id)
		if not is_instance_valid(marker):
			return SystemResult.failure("NPC %d 的剧情 Spawn 不存在。" % target.npc_id)
		if not reservations.has(target.region_id):
			reservations[target.region_id] = {}
		var excluded := reservations[target.region_id] as Dictionary
		var arrival := region.region_navigation_ctrl.find_arrival_position(marker, excluded, 1)
		if not arrival.succeeded:
			return SystemResult.failure("NPC %d 的剧情 Spawn 没有可用到达位置。" % target.npc_id)
		excluded[arrival.changes["cell"] as Vector2i] = true
		placements[target.npc_id] = {
			"region": region,
			"position": arrival.changes["position"],
			"facing": Vector2.RIGHT.rotated(marker.global_rotation).normalized(),
			"region_id": target.region_id,
			"spawn_id": target.spawn_id,
		}
		seen[target.npc_id] = true
	return SystemResult.success("NPC 剧情布场可以提交。", {"placements": placements})

func try_apply_staging(owner: StringName, targets: Array[NpcStagingTarget]) -> SystemResult:
	var validation := can_apply_staging(owner, targets)
	if not validation.succeeded:
		return validation
	var placements := validation.changes["placements"] as Dictionary
	if _is_same_staging(owner, placements):
		return SystemResult.success("NPC 剧情布场已经处于同一布局。")
	var previous_ids := _get_staging_ids_for_owner(owner)
	var affected: Dictionary[int, bool] = {}
	for npc_id: int in previous_ids:
		affected[npc_id] = true
	for npc_id: int in placements:
		affected[npc_id] = true
	var snapshots: Dictionary[int, Dictionary] = {}
	for npc_id: int in affected:
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		if not is_instance_valid(actor):
			return SystemResult.failure("NPC 布场提交前实例失效。")
		snapshots[npc_id] = {
			"region": actor.get_region_ctrl(),
			"position": actor.global_position,
			"facing": actor.get_region_actor_facing(),
			"owner": _staging_owners.get(npc_id, &""),
			"target": _staging_targets.get(npc_id, {}).duplicate(),
		}
	_transaction_locked = true
	for npc_id: int in affected:
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		actor.nav_ctrl.cancel_navigation(CANCEL_STAGING)
		actor.clear_move_intent()
	for npc_id: int in previous_ids:
		_staging_owners.erase(npc_id)
		_staging_targets.erase(npc_id)
	for npc_id: int in placements:
		var placement := placements[npc_id] as Dictionary
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		var commit := actor.commit_controlled_pose(
			placement["region"] as RegionCtrl,
			placement["position"] as Vector2,
			placement["facing"] as Vector2
		)
		if not commit.succeeded:
			_restore_staging_snapshots(snapshots)
			_transaction_locked = false
			return commit
		_staging_owners[npc_id] = owner
		_staging_targets[npc_id] = {
			"region_id": placement["region_id"],
			"spawn_id": placement["spawn_id"],
		}
	_transaction_locked = false
	var changed_ids: Array[int] = []
	changed_ids.assign(affected.keys())
	changed_ids.sort()
	for npc_id: int in changed_ids:
		npc_staging_owner_changed.emit(npc_id, _staging_owners.get(npc_id, &""))
		if not _staging_owners.has(npc_id):
			_drive_actor(npc_id)
	return SystemResult.success("NPC 剧情布场已经原子提交。")


func can_release_staging(owner: StringName) -> SystemResult:
	if owner.is_empty() or _transaction_locked:
		return SystemResult.failure("NPC 布场释放 owner 或事务状态无效。")
	var npc_ids := _get_staging_ids_for_owner(owner)
	if npc_ids.is_empty():
		return SystemResult.failure("指定 owner 没有持有 NPC 剧情布场。")
	for npc_id: int in npc_ids:
		if not is_instance_valid(npc_roster_ctrl.get_npc_actor(npc_id)):
			return SystemResult.failure("NPC 布场释放前实例失效。")
	return SystemResult.success("NPC 剧情布场可以释放。")


func try_release_staging(owner: StringName) -> SystemResult:
	var validation := can_release_staging(owner)
	if not validation.succeeded:
		return validation
	var npc_ids := _get_staging_ids_for_owner(owner)
	_transaction_locked = true
	for npc_id: int in npc_ids:
		_staging_owners.erase(npc_id)
		_staging_targets.erase(npc_id)
	_transaction_locked = false
	for npc_id: int in npc_ids:
		npc_staging_owner_changed.emit(npc_id, &"")
		if not _service_owners.has(npc_id):
			_drive_actor(npc_id)
	return SystemResult.success("NPC 剧情布场已经释放。")


func is_staging_owned_by(npc_id: int, owner: StringName) -> bool:
	return _staging_owners.get(npc_id, &"") == owner and not owner.is_empty()


func can_build_save_data() -> SystemResult:
	if _transaction_locked:
		return SystemResult.failure("NPC 服务或布场事务中不能保存。")
	return SystemResult.success("NPC 日程位姿可以保存。")


func get_save_data() -> Dictionary:
	var actors: Dictionary = {}
	for npc_id: int in npc_roster_ctrl.get_returned_npc_ids():
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		if not is_instance_valid(actor):
			continue
		var region := actor.get_region_ctrl()
		var facing := actor.get_region_actor_facing()
		actors[str(npc_id)] = {
			"region_id": String(region.region_id),
			"position": {"x": actor.position.x, "y": actor.position.y},
			"facing": {"x": facing.x, "y": facing.y},
		}
	return {"actors": actors}


func can_load_save_data(data: Dictionary, returned_data: Dictionary, session_data: Dictionary) -> SystemResult:
	if data.size() != 1 or not data.has("actors") or not data["actors"] is Dictionary:
		return SystemResult.failure("NPC 日程存档字段无效。")
	if not returned_data.get("returned_npc_ids") is Array:
		return SystemResult.failure("NPC 日程存档缺少名册交叉验证数据。")
	if not session_data.get("visited_region_ids") is Array:
		return SystemResult.failure("NPC 日程存档缺少区域会话交叉验证数据。")
	var returned: Dictionary[int, bool] = {}
	for raw_id: Variant in returned_data["returned_npc_ids"] as Array:
		returned[int(raw_id)] = true
	var visited: Dictionary[StringName, bool] = {}
	for raw_region: Variant in session_data["visited_region_ids"] as Array:
		visited[StringName(String(raw_region))] = true
	var actors := data["actors"] as Dictionary
	for raw_key: Variant in actors:
		if not raw_key is String or not String(raw_key).is_valid_int():
			return SystemResult.failure("NPC 日程存档包含非法 actor key。")
		var npc_id := int(String(raw_key))
		if str(npc_id) != raw_key or npc_id <= 0:
			return SystemResult.failure("NPC 日程存档 actor key 不是规范正整数。")
		if not returned.has(npc_id) or ConfigDb.npc.get_schedule(npc_id) == null:
			return SystemResult.failure("NPC 日程存档包含未知、固定或未回归 NPC。")
		if not actors[raw_key] is Dictionary:
			return SystemResult.failure("NPC 日程存档 actor 必须是 Dictionary。")
		var pose := actors[raw_key] as Dictionary
		if pose.size() != 3 or not pose.has_all(["region_id", "position", "facing"]):
			return SystemResult.failure("NPC 日程存档 actor 字段无效。")
		if not pose["region_id"] is String or not visited.has(StringName(String(pose["region_id"]))):
			return SystemResult.failure("NPC 日程存档 actor 区域未访问。")
		var position_result := _saved_vector(pose["position"], false)
		if not position_result.succeeded:
			return position_result
		var facing_result := _saved_vector(pose["facing"], true)
		if not facing_result.succeeded:
			return facing_result
	for npc_id: int in returned:
		var unlock := ConfigDb.npc.get_unlock(npc_id)
		if unlock == null or ConfigDb.npc.get_schedule(npc_id) == null:
			continue
		if visited.has(StringName(unlock.region_id)) and not actors.has(str(npc_id)):
			return SystemResult.failure("NPC 日程存档缺少已实例化 NPC %d 的真实位姿。" % npc_id)
	return SystemResult.success("NPC 日程存档结构有效。")

func load_save_data(data: Dictionary, returned_data: Dictionary, session_data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data, returned_data, session_data)
	if not validation.succeeded:
		return validation
	var fallback_count := 0
	var actors := data["actors"] as Dictionary
	var npc_ids: Array[int] = []
	for raw_key: Variant in actors:
		npc_ids.append(int(String(raw_key)))
	npc_ids.sort()
	for npc_id: int in npc_ids:
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		if not is_instance_valid(actor):
			return SystemResult.failure("NPC %d 的保存位姿没有唯一实例。" % npc_id)
		var pose := actors[str(npc_id)] as Dictionary
		var region := region_host_ctrl.get_registered_region(StringName(String(pose["region_id"])))
		if not is_instance_valid(region):
			return SystemResult.failure("NPC %d 的保存区域尚未准备。" % npc_id)
		var position := _vector_from_saved(pose["position"] as Dictionary)
		var facing := _vector_from_saved(pose["facing"] as Dictionary).normalized()
		var commit := actor.commit_controlled_pose(region, region.actors.to_global(position), facing)
		if commit.succeeded:
			continue
		var unlock := ConfigDb.npc.get_unlock(npc_id)
		var fallback_region := region_host_ctrl.get_registered_region(StringName(unlock.region_id))
		if not is_instance_valid(fallback_region):
			return SystemResult.failure("NPC %d 的回退区域尚未准备。" % npc_id)
		var marker := fallback_region.get_spawn(StringName(unlock.spawn_id))
		if not is_instance_valid(marker):
			return SystemResult.failure("NPC %d 的回退 Spawn 不存在。" % npc_id)
		var arrival := fallback_region.region_navigation_ctrl.find_arrival_position(marker, {}, 2)
		if not arrival.succeeded:
			return SystemResult.failure("NPC %d 的保存位姿和正式回退点都不可用。" % npc_id)
		var fallback := actor.commit_controlled_pose(
			fallback_region,
			arrival.changes["position"] as Vector2,
			Vector2.RIGHT.rotated(marker.global_rotation).normalized()
		)
		if not fallback.succeeded:
			return fallback
		fallback_count += 1
	return SystemResult.success("NPC 日程位姿已经静默恢复。", {"fallback_count": fallback_count})


func _process(delta: float) -> void:
	if not _initialized or _motion_suspended or _transaction_locked:
		return
	_inactive_accumulator += delta
	if _inactive_accumulator < INACTIVE_STEP_SECONDS:
		return
	_inactive_accumulator = fmod(_inactive_accumulator, INACTIVE_STEP_SECONDS)
	for npc_id: int in ConfigDb.npc.get_scheduled_npc_ids():
		if _service_owners.has(npc_id) or _staging_owners.has(npc_id):
			continue
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		if not is_instance_valid(actor):
			_set_wait_reason(npc_id, WAIT_UNBOUND, true)
			continue
		if (actor.nav_ctrl as NpcNavCtrl).is_navigating() and not actor.is_high_fidelity_active():
			var step := (actor.nav_ctrl as NpcNavCtrl).advance_inactive_step(INACTIVE_STEP_SECONDS)
			if not step.succeeded:
				_set_wait_reason(npc_id, WAIT_LOCAL_ROUTE_BLOCKED, true)
		if not (actor.nav_ctrl as NpcNavCtrl).is_navigating():
			_drive_actor(npc_id)


func _build_selection(npc_id: int, overrides: Dictionary = {}) -> SystemResult:
	var schedule := ConfigDb.npc.get_schedule(npc_id)
	if schedule == null or schedule.plans.is_empty():
		return SystemResult.failure("NPC %d 缺少合法日程。" % npc_id)
	var selected := StringName(schedule.plans[0])
	for raw_plan_id: String in schedule.plans:
		var plan := ConfigDb.npc.get_schedule_plan(StringName(raw_plan_id))
		var evaluation := game_condition_ctrl.evaluate_all(plan.conds, overrides)
		if not evaluation.succeeded:
			return SystemResult.failure("NPC %d 日程条件不可判断：%s" % [npc_id, evaluation.message])
		if bool(evaluation.changes.get("satisfied", false)):
			selected = StringName(raw_plan_id)
	var entry_index := ConfigDb.npc.get_current_entry_index(selected, GameClockService.get_total_minutes())
	if entry_index < 0:
		return SystemResult.failure("NPC %d 当前时间没有合法日程条目。" % npc_id)
	return SystemResult.success("NPC 日程选择完成。", {
		"plan_id": selected,
		"entry_index": entry_index,
	})


func _commit_selections(selections: Dictionary, emit_signals: bool) -> SystemResult:
	var changed: Array[int] = []
	var npc_ids: Array[int] = []
	npc_ids.assign(selections.keys())
	npc_ids.sort()
	for npc_id: int in npc_ids:
		var selection := selections[npc_id] as Dictionary
		var previous := _states.get(npc_id, {}) as Dictionary
		if _selection_equals(previous, selection):
			continue
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		if is_instance_valid(actor):
			actor.nav_ctrl.cancel_navigation(CANCEL_SCHEDULE_CHANGED)
		_states[npc_id] = {
			"plan_id": selection["plan_id"],
			"entry_index": selection["entry_index"],
			"wait_reason": previous.get("wait_reason", WAIT_UNBOUND),
		}
		changed.append(npc_id)
	if emit_signals:
		for npc_id: int in changed:
			npc_schedule_changed.emit(npc_id, get_current_plan_id(npc_id), get_current_entry_index(npc_id))
	if not _motion_suspended:
		for npc_id: int in npc_ids:
			_drive_actor(npc_id)
	return SystemResult.success("NPC 日程选择已经提交。")


func _selection_equals(left: Dictionary, right: Dictionary) -> bool:
	return (
		left.get("plan_id", &"") == right.get("plan_id", &"")
		and int(left.get("entry_index", -1)) == int(right.get("entry_index", -1))
	)


func _drive_all() -> void:
	for npc_id: int in ConfigDb.npc.get_scheduled_npc_ids():
		_drive_actor(npc_id)


func _drive_actor(npc_id: int) -> void:
	if _motion_suspended or _transaction_locked or _service_owners.has(npc_id) or _staging_owners.has(npc_id):
		return
	var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
	if not is_instance_valid(actor):
		_set_wait_reason(npc_id, WAIT_UNBOUND, true)
		return
	if (actor.nav_ctrl as NpcNavCtrl).is_navigating():
		return
	var entry := _get_current_entry(npc_id)
	if entry.is_empty():
		_set_wait_reason(npc_id, WAIT_LOCAL_ROUTE_BLOCKED, true)
		return
	var target_region_id := entry["region_id"] as StringName
	var target_region := region_host_ctrl.get_registered_region(target_region_id)
	if not is_instance_valid(target_region):
		_set_wait_reason(npc_id, WAIT_TARGET_REGION_UNREGISTERED, true)
		return
	var actor_region := actor.get_region_ctrl()
	if not is_instance_valid(actor_region):
		_set_wait_reason(npc_id, WAIT_UNBOUND, true)
		return
	if actor_region == target_region:
		var marker := target_region.get_spawn(entry["spawn_id"] as StringName)
		if not is_instance_valid(marker):
			_set_wait_reason(npc_id, WAIT_LOCAL_ROUTE_BLOCKED, true)
			return
		var navigation := target_region.region_navigation_ctrl
		if navigation.world_to_cell(actor.global_position) == navigation.world_to_cell(marker.global_position):
			actor.set_region_actor_facing(Vector2.RIGHT.rotated(marker.global_rotation).normalized())
			_set_wait_reason(npc_id, WAIT_NONE, true)
			return
		var navigation_result := (actor.nav_ctrl as NpcNavCtrl).try_navigate_to(marker)
		_set_wait_reason(npc_id, WAIT_NONE if navigation_result.succeeded else WAIT_LOCAL_ROUTE_BLOCKED, true)
		return
	var route := region_host_ctrl.get_region_actor_route(actor, target_region_id)
	if route.is_empty():
		_set_wait_reason(npc_id, WAIT_REGION_ROUTE_BLOCKED, true)
		return
	var passage := route[0].get_interactable()
	var travel_result := (actor.nav_ctrl as NpcNavCtrl).try_travel_via(passage)
	_set_wait_reason(npc_id, WAIT_NONE if travel_result.succeeded else WAIT_TRAVEL_BUSY, true)


func _get_current_entry(npc_id: int) -> Dictionary:
	var plan_id := get_current_plan_id(npc_id)
	var entry_index := get_current_entry_index(npc_id)
	var entries := ConfigDb.npc.get_schedule_entries(plan_id)
	return entries[entry_index] if entry_index >= 0 and entry_index < entries.size() else {}


func _set_wait_reason(npc_id: int, reason: StringName, emit_signal: bool) -> void:
	if not _states.has(npc_id):
		_states[npc_id] = {"plan_id": &"", "entry_index": -1, "wait_reason": reason}
		return
	var state := _states[npc_id] as Dictionary
	var previous := state.get("wait_reason", WAIT_UNBOUND) as StringName
	if previous == reason:
		return
	state["wait_reason"] = reason
	if emit_signal:
		npc_wait_reason_changed.emit(npc_id, reason)


func _on_npc_instance_ready(npc_id: int, actor_value: RegionActorCtrl) -> void:
	if ConfigDb.npc.get_schedule(npc_id) == null:
		return
	var actor := actor_value as NpcActorCtrl
	assert(is_instance_valid(actor), "NpcScheduleCtrl：动态日程 NPC 必须使用 NpcActorCtrl。")
	actor.bind_schedule_ctrl(self)
	if not actor.nav_ctrl.navigation_completed.is_connected(_on_navigation_completed):
		actor.nav_ctrl.navigation_completed.connect(_on_navigation_completed.bind(npc_id, actor))
		actor.nav_ctrl.navigation_failed.connect(_on_navigation_failed.bind(npc_id, actor))
		actor.nav_ctrl.actor_travel_completed.connect(_on_actor_travel_completed.bind(npc_id, actor))
		actor.tree_exiting.connect(_on_actor_tree_exiting.bind(npc_id, actor), CONNECT_ONE_SHOT)
	if not _states.has(npc_id):
		var selection := _build_selection(npc_id)
		assert(selection.succeeded, selection.message)
		_states[npc_id] = {
			"plan_id": selection.changes["plan_id"],
			"entry_index": selection.changes["entry_index"],
			"wait_reason": WAIT_UNBOUND,
		}
	if not _motion_suspended:
		_drive_actor(npc_id)


func _on_actor_tree_exiting(npc_id: int, actor: NpcActorCtrl) -> void:
	call_deferred("_verify_actor_after_tree_exit", npc_id, actor.get_instance_id())

func _verify_actor_after_tree_exit(npc_id: int, actor_instance_id: int) -> void:
	var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
	if is_instance_valid(actor) and actor.get_instance_id() != actor_instance_id:
		return
	if is_instance_valid(actor) and actor.is_inside_tree():
		var callback := _on_actor_tree_exiting.bind(npc_id, actor)
		if not actor.tree_exiting.is_connected(callback):
			actor.tree_exiting.connect(callback, CONNECT_ONE_SHOT)
		return
	_service_owners.erase(npc_id)
	_staging_owners.erase(npc_id)
	_staging_targets.erase(npc_id)
	_set_wait_reason(npc_id, WAIT_UNBOUND, false)
func _on_navigation_completed(target: Node2D, npc_id: int, actor: NpcActorCtrl) -> void:
	if npc_roster_ctrl.get_npc_actor(npc_id) != actor:
		return
	var entry := _get_current_entry(npc_id)
	var region := actor.get_region_ctrl()
	if not entry.is_empty() and is_instance_valid(region):
		var marker := region.get_spawn(entry["spawn_id"] as StringName)
		if marker == target:
			actor.set_region_actor_facing(Vector2.RIGHT.rotated(marker.global_rotation).normalized())
			_set_wait_reason(npc_id, WAIT_NONE, true)


func _on_navigation_failed(_target: Variant, reason: StringName, npc_id: int, actor: NpcActorCtrl) -> void:
	if npc_roster_ctrl.get_npc_actor(npc_id) != actor:
		return
	var wait_reason := WAIT_TRAVEL_BUSY if reason in [
		NpcNavCtrl.TRAVEL_FAILED,
		NpcNavCtrl.TRAVEL_NOT_ALLOWED,
	] else WAIT_LOCAL_ROUTE_BLOCKED
	_set_wait_reason(npc_id, wait_reason, true)


func _on_actor_travel_completed(
	_source_region: StringName,
	_destination_region: StringName,
	npc_id: int,
	actor: NpcActorCtrl
) -> void:
	if npc_roster_ctrl.get_npc_actor(npc_id) == actor:
		_drive_actor(npc_id)


func _on_time_changed(_day: int, _hour: int, _minute: int) -> void:
	if not _initialized:
		return
	var result := refresh_from_clock(true)
	if not result.succeeded:
		GameLog.error(GameLog.SYSTEM, "NPC 日程时间刷新失败。", {"reason": result.message})


func _on_region_registered(_region: RegionCtrl) -> void:
	if _initialized:
		_drive_all()


func _on_region_routes_changed() -> void:
	if _initialized:
		_drive_all()


func _get_staging_ids_for_owner(owner: StringName) -> Array[int]:
	var result: Array[int] = []
	for npc_id: int in _staging_owners:
		if _staging_owners[npc_id] == owner:
			result.append(npc_id)
	result.sort()
	return result


func _is_same_staging(owner: StringName, placements: Dictionary) -> bool:
	var current_ids := _get_staging_ids_for_owner(owner)
	var next_ids: Array[int] = []
	next_ids.assign(placements.keys())
	next_ids.sort()
	if current_ids != next_ids:
		return false
	for npc_id: int in next_ids:
		var current := _staging_targets.get(npc_id, {}) as Dictionary
		var placement := placements[npc_id] as Dictionary
		if current.get("region_id", &"") != placement["region_id"]:
			return false
		if current.get("spawn_id", &"") != placement["spawn_id"]:
			return false
	return true


func _restore_staging_snapshots(snapshots: Dictionary) -> void:
	var npc_ids: Array[int] = []
	npc_ids.assign(snapshots.keys())
	npc_ids.sort()
	for npc_id: int in npc_ids:
		_staging_owners.erase(npc_id)
		_staging_targets.erase(npc_id)
	for npc_id: int in npc_ids:
		var snapshot := snapshots[npc_id] as Dictionary
		var actor := npc_roster_ctrl.get_npc_actor(npc_id) as NpcActorCtrl
		if is_instance_valid(actor):
			actor.commit_controlled_pose(
				snapshot["region"] as RegionCtrl,
				snapshot["position"] as Vector2,
				snapshot["facing"] as Vector2
			)
		var previous_owner := snapshot["owner"] as StringName
		if not previous_owner.is_empty():
			_staging_owners[npc_id] = previous_owner
			_staging_targets[npc_id] = (snapshot["target"] as Dictionary).duplicate()
		if not _staging_owners.has(npc_id):
			_drive_actor(npc_id)

func _saved_vector(value: Variant, require_nonzero: bool) -> SystemResult:
	if not value is Dictionary:
		return SystemResult.failure("NPC 日程存档向量必须是 Dictionary。")
	var data := value as Dictionary
	if data.size() != 2 or not data.has_all(["x", "y"]):
		return SystemResult.failure("NPC 日程存档向量字段无效。")
	if not _is_finite_number(data["x"]) or not _is_finite_number(data["y"]):
		return SystemResult.failure("NPC 日程存档向量必须是有限数值。")
	var vector := Vector2(float(data["x"]), float(data["y"]))
	if require_nonzero and vector.is_zero_approx():
		return SystemResult.failure("NPC 日程存档朝向不能为零。")
	return SystemResult.success("NPC 日程存档向量有效。")


func _vector_from_saved(data: Dictionary) -> Vector2:
	return Vector2(float(data["x"]), float(data["y"]))


func _is_finite_number(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number)
