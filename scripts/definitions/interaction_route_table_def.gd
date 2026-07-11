extends Resource
class_name InteractionRouteTableDef

# 交互路由表：集中保存 interaction_id 到 action_id 的映射。
# 后续新增交互优先改 .tres 数据，而不是改 InteractionRouter 脚本。

# 路由项数组；每个元素应当是 InteractionRouteDef。
@export var routes: Array[Resource] = []


# 根据交互 ID 返回动作 ID；找不到时返回空 StringName。
# 形参 interaction_id：InteractionArea 发出的交互稳定 ID。
func get_action_id(interaction_id: StringName) -> StringName:
	for raw_route in routes:
		var route_def: InteractionRouteDef = raw_route as InteractionRouteDef
		if route_def == null:
			continue
		if not route_def.is_valid_route():
			continue
		if route_def.interaction_id == interaction_id:
			return route_def.action_id
	return &""


# 返回可用于运行时查询的字典表。
# 形参：无。
func to_route_dictionary() -> Dictionary:
	var route_dictionary: Dictionary = {}
	for raw_route in routes:
		var route_def: InteractionRouteDef = raw_route as InteractionRouteDef
		if route_def == null:
			continue
		if not route_def.is_valid_route():
			continue
		route_dictionary[route_def.interaction_id] = route_def.action_id
	return route_dictionary
