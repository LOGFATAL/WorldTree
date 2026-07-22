extends Node
class_name TwiglingNavCtrl

# 嫩枝导航控制器：消费区域共享 AStar 网格，并向 TwiglingCtrl 提交方向移动意图。

# 导航运行时状态；失败和取消是一次结果，不是长期状态。
enum State {
	IDLE,
	MOVING,
	PAUSED_INACTIVE,
}

# 到达普通固定目标后发出。
# target：已经到达的固定目标节点。
signal navigation_completed(target: Node2D)

# 导航失败并清除移动意图后发出。
# target：失败时保存的目标引用；目标可能已经失效。
# reason：稳定失败原因，不要求调用者解析中文消息。
signal navigation_failed(target: Variant, reason: StringName)

# 导航被上层明确取消并清除移动意图后发出。
# target：取消时保存的目标引用。
# reason：上层提供的稳定取消原因。
signal navigation_cancelled(target: Variant, reason: StringName)

# 区域角色通过正式通道完成同步旅行后发出。
# source_region：旅行前所属区域。
# destination_region：旅行后所属区域。
signal actor_travel_completed(source_region: StringName, destination_region: StringName)

# 稳定失败原因。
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

# 普通目标到达容差，单位为像素。
const ARRIVAL_TOLERANCE := 3.0

# 固定目标允许的最大位置变化，单位为像素。
const TARGET_MOVE_TOLERANCE := 1.0

# 卡住检测时间窗口，单位为秒。
const STUCK_WINDOW_SECONDS := 0.75

# 时间窗口内低于该位移视为卡住。
const STUCK_DISTANCE_PIXELS := 2.0

# 当前所属嫩枝物理控制器。
var _twigling: TwiglingCtrl = null

# 当前临时导航状态。
var _state: State = State.IDLE

# 当前固定目标；IDLE 时为 null。
var _target: Node2D = null

# 开始导航时保存的目标世界坐标。
var _target_position := Vector2.ZERO

# 当前压缩后的世界坐标路径。
var _path := PackedVector2Array()

# 当前准备到达的路径点下标。
var _path_index: int = 0

# 当前路径建立时的区域网格版本。
var _path_revision: int = 0

# inactive 或 revision 变化后是否需要重新规划。
var _needs_replan: bool = false

# 当前卡住窗口起点。
var _stuck_origin := Vector2.ZERO

# 当前卡住窗口累计时间。
var _stuck_elapsed: float = 0.0

# 当前命令是否已经使用过一次卡住重算机会。
var _stuck_retry_used: bool = false

# 当前导航是否是到达后提交旅行的命令。
var _travel_passage: InteractableComp = null

# 当前旅行入口应使用的 PRIMARY 或 AUTO 指令。
var _travel_cmd: int = GlobalConfig.InteractCmd.PRIMARY


# 节点就绪时绑定直接父级 TwiglingCtrl。
# 形参：无。
func _ready() -> void:
	_twigling = get_parent() as TwiglingCtrl
	assert(is_instance_valid(_twigling), "TwiglingNavCtrl：必须直属 TwiglingCtrl。")


# 无副作用检查当前嫩枝能否前往同区域固定目标。
# target：同一区域内的有效 Node2D 或 Marker2D。
func can_navigate_to(target: Node2D) -> SystemResult:
	if _state != State.IDLE:
		if is_instance_valid(_target) and _target == target and _travel_passage == null:
			return SystemResult.success("已经在前往同一目标。")
		return SystemResult.failure("嫩枝导航正忙。", {"reason": NAVIGATION_BUSY})
	return _build_path_to(target)


# 开始前往同区域固定目标；重复同目标请求为成功 no-op。
# target：同一区域内的有效 Node2D 或 Marker2D。
func try_navigate_to(target: Node2D) -> SystemResult:
	var validation := can_navigate_to(target)
	if not validation.succeeded:
		return validation
	if _state != State.IDLE:
		return validation
	return _start_navigation(target, validation)


# 无副作用检查一条正式 TravelPassage 能否供当前嫩枝使用。
# passage：准备使用的 InteractableComp。
func can_travel_via(passage: InteractableComp) -> SystemResult:
	if _state != State.IDLE:
		if is_instance_valid(_travel_passage) and _travel_passage == passage:
			return SystemResult.success("已经在前往同一旅行入口。")
		return SystemResult.failure("嫩枝导航正忙。", {"reason": NAVIGATION_BUSY})
	if not is_instance_valid(passage) or not passage.action_target is TravelComp:
		return SystemResult.failure("旅行入口无效。", {"reason": TRAVEL_NOT_ALLOWED})
	var travel := passage.action_target as TravelComp
	if not travel.allow_region_actors or not is_instance_valid(travel.region_actor_travel_point):
		return SystemResult.failure("该入口不允许区域角色使用。", {"reason": TRAVEL_NOT_ALLOWED})
	var auto_mode := passage.activation_mode == InteractableComp.ActivationMode.AUTO_BODY_ENTER
	var cmd := GlobalConfig.InteractCmd.AUTO if auto_mode else GlobalConfig.InteractCmd.PRIMARY
	var interaction_result := passage.check_interaction(_twigling, cmd)
	if not interaction_result.succeeded:
		return SystemResult.failure(interaction_result.message, {"reason": TRAVEL_NOT_ALLOWED})
	return _build_path_to(travel.region_actor_travel_point)


# 导航到旅行入口，并在到达后重新预检和提交正式交互链。
# passage：准备使用的 InteractableComp。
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


# 明确取消当前命令，只清除临时导航状态和移动意图。
# reason：调用者提供的稳定取消原因。
func cancel_navigation(reason: StringName) -> void:
	if _state == State.IDLE:
		return
	var cancelled_target: Variant = _travel_passage if is_instance_valid(_travel_passage) else _target
	_reset_navigation()
	navigation_cancelled.emit(cancelled_target, reason)


# 返回当前是否持有普通导航或旅行入口目标。
# 形参：无。
func is_navigating() -> bool:
	return _state != State.IDLE


# 返回当前临时导航状态。
# 形参：无。
func get_state() -> State:
	return _state


# 按一个固定离屏时间步沿当前正式 A* 路径推进一次。
# step_seconds：本次低频推进使用的秒数，不允许转换为离线收益。
func advance_inactive_step(step_seconds: float) -> SystemResult:
	if _twigling == null or _twigling.is_high_fidelity_active():
		return SystemResult.failure("当前区域小人不能执行 inactive 固定步。")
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
	var remaining_distance: float = _twigling.get_move_speed() * step_seconds
	while remaining_distance > 0.0 and _path_index < _path.size():
		var waypoint := _path[_path_index]
		var offset := waypoint - _twigling.global_position
		var waypoint_distance := offset.length()
		if waypoint_distance <= ARRIVAL_TOLERANCE:
			_path_index += 1
			continue
		var travel_distance := minf(remaining_distance, waypoint_distance)
		var direction := offset / waypoint_distance
		var next_position := _twigling.global_position + direction * travel_distance
		var commit_result: SystemResult = _twigling.try_commit_inactive_pose(next_position, direction)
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


# 区域旅行重挂后清除旧路径，并保持 IDLE。
# 形参：无。
func reset_after_region_travel() -> void:
	_reset_navigation()


# 每个物理帧执行暂停、revision 重算、路径跟随和卡住检测。
# delta：Godot 传入的物理帧间隔。
func _physics_process(delta: float) -> void:
	if _state == State.IDLE:
		return
	if not is_instance_valid(_twigling) or not is_instance_valid(_target):
		_fail_navigation(TARGET_INVALID)
		return
	var navigation := _get_region_navigation()
	if not is_instance_valid(navigation) or not navigation.is_initialized():
		_fail_navigation(REGION_INVALID)
		return
	if not _twigling.is_high_fidelity_active():
		_twigling.clear_move_intent()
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
		_twigling.clear_move_intent()
		if not _replan_path(true):
			return
	if _path_index >= _path.size():
		_finish_navigation()
		return
	var waypoint := _path[_path_index]
	var distance := _twigling.global_position.distance_to(waypoint)
	if distance <= ARRIVAL_TOLERANCE:
		_path_index += 1
		if _path_index >= _path.size():
			_finish_navigation()
		return
	var move_result := _twigling.set_move_intent((waypoint - _twigling.global_position).normalized())
	if not move_result.succeeded:
		_fail_navigation(BLOCKED)
		return
	_update_stuck_detection(delta)


# 验证目标并建立路径结果。
# target：准备查询的固定同区域目标。
func _build_path_to(target: Node2D) -> SystemResult:
	if not is_instance_valid(_twigling) or not is_instance_valid(target):
		return SystemResult.failure("导航目标无效。", {"reason": TARGET_INVALID})
	var navigation := _get_region_navigation()
	if not is_instance_valid(navigation) or not navigation.is_initialized():
		return SystemResult.failure("所属区域导航尚未初始化。", {"reason": REGION_INVALID})
	return navigation.build_path(_twigling, target)


# 提交已经通过预检的目标、路径和 revision。
# target：固定目标节点。
# path_result：RegionNavigationCtrl.build_path() 的成功结果。
func _start_navigation(target: Node2D, path_result: SystemResult) -> SystemResult:
	_target = target
	_target_position = target.global_position
	_path = path_result.changes["path"] as PackedVector2Array
	_path_index = 0
	_path_revision = int(path_result.changes["revision"])
	_needs_replan = false
	_stuck_origin = _twigling.global_position
	_stuck_elapsed = 0.0
	_stuck_retry_used = false
	_state = State.MOVING if _twigling.is_high_fidelity_active() else State.PAUSED_INACTIVE
	if _path.is_empty():
		_finish_navigation()
	return SystemResult.success("嫩枝导航已经开始。")


# 从当前真实位置重新规划路径；失败时发布稳定原因。
# reset_stuck_retry：true 表示网格或区域变化带来一次新的卡住重试机会。
func _replan_path(reset_stuck_retry: bool) -> bool:
	var result := _build_path_to(_target)
	if not result.succeeded:
		_fail_navigation(result.changes.get("reason", NO_PATH) as StringName)
		return false
	_path = result.changes["path"] as PackedVector2Array
	_path_index = 0
	_path_revision = int(result.changes["revision"])
	_needs_replan = false
	_stuck_origin = _twigling.global_position
	_stuck_elapsed = 0.0
	if reset_stuck_retry:
		_stuck_retry_used = false
	return true


# 更新卡住窗口；第一次重算，第二次以 BLOCKED 失败。
# delta：本物理帧间隔。
func _update_stuck_detection(delta: float) -> void:
	_stuck_elapsed += delta
	if _twigling.global_position.distance_to(_stuck_origin) >= STUCK_DISTANCE_PIXELS:
		_stuck_origin = _twigling.global_position
		_stuck_elapsed = 0.0
		return
	if _stuck_elapsed < STUCK_WINDOW_SECONDS:
		return
	_twigling.clear_move_intent()
	if not _stuck_retry_used:
		_stuck_retry_used = true
		_replan_path(false)
		return
	_fail_navigation(BLOCKED)


# 完成普通导航，或在旅行入口到达后提交正式交互。
# 形参：无。
func _finish_navigation() -> void:
	_twigling.clear_move_intent()
	if is_instance_valid(_travel_passage):
		_submit_travel()
		return
	var completed_target := _target
	_reset_navigation()
	navigation_completed.emit(completed_target)


# 到达 TravelPoint 后再次预检并提交正式 TRAVEL 交互。
# 形参：无。
func _submit_travel() -> void:
	var passage := _travel_passage
	var cmd := _travel_cmd
	var source_region := _twigling.get_region_id()
	_reset_navigation()
	if not is_instance_valid(passage):
		navigation_failed.emit(passage, TARGET_INVALID)
		return
	var validation := passage.check_interaction(_twigling, cmd)
	if not validation.succeeded:
		navigation_failed.emit(passage, TRAVEL_NOT_ALLOWED)
		return
	var result := passage.request_interaction(_twigling, cmd)
	if not result.succeeded:
		navigation_failed.emit(passage, TRAVEL_FAILED)
		return
	actor_travel_completed.emit(source_region, _twigling.get_region_id())


# 失败前清除移动和全部临时导航状态。
# reason：稳定失败原因。
func _fail_navigation(reason: StringName) -> void:
	var failed_target: Variant = _travel_passage if is_instance_valid(_travel_passage) else _target
	_reset_navigation()
	navigation_failed.emit(failed_target, reason)


# 清空临时命令并让 TwiglingCtrl 立即停止移动。
# 形参：无。
func _reset_navigation() -> void:
	if is_instance_valid(_twigling):
		_twigling.clear_move_intent()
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


# 返回当前所属区域共享导航控制器。
# 形参：无。
func _get_region_navigation() -> RegionNavigationCtrl:
	var region := _twigling.get_region_ctrl() if is_instance_valid(_twigling) else null
	return region.region_navigation_ctrl if is_instance_valid(region) else null
