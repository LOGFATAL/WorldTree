extends InteractionSourceComp
class_name StaticInteractionSourceComp

# 静态交互身份组件：为没有设施、资源或角色生命周期的场景对象提供稳定对象 ID 与实例 ID。

# 当前静态对象使用的可交互配置 ID。
@export var object_id: int = 0


# 节点就绪时验证对象映射并准备稳定实例 ID。
# 形参：无。
func _ready() -> void:
	if object_id <= 0 or get_interaction_object_kind() <= 0:
		GameLog.error(GameLog.INTERACTION, "静态交互对象 ID 无效或没有 ObjectKind 映射。", {"object_id": object_id})
		assert(false, "StaticInteractionSourceComp：object_id 必须拥有 ObjectKind 映射。")
		return

	_prepare_interaction_instance_id(StringName("static_%d" % object_id))
	if instance_id.is_empty():
		GameLog.error(GameLog.INTERACTION, "静态交互对象缺少稳定实例 ID。", {"object_id": object_id})
		assert(false, "StaticInteractionSourceComp：缺少稳定实例 ID。")


# 返回当前静态对象配置 ID。
# 形参：无。
func get_interaction_object_id() -> int:
	return object_id
