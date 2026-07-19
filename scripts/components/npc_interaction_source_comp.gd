extends InteractionSourceComp
class_name NpcInteractionSourceComp

# NPC 交互身份适配器：提供 NPC 配置 ID，并把稳定实例 ID 委托给所属 RegionActorCtrl。

# NPC 配置中的稳定对象 ID。
@export var npc_id: int = 0

# 持有当前 NPC 稳定实例 ID 的区域角色控制器。
@export var actor_ctrl: RegionActorCtrl = null


# 节点就绪时验证 NPC 身份所有者。
# 形参：无。
func _ready() -> void:
	assert(npc_id > 0, "NpcInteractionSourceComp：npc_id 必须大于零。")
	assert(is_instance_valid(actor_ctrl), "NpcInteractionSourceComp：缺少 RegionActorCtrl。")
	assert(not actor_ctrl.actor_instance_id.is_empty(), "NpcInteractionSourceComp：NPC 缺少稳定实例 ID。")


# 返回 NPC 交互对象领域。
# 形参：无。
func get_interaction_object_kind() -> int:
	return GlobalConfig.InteractObjectKind.NPC


# 返回 NPC 配置 ID。
# 形参：无。
func get_interaction_object_id() -> int:
	return npc_id


# 返回 RegionActorCtrl 持有的同一稳定实例 ID。
# 形参：无。
func get_interaction_instance_id() -> StringName:
	return actor_ctrl.actor_instance_id if is_instance_valid(actor_ctrl) else &""


# 判断 NPC 配置和区域角色身份是否完整。
# 形参：无。
func is_interaction_source_valid() -> bool:
	return npc_id > 0 and is_instance_valid(actor_ctrl) and not actor_ctrl.actor_instance_id.is_empty()
