extends Resource
class_name InteractionRouteDef

# 交互路由项：把一个 interaction_id 映射到一个 action_id。
# 它只描述路由关系，不执行具体玩法。

# 交互稳定 ID；通常来自 InteractionDef.interaction_id。
@export var interaction_id: StringName = &""

# 动作稳定 ID；通常使用 InteractionRouter.ACTION_* 常量对应的字符串。
@export var action_id: StringName = &""


# 判断这条路由是否有效。
# 形参：无。
func is_valid_route() -> bool:
	return String(interaction_id) != "" and String(action_id) != ""
