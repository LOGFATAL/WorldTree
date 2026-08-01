extends Node
class_name NpcNavCtrl

# 动态 NPC 导航控制器：消费正式区域 A*，并通过正式交互链提交 RegionActor 旅行。

enum State {
	IDLE,
	MOVING,
	PAUSED_INACTIVE,
}

signal navigation_completed(target: Node2D)
signal navigation_failed(target: Variant, reason: StringName)
signal navigation_cancelled(target: Variant, reason: StringName)
signal actor_travel_completed(source_region: StringName, destination_region: StringName)

const TARGET_INVALID := &"TARGET_INVALID"
const TARGET_WRONG_REGION := &"TARGET_WRONG_REGION"
const TARGET_BLOCKED := &"TARGET_BLOCKED"
const TARGET_MOVED := &"TARGET_MOVED"
const NO_PATH := &"NO_PATH"
const BLOCKED := &"BLOCKED"
const REGION_INVALID := &"REGION_INVALID"
const NAVIGATION_BUSY := &"NAVIGATION_BUSY"
const TRAVEL_NOT_ALLOWED := &"TRAVEL_NOT_ALLOWED"
const TRAVEL_FAILED := &"TRAVEL_FAILED"
const ARRIVAL_TOLERANCE := 3.0
const TARGET_MOVE_TOLERANCE := 1.0
const STUCK_WINDOW_SECONDS := 0.75
const STUCK_DISTANCE_PIXELS := 2.0

var _actor: RegionActorCtrl = null
var _state: State = State.IDLE
var _target: Node2D = null
var _target_position := Vector2.ZERO
var _path := PackedVector2Array()
var _path_index: int = 0
var _path_revision: int = 0
var _needs_replan := false
var _stuck_origin := Vector2.ZERO
var _stuck_elapsed := 0.0
var _stuck_retry_used := false
var _travel_passage: InteractableComp = null
var _travel_cmd: int = GlobalConfig.InteractCmd.PRIMARY


func _ready() -> void:
	_actor = get_parent() as RegionActorCtrl
	var required_methods := ["get_move_speed", "set_move_intent", "try_commit_inactive_pose", "get_region_ctrl"]
	assert(is_instance_valid(_actor), "NpcNavCtrl：必须直属 RegionActorCtrl。")
	for method: String in required_methods:
		assert(_actor.has_method(method), "NpcNavCtrl：直属 actor 缺少 %s。" % method)


func can_navigate_to(target: Node2D) -> SystemResult:
	if _state != State.IDLE:
		if is_instance_valid(_target) and _target == target and _travel_passage == null:
			return SystemResult.success("NPC 已经在前往同一目标。")
		return SystemResult.failure("NPC 导航正忙。", {"reason": NAVIGATION_BUSY})
	return _build_path_to(target)


func try_navigate_to(target: Node2D) -> SystemResult:
	var validation := can_navigate_to(target)
	if not validation.succeeded:
		return validation
	if _state != State.IDLE:
		return validation
	return _start_navigation(target, validation)


func can_travel_via(passage: InteractableComp) -> SystemResult:
	if _state != State.IDLE:
		if is_instance_valid(_travel_passage) and _travel_passage == passage:
			return SystemResult.success("NPC 已经在前往同一旅行入口。")
		return SystemResult.failure("NPC 导航正忙。", {"reason": NAVIGATION_BUSY})
	if not is_instance_valid(passage) or not passage.action_target is TravelComp:
		return SystemResult.failure("旅行入口无效。", {"reason": TRAVEL_NOT_ALLOWED})
	var travel := passage.action_target as TravelComp
	if not travel.allow_region_actors or not is_instance_valid(travel.region_actor_travel_point):
		return SystemResult.failure("该入口不允许区域角色使用。", {"reason": TRAVEL_NOT_ALLOWED})
	var auto_mode := passage.activation_mode == InteractableComp.ActivationMode.AUTO_BODY_ENTER
	var command := GlobalConfig.InteractCmd.AUTO if auto_mode else GlobalConfig.InteractCmd.PRIMARY
	var interaction_result := passage.check_interaction(_actor, command)
	if not interaction_result.succeeded:
		return SystemResult.failure(interaction_result.message, {"reason": TRAVEL_NOT_ALLOWED})
	return _build_path_to(travel.region_actor_travel_point)


func try_travel_via(passage: InteractableComp) -> SystemResult:
	var validation := can_travel_via(passage)
	if not validation.succeeded:
		return validation
	if _state != State.IDLE:
		return validation
	var travel := passage.action_target as TravelComp
	_travel_passage = passage
	var auto_mode := passage.activation_mode == InteractableComp.ActivationMode.AUTO_BODY_ENTER
	_travel_cmd = GlobalConfig.InteractCmd.AUTO if auto_mode else GlobalConfig.InteractCmd.PRIMARY
	return _start_navigation(travel.region_actor_travel_point, validation)


func cancel_navigation(reason: StringName) -> void:
	if _state == State.IDLE:
		if is_instance_valid(_actor):
			_actor.call("clear_move_intent")
		return
	var cancelled_target: Variant = _travel_passage if is_instance_valid(_travel_passage) else _target
	_reset_navigation()
	navigation_cancelled.emit(cancelled_target, reason)


func is_navigating() -> bool:
	return _state != State.IDLE


func advance_inactive_step(step_seconds: float) -> SystemResult:
	if not is_instance_valid(_actor) or _actor.is_high_fidelity_active():
		return SystemResult.failure("当前区域 NPC 不能执行 inactive 固定步。")
	if step_seconds <= 0.0 or is_nan(step_seconds) or is_inf(step_seconds):
		return SystemResult.failure("inactive 固定步时长无效。")
	if _state == State.IDLE:
		return SystemResult.success("当前没有待推进的导航。", {"completed": true})
	if not is_instance_valid(_target):
		_fail_navigation(TARGET_INVALID)
		return SystemResult.failure("inactive 导航目标已经失效。", {"reason": TARGET_INVALID})
	var navigation := _get_region_navigation()
	if not is_instance_valid(navigation) or not navigation.is_initialized():
		_fail_navigation(REGION_INVALID)
		return SystemResult.failure("inactive 区域导航尚未初始化。", {"reason": REGION_INVALID})
	if _state == State.MOVING:
		_state = State.PAUSED_INACTIVE
	if _needs_replan or navigation.get_revision() != _path_revision or _path.is_empty():
		if not _replan_path(true):
			return SystemResult.failure("inactive 导航路径暂时不可用。", {"reason": NO_PATH})
	var remaining_distance := float(_actor.call("get_move_speed")) * step_seconds
	while remaining_distance > 0.0 and _path_index < _path.size():
		var waypoint := _path[_path_index]
		var offset := waypoint - _actor.global_position
		var waypoint_distance := offset.length()
		if waypoint_distance <= ARRIVAL_TOLERANCE:
			_path_index += 1
			continue
		var travel_distance := minf(remaining_distance, waypoint_distance)
		var direction := offset / waypoint_distance
		var next_position := _actor.global_position + direction * travel_distance
		var commit_result := _actor.call("try_commit_inactive_pose", next_position, direction) as SystemResult
		if not commit_result.succeeded:
			_fail_navigation(BLOCKED)
			return commit_result
		remaining_distance -= travel_distance
		if travel_distance >= waypoint_distance - ARRIVAL_TOLERANCE:
			_path_index += 1
	if _path_index >= _path.size():
		_finish_navigation()
		return SystemResult.success("inactive 导航固定步已经到达目标。", {"completed": true})
	return SystemResult.success("inactive 导航固定步已经推进。", {"completed": false})


func reset_after_region_travel() -> void:
	_reset_navigation()


func _physics_process(delta: float) -> void:
	if _state == State.IDLE:
		return
	if not is_instance_valid(_actor) or not is_instance_valid(_target):
		_fail_navigation(TARGET_INVALID)
		return
	var navigation := _get_region_navigation()
	if not is_instance_valid(navigation) or not navigation.is_initialized():
		_fail_navigation(REGION_INVALID)
		return
	if not _actor.is_high_fidelity_active():
		_actor.call("clear_move_intent")
		_state = State.PAUSED_INACTIVE
		_needs_replan = true
		return
	if _state == State.PAUSED_INACTIVE:
		if not _replan_path(true):
			return
		_state = State.MOVING
	if _target.global_position.distance_to(_target_position) > TARGET_MOVE_TOLERANCE:
		_fail_navigation(TARGET_MOVED)
		return
	if _needs_replan or navigation.get_revision() != _path_revision:
		_actor.call("clear_move_intent")
		if not _replan_path(true):
			return
	if _path_index >= _path.size():
		_finish_navigation()
		return
	var waypoint := _path[_path_index]
	var distance := _actor.global_position.distance_to(waypoint)
	if distance <= ARRIVAL_TOLERANCE:
		_path_index += 1
		if _path_index >= _path.size():
			_finish_navigation()
		return
	var move_result := _actor.call("set_move_intent", (waypoint - _actor.global_position).normalized()) as SystemResult
	if not move_result.succeeded:
		_fail_navigation(BLOCKED)
		return
	_update_stuck_detection(delta)


func _build_path_to(target: Node2D) -> SystemResult:
	if not is_instance_valid(_actor) or not is_instance_valid(target):
		return SystemResult.failure("NPC 导航目标无效。", {"reason": TARGET_INVALID})
	var navigation := _get_region_navigation()
	if not is_instance_valid(navigation) or not navigation.is_initialized():
		return SystemResult.failure("NPC 所属区域导航尚未初始化。", {"reason": REGION_INVALID})
	return navigation.build_path(_actor, target)


func _start_navigation(target: Node2D, path_result: SystemResult) -> SystemResult:
	_target = target
	_target_position = target.global_position
	_path = path_result.changes["path"] as PackedVector2Array
	_path_index = 0
	_path_revision = int(path_result.changes["revision"])
	_needs_replan = false
	_stuck_origin = _actor.global_position
	_stuck_elapsed = 0.0
	_stuck_retry_used = false
	_state = State.MOVING if _actor.is_high_fidelity_active() else State.PAUSED_INACTIVE
	if _path.is_empty():
		_finish_navigation()
	return SystemResult.success("NPC 导航已经开始。")


func _replan_path(reset_stuck_retry: bool) -> bool:
	var result := _build_path_to(_target)
	if not result.succeeded:
		_fail_navigation(result.changes.get("reason", NO_PATH) as StringName)
		return false
	_path = result.changes["path"] as PackedVector2Array
	_path_index = 0
	_path_revision = int(result.changes["revision"])
	_needs_replan = false
	_stuck_origin = _actor.global_position
	_stuck_elapsed = 0.0
	if reset_stuck_retry:
		_stuck_retry_used = false
	return true


func _update_stuck_detection(delta: float) -> void:
	_stuck_elapsed += delta
	if _actor.global_position.distance_to(_stuck_origin) >= STUCK_DISTANCE_PIXELS:
		_stuck_origin = _actor.global_position
		_stuck_elapsed = 0.0
		return
	if _stuck_elapsed < STUCK_WINDOW_SECONDS:
		return
	_actor.call("clear_move_intent")
	if not _stuck_retry_used:
		_stuck_retry_used = true
		_replan_path(false)
		return
	_fail_navigation(BLOCKED)


func _finish_navigation() -> void:
	_actor.call("clear_move_intent")
	if is_instance_valid(_travel_passage):
		_submit_travel()
		return
	var completed_target := _target
	_reset_navigation()
	navigation_completed.emit(completed_target)


func _submit_travel() -> void:
	var passage := _travel_passage
	var command := _travel_cmd
	var source_region := _actor.get_region_id()
	_reset_navigation()
	if not is_instance_valid(passage):
		navigation_failed.emit(passage, TARGET_INVALID)
		return
	var validation := passage.check_interaction(_actor, command)
	if not validation.succeeded:
		navigation_failed.emit(passage, TRAVEL_NOT_ALLOWED)
		return
	var result := passage.request_interaction(_actor, command)
	if not result.succeeded:
		navigation_failed.emit(passage, TRAVEL_FAILED)
		return
	actor_travel_completed.emit(source_region, _actor.get_region_id())


func _fail_navigation(reason: StringName) -> void:
	var failed_target: Variant = _travel_passage if is_instance_valid(_travel_passage) else _target
	_reset_navigation()
	navigation_failed.emit(failed_target, reason)


func _reset_navigation() -> void:
	if is_instance_valid(_actor):
		_actor.call("clear_move_intent")
	_state = State.IDLE
	_target = null
	_target_position = Vector2.ZERO
	_path.clear()
	_path_index = 0
	_path_revision = 0
	_needs_replan = false
	_stuck_elapsed = 0.0
	_stuck_retry_used = false
	_travel_passage = null
	_travel_cmd = GlobalConfig.InteractCmd.PRIMARY


func _get_region_navigation() -> RegionNavigationCtrl:
	var region := _actor.get_region_ctrl() if is_instance_valid(_actor) else null
	return region.region_navigation_ctrl if is_instance_valid(region) else null
