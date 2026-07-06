extends Node
class_name InteractionRouter

# 交互行为路由：把 interaction_id 转换成更稳定的 action_id，让具体系统按 action_id 执行玩法。
# 正式项目优先使用 InteractionRouteTableDef 数据资源；导出数组只作为兜底。

# 采集污水池动作。
const ACTION_COLLECT_POLLUTED_POOL: StringName = &"collect_polluted_pool"

# 使用简易净化器动作。
const ACTION_USE_SIMPLE_PURIFIER: StringName = &"use_simple_purifier"

# 世界树供水动作；保留给低层供水执行器和旧场景兼容。
const ACTION_FEED_WORLD_TREE: StringName = &"feed_world_tree"

# 世界树综合交互动作；正式场景中会先尝试推进阶段，不满足时再供水。
const ACTION_INTERACT_WORLD_TREE: StringName = &"interact_world_tree"

# 睡觉并结算夜晚动作。
const ACTION_SLEEP_AND_RESOLVE_NIGHT: StringName = &"sleep_and_resolve_night"

# 修复净化池废墟动作。
const ACTION_REPAIR_PURIFICATION_BASIN: StringName = &"repair_purification_basin"

# 数据化路由表；存在时优先从这里读取 interaction_id -> action_id。
@export var route_table: InteractionRouteTableDef = null

# 路由表中的交互 ID 列表；仅作为没有 route_table 时的兜底。
@export var route_interaction_ids: Array[StringName] = [
	GameIds.INTERACTION_POLLUTED_POOL,
	GameIds.INTERACTION_SIMPLE_PURIFIER,
	GameIds.INTERACTION_WORLD_TREE_FEED_POINT,
	GameIds.INTERACTION_TREEHOUSE_BED,
	GameIds.INTERACTION_PURIFICATION_BASIN_RUIN,
]

# 路由表中的动作 ID 列表；仅作为没有 route_table 时的兜底。
@export var route_action_ids: Array[StringName] = [
	ACTION_COLLECT_POLLUTED_POOL,
	ACTION_USE_SIMPLE_PURIFIER,
	ACTION_INTERACT_WORLD_TREE,
	ACTION_SLEEP_AND_RESOLVE_NIGHT,
	ACTION_REPAIR_PURIFICATION_BASIN,
]

# 运行时构建出的查询表；键是 interaction_id，值是 action_id。
var _routes: Dictionary = {}


# 场景就绪后重建路由表。
# 形参：无。
func _ready() -> void:
	rebuild_routes()


# 根据数据资源或导出数组重建路由表。
# 形参：无。
func rebuild_routes() -> void:
	_routes.clear()
	if route_table != null:
		_routes = route_table.to_route_dictionary()
		return

	var route_count: int = mini(route_interaction_ids.size(), route_action_ids.size())
	for index in range(route_count):
		var interaction_id: StringName = route_interaction_ids[index]
		var action_id: StringName = route_action_ids[index]
		if String(interaction_id) == "" or String(action_id) == "":
			continue
		_routes[interaction_id] = action_id


# 返回交互 ID 对应的动作 ID；找不到时返回空 StringName。
# 形参 interaction_id：InteractionArea 发出的行为类型 ID。
func get_action_id(interaction_id: StringName) -> StringName:
	if _routes.is_empty():
		rebuild_routes()
	return _routes.get(interaction_id, &"") as StringName


# 判断指定交互 ID 是否存在路由。
# 形参 interaction_id：需要检查的交互行为 ID。
func has_route(interaction_id: StringName) -> bool:
	if _routes.is_empty():
		rebuild_routes()
	return _routes.has(interaction_id)
