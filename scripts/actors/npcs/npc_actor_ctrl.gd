extends RegionActorCtrl
class_name NpcActorCtrl

# 动态 NPC 物理控制器：独占真实位姿、朝向、移动意图和碰撞提交。

@export var nav_ctrl: Node = null

var facing_direction := Vector2.DOWN
var _move_intent := Vector2.ZERO
var _npc_id: int = 0
var _schedule_ctrl: Node = null


func _ready() -> void:
	super._ready()
	assert(is_instance_valid(nav_ctrl) and nav_ctrl.get_parent() == self, "NpcActorCtrl：缺少直属 NpcNavCtrl。")
	var sources := find_children("*", "NpcInteractionSourceComp", true, false)
	assert(sources.size() == 1, "NpcActorCtrl：必须包含唯一 NpcInteractionSourceComp。")
	_npc_id = (sources[0] as NpcInteractionSourceComp).npc_id
	assert(_npc_id > 0, "NpcActorCtrl：NPC ID 无效。")


func get_npc_id() -> int:
	return _npc_id


func bind_schedule_ctrl(ctrl: Node) -> void:
	assert(is_instance_valid(ctrl), "NpcActorCtrl：不能绑定无效 NpcScheduleCtrl。")
	assert(_schedule_ctrl == null or _schedule_ctrl == ctrl, "NpcActorCtrl：不能绑定不同的 NpcScheduleCtrl。")
	_schedule_ctrl = ctrl


func unbind_schedule_ctrl(ctrl: Node) -> void:
	if _schedule_ctrl == ctrl:
		_schedule_ctrl = null


func get_schedule_ctrl() -> Node:
	return _schedule_ctrl if is_instance_valid(_schedule_ctrl) else null


func get_move_speed() -> float:
	return ConfigDb.npc.get_move_speed() if ConfigDb.is_loaded() and ConfigDb.npc != null else 0.0


func set_move_intent(direction: Vector2) -> SystemResult:
	if not _is_finite_vector(direction) or direction.is_zero_approx():
		return SystemResult.failure("NPC 移动方向无效。")
	if not is_high_fidelity_active():
		return SystemResult.failure("非当前区域的 NPC 不能提交物理移动。")
	_move_intent = direction.normalized()
	return SystemResult.success("NPC 移动意图已经设置。")


func clear_move_intent() -> void:
	_move_intent = Vector2.ZERO
	velocity = Vector2.ZERO


func try_commit_inactive_pose(position_value: Vector2, facing: Vector2) -> SystemResult:
	if is_high_fidelity_active():
		return SystemResult.failure("当前区域 NPC 不能使用 inactive 位姿提交。")
	var region := get_region_ctrl()
	if not is_instance_valid(region):
		return SystemResult.failure("inactive 位姿缺少所属区域。")
	return _commit_pose(region, position_value, facing)


func commit_controlled_pose(region: RegionCtrl, position_value: Vector2, facing: Vector2) -> SystemResult:
	return _commit_pose(region, position_value, facing)


func get_region_actor_facing() -> Vector2:
	return facing_direction.normalized()


func set_region_actor_facing(facing: Vector2) -> void:
	if _is_finite_vector(facing) and not facing.is_zero_approx():
		facing_direction = facing.normalized()


func set_high_fidelity_active(active: bool) -> void:
	super.set_high_fidelity_active(active)
	if not active:
		clear_move_intent()


func _physics_process(_delta: float) -> void:
	if not is_high_fidelity_active():
		return
	var speed := get_move_speed()
	if speed <= 0.0 or is_nan(speed) or is_inf(speed):
		clear_move_intent()
		return
	velocity = _move_intent * speed
	if velocity.length_squared() > 0.001:
		facing_direction = velocity.normalized()
	move_and_slide()


func _commit_pose(region: RegionCtrl, position_value: Vector2, facing: Vector2) -> SystemResult:
	if not is_instance_valid(region) or not is_instance_valid(region.actors):
		return SystemResult.failure("NPC 位姿提交缺少目标区域。")
	if not _is_finite_vector(position_value) or not _is_finite_vector(facing) or facing.is_zero_approx():
		return SystemResult.failure("NPC 位姿数据无效。")
	var navigation := region.region_navigation_ctrl
	if not is_instance_valid(navigation) or not navigation.is_initialized():
		return SystemResult.failure("NPC 位姿提交缺少已初始化导航。")
	if not navigation.is_world_position_walkable(position_value):
		return SystemResult.failure("NPC 位姿不在可走导航格。")
	var current_region := get_region_ctrl()
	var same_cell := false
	if current_region == region:
		same_cell = navigation.world_to_cell(global_position) == navigation.world_to_cell(position_value)
	if not same_cell and not navigation.can_use_spawn_position(position_value):
		return SystemResult.failure("NPC 位姿与其他区域角色冲突。")
	clear_move_intent()
	if get_parent() != region.actors:
		reparent(region.actors, true)
	global_position = position_value
	set_region_actor_facing(facing)
	set_high_fidelity_active(region.is_region_active())
	return SystemResult.success("NPC 真实位姿已经提交。")


func _is_finite_vector(value: Vector2) -> bool:
	return not is_nan(value.x) and not is_inf(value.x) and not is_nan(value.y) and not is_inf(value.y)
