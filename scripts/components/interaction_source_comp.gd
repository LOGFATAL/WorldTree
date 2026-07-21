extends Node
class_name InteractionSourceComp

# 公共交互身份基类：统一对象配置 ID、实例 ID、ObjectKind 查询与可用性合同。

# 交互对象实例 ID 的分配方式。
enum InstanceIdMode {
	# 场景或区域运行时显式提供稳定实例 ID。
	MANUAL,

	# RuntimeInstanceIdService 按类型前缀自动分配实例 ID。
	AUTO_ALLOCATE,
}

# 来源身份或可交互状态变化后发出。
signal interaction_state_changed()

# 当前实例 ID 的准备方式。
@export var instance_id_mode: InstanceIdMode = InstanceIdMode.MANUAL

# 当前世界对象实例的稳定唯一 ID。
@export var instance_id: StringName = &""


# 根据子类提供的对象 ID 查询唯一 ObjectKind。
# 形参：无。
func get_interaction_object_kind() -> int:
	return ConfigDb.ids.get_object_kind(get_interaction_object_id())


# 返回对象类型配置 ID；子类必须覆写。
# 形参：无。
func get_interaction_object_id() -> int:
	return 0


# 返回当前世界对象的稳定实例 ID。
# 形参：无。
func get_interaction_instance_id() -> StringName:
	return instance_id


# 判断对象领域、配置 ID 和实例 ID 是否完整。
# 形参：无。
func is_interaction_source_valid() -> bool:
	return get_interaction_object_kind() > 0 and get_interaction_object_id() > 0 and not instance_id.is_empty()


# 判断指定 actor 当前是否允许与来源交互；子类可增加领域状态限制。
# actor：准备交互的对象。
func can_actor_interact(actor: Node) -> bool:
	return is_instance_valid(actor) and is_interaction_source_valid()


# 保留显式实例 ID，或按配置类型前缀自动分配新 ID。
# type_id：RuntimeInstanceIdService 使用的稳定类型前缀。
func _prepare_interaction_instance_id(type_id: StringName) -> void:
	if not instance_id.is_empty():
		RuntimeInstanceIdService.reserve_instance_id(instance_id)
		return
	if instance_id_mode == InstanceIdMode.AUTO_ALLOCATE:
		instance_id = RuntimeInstanceIdService.allocate_instance_id(type_id)
