extends CharacterBody2D
class_name RegionActorCtrl

# 区域角色最小公共控制器：负责稳定实例 ID、所属区域查询和高精度启停合同。
# 具体角色继续持有自己的类型、库存、移动和行为职责。

# 动态区域角色使用的稳定存档实例 ID。
@export var actor_instance_id: StringName = &""

# 区域角色与世界阻挡碰撞的身体形状。
@export var body_collision: CollisionShape2D = null

# 当前区域高精度状态。
var _high_fidelity_active: bool = true

# 身体碰撞在场景中的原始停用状态。
var _body_collision_disabled: bool = false


# 节点进入场景树后验证唯一所属区域和角色身份。
# 形参：无。
func _ready() -> void:
	assert(not actor_instance_id.is_empty(), "RegionActorCtrl：actor_instance_id 不能为空。")
	var region := get_region_ctrl()
	assert(region != null and get_parent() == region.actors, "RegionActorCtrl：角色必须直属 RegionCtrl/Actors。")
	assert(is_instance_valid(body_collision), "RegionActorCtrl：缺少身体碰撞形状。")
	_body_collision_disabled = body_collision.disabled


# 返回当前节点所属的唯一 RegionCtrl；区域归属来自父级节点树。
# 形参：无。
func get_region_ctrl() -> RegionCtrl:
	var cursor: Node = get_parent()
	var found: RegionCtrl = null
	while cursor != null:
		if cursor is RegionCtrl:
			if found != null:
				return null
			found = cursor as RegionCtrl
		cursor = cursor.get_parent()
	return found


# 返回当前节点所属区域的稳定 ID。
# 形参：无。
func get_region_id() -> StringName:
	var region := get_region_ctrl()
	return region.region_id if region != null else &""


# 返回当前是否启用区域高精度画面和物理。
# 形参：无。
func is_high_fidelity_active() -> bool:
	return _high_fidelity_active


# 切换区域角色的高精度状态；子类扩展视觉、碰撞和逐帧逻辑。
# active：是否启用当前区域的高精度状态。
func set_high_fidelity_active(active: bool) -> void:
	if _high_fidelity_active == active:
		return
	_high_fidelity_active = active
	velocity = Vector2.ZERO
	visible = active
	body_collision.disabled = _body_collision_disabled if active else true
	set_process(active)
	set_physics_process(active)


# 返回区域旅行事务需要保存的当前朝向。
# 形参：无。
func get_region_actor_facing() -> Vector2:
	return Vector2.RIGHT.rotated(global_rotation).normalized()


# 应用区域 Spawn 提供的旅行后朝向。
# facing：已经归一化的非零方向。
func set_region_actor_facing(facing: Vector2) -> void:
	if facing != Vector2.ZERO:
		global_rotation = facing.angle()
