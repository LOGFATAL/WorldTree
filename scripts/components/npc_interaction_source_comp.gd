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
	if npc_id <= 0 or not is_instance_valid(actor_ctrl) or actor_ctrl.actor_instance_id.is_empty():
		GameLog.error(GameLog.INTERACTION, "NPC 交互身份装配无效。", {"npc_id": npc_id})
		assert(false, "NpcInteractionSourceComp：NPC 身份装配无效。")
		return
	if get_interaction_object_kind() != GlobalConfig.ObjectKind.NPC:
		GameLog.error(GameLog.INTERACTION, "NPC ID 没有映射到 NPC。", {"npc_id": npc_id})
		assert(false, "NpcInteractionSourceComp：npc_id 必须映射到 NPC。")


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
	return (
		npc_id > 0
		and is_instance_valid(actor_ctrl)
		and not actor_ctrl.actor_instance_id.is_empty()
		and get_interaction_object_kind() == GlobalConfig.ObjectKind.NPC
	)
