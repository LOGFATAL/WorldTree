extends InteractionSourceComp
class_name TwiglingInteractionSourceComp

# 小人交互身份：直接复用 TwiglingType.id 和 TwiglingCtrl.actor_instance_id。

@export var twigling_ctrl: TwiglingCtrl = null


# 节点就绪时验证小人已经由名册准备完整身份。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(twigling_ctrl), "TwiglingInteractionSourceComp：缺少 TwiglingCtrl。")
	assert(is_interaction_source_valid(), "TwiglingInteractionSourceComp：小人身份无效。")


# 返回小人类型配置 ID。
# 形参：无。
func get_interaction_object_id() -> int:
	return twigling_ctrl.type_id if is_instance_valid(twigling_ctrl) else 0


# 返回名册分配的小人稳定实例 ID。
# 形参：无。
func get_interaction_instance_id() -> StringName:
	return twigling_ctrl.actor_instance_id if is_instance_valid(twigling_ctrl) else &""


# 判断类型、实例、ObjectKind 和运行时节点是否完整。
# 形参：无。
func is_interaction_source_valid() -> bool:
	return (
		is_instance_valid(twigling_ctrl)
		and twigling_ctrl.type_id > 0
		and not twigling_ctrl.actor_instance_id.is_empty()
		and get_interaction_object_kind() == GlobalConfig.ObjectKind.TWIGLING
	)


# 只有当前高精度区域内的小人接受玩家交互。
# actor：准备查看小人的玩家。
func can_actor_interact(actor: Node) -> bool:
	return actor is PlayerCtrl and is_interaction_source_valid() and twigling_ctrl.is_high_fidelity_active()
