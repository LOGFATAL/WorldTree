extends Node
class_name NavigationBlockerComp

# 对象导航阻挡组件：把父 Node2D 的轴对齐固定占地登记给所属区域共享网格。

# 占地宽高，单位为 16px 导航格。
@export var footprint_size_cells := Vector2i.ONE

# 相对父对象所在导航格的左上角偏移。
@export var footprint_offset_cells := Vector2i.ZERO

# 当前对象是否参与导航阻挡。
@export var blocking_enabled: bool = true

# 已绑定的所属区域导航控制器。
var _navigation_ctrl: RegionNavigationCtrl = null


# 动态加入已初始化区域时自动尝试登记；静态初始节点由区域初始化统一扫描。
# 形参：无。
func _ready() -> void:
	var region := get_region_ctrl()
	if not is_instance_valid(region) or not is_instance_valid(region.region_navigation_ctrl):
		return
	if blocking_enabled and region.region_navigation_ctrl.is_initialized():
		var result := region.region_navigation_ctrl.register_blocker(self)
		if not result.succeeded:
			GameLog.error(GameLog.SYSTEM, result.message, {"node": get_path()})


# 退出场景树时自动注销已经登记的占地。
# 形参：无。
func _exit_tree() -> void:
	if is_instance_valid(_navigation_ctrl) and _navigation_ctrl.is_initialized():
		_navigation_ctrl.unregister_blocker(self)
	_navigation_ctrl = null


# 返回当前对象所属的唯一 RegionCtrl。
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


# 根据父对象变换计算完整占地格集合。
# 形参：无。
func get_footprint_cells() -> SystemResult:
	var owner := get_parent() as Node2D
	var region := get_region_ctrl()
	if not is_instance_valid(owner) or not is_instance_valid(region):
		return SystemResult.failure("NavigationBlockerComp 缺少有效 Node2D 父对象或 RegionCtrl。")
	return get_footprint_cells_at(region, owner.global_position, owner.global_rotation, owner.global_scale)


# 按预定世界变换计算占地，供尚未加入场景树的候选对象做无副作用预检。
# region：候选对象准备进入的区域。
# world_position：候选对象根节点的预定世界坐标。
# world_rotation：候选对象根节点的预定世界旋转。
# world_scale：候选对象根节点的预定世界缩放。
func get_footprint_cells_at(
	region: RegionCtrl,
	world_position: Vector2,
	world_rotation: float = 0.0,
	world_scale: Vector2 = Vector2.ONE
) -> SystemResult:
	if not is_instance_valid(region):
		return SystemResult.failure("NavigationBlockerComp 缺少有效目标区域。")
	if not _is_finite_vector(world_position) or not _is_finite_vector(world_scale):
		return SystemResult.failure("对象导航阻挡的世界位置或缩放不是有限数。")
	if is_nan(world_rotation) or is_inf(world_rotation):
		return SystemResult.failure("对象导航阻挡的世界旋转不是有限数。")
	if footprint_size_cells.x <= 0 or footprint_size_cells.y <= 0:
		return SystemResult.failure("对象导航占地尺寸必须为正数。")
	if not is_zero_approx(world_rotation) or not world_scale.is_equal_approx(Vector2.ONE):
		return SystemResult.failure("对象导航阻挡只支持单位缩放和零旋转。")
	var local_position := region.to_local(world_position)
	var base_cell := Vector2i(
		floori(local_position.x / RegionNavigationCtrl.CELL_SIZE.x),
		floori(local_position.y / RegionNavigationCtrl.CELL_SIZE.y)
	) + footprint_offset_cells
	var cells: Array[Vector2i] = []
	for y: int in footprint_size_cells.y:
		for x: int in footprint_size_cells.x:
			cells.append(base_cell + Vector2i(x, y))
	return SystemResult.success("对象导航占地已经计算。", {"cells": cells})


# 切换当前对象是否参与导航阻挡。
# enabled：true 登记占地；false 注销占地。
func set_blocking(enabled: bool) -> SystemResult:
	var region := get_region_ctrl()
	if not is_instance_valid(region) or not is_instance_valid(region.region_navigation_ctrl):
		return SystemResult.failure("对象缺少所属区域导航控制器。")
	var registered := region.region_navigation_ctrl.has_registered_blocker(self)
	if blocking_enabled == enabled and registered == enabled:
		return SystemResult.success("对象导航阻挡状态没有变化。")
	var result := region.region_navigation_ctrl.set_blocker_enabled(self, enabled)
	if not result.succeeded:
		return result
	blocking_enabled = enabled
	return SystemResult.success("对象导航阻挡状态已经切换。")


# 由 RegionNavigationCtrl 在成功登记后绑定唯一所有者。
# navigation_ctrl：成功登记当前占地的区域导航控制器。
func bind_navigation_ctrl(navigation_ctrl: RegionNavigationCtrl) -> void:
	assert(is_instance_valid(navigation_ctrl), "NavigationBlockerComp：不能绑定无效导航控制器。")
	assert(_navigation_ctrl == null or _navigation_ctrl == navigation_ctrl)
	_navigation_ctrl = navigation_ctrl


# 判断二维向量两个分量均为有限数。
# value：准备检查的二维向量。
func _is_finite_vector(value: Vector2) -> bool:
	return not is_nan(value.x) and not is_inf(value.x) and not is_nan(value.y) and not is_inf(value.y)
