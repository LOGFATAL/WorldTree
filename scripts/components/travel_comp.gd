extends Node
class_name TravelComp

# 旅行组件：保存单个通道的目的区域和出生点，并把请求转交给 RegionHostCtrl。

# 通道到达的稳定区域 ID。
@export var destination_region: StringName = &""

# 通道到达的稳定出生点 ID。
@export var destination_spawn: StringName = &""

# 当前通道是否允许 RegionActor 使用。
@export var allow_region_actors: bool = false

# RegionActor 发起旅行前必须到达的同区域固定点。
@export var region_actor_travel_point: Marker2D = null

# RegionActor 在目标 Spawn 周围寻找空闲到达格的半径。
@export var region_actor_arrival_radius_cells: int = 2

# 当前区域所属的永久区域控制器。
var _region_host: RegionHostCtrl = null


# 节点就绪时验证通道目的地配置。
# 形参：无。
func _ready() -> void:
	assert(not destination_region.is_empty(), "TravelComp：destination_region 不能为空。")
	assert(not destination_spawn.is_empty(), "TravelComp：destination_spawn 不能为空。")
	assert(not allow_region_actors or is_instance_valid(region_actor_travel_point), "TravelComp：区域角色通道缺少 TravelPoint。")
	assert(not allow_region_actors or region_actor_arrival_radius_cells > 0, "TravelComp：区域角色到达半径必须大于零。")


# 由 RegionHostCtrl 在区域注册时绑定唯一控制器。
# region_host：持有当前区域缓存和旅行事务的永久控制器。
func bind_region_host(region_host: RegionHostCtrl) -> void:
	assert(is_instance_valid(region_host), "TravelComp：不能绑定无效 RegionHostCtrl。")
	assert(_region_host == null or _region_host == region_host, "TravelComp：不能重复绑定不同的 RegionHostCtrl。")
	_region_host = region_host


# 无副作用检查指定对象能否使用当前通道。
# actor：准备旅行的永久玩家或 RegionActor。
func can_travel(actor: Node2D) -> SystemResult:
	if not is_instance_valid(_region_host):
		return SystemResult.failure("当前传送点尚未绑定区域控制器。")
	return _region_host.can_travel(actor, destination_region, destination_spawn, self)


# 请求区域控制器开始当前通道对应的旅行事务。
# actor：准备旅行的永久玩家或 RegionActor。
func request_travel(actor: Node2D) -> SystemResult:
	if not is_instance_valid(_region_host):
		return SystemResult.failure("当前传送点尚未绑定区域控制器。")
	return _region_host.request_travel(actor, destination_region, destination_spawn, self)


# 返回当前通道所属的唯一正式区域。
# 形参：无。
func get_region_ctrl() -> RegionCtrl:
	var cursor := get_parent()
	var found: RegionCtrl = null
	while cursor != null:
		if cursor is RegionCtrl:
			if found != null:
				return null
			found = cursor as RegionCtrl
		cursor = cursor.get_parent()
	return found


# 返回当前 TravelComp 对应的正式交互入口。
# 形参：无。
func get_interactable() -> InteractableComp:
	var parent := get_parent()
	if not is_instance_valid(parent):
		return null
	for child: Node in parent.get_children():
		if child is InteractableComp and (child as InteractableComp).action_target == self:
			return child as InteractableComp
	return null


# 返回旅行入口的稳定世界实例 ID，供区域路线确定性排序。
# 形参：无。
func get_stable_instance_id() -> StringName:
	var interactable := get_interactable()
	if not is_instance_valid(interactable) or not is_instance_valid(interactable.source_comp):
		return &""
	return interactable.source_comp.get_interaction_instance_id()
