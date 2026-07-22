extends Node
class_name RegionNavigationCtrl

# 区域共享网格导航控制器：持有 16px AStarGrid2D、静态阻挡、动态占地和路径查询。

# 一次完整网格有效性变化提交后发出。
# revision：提交后的单调网格版本。
signal grid_changed(revision: int)

# 正式导航格尺寸；当前 32px 地图 Tile 对应 2x2 个导航格。
const CELL_SIZE := Vector2i(16, 16)

# 当前区域不可见的静态导航阻挡层。
@export var navigation_blockers: TileMapLayer = null

# 当前区域根控制器。
var _region_ctrl: RegionCtrl = null

# 当前区域唯一的 AStarGrid2D。
var _grid: AStarGrid2D = null

# 网格是否已经按最终场景状态建立。
var _initialized: bool = false

# 当前网格单调版本；初始化完成后从 1 开始。
var _revision: int = 0

# 动态占地事务锁。
var _updating: bool = false

# NavigationBlockerComp runtime instance ID 到完整占地格集合。
var _source_cells: Dictionary = {}

# 动态占地格到来源数量的引用计数。
var _cell_ref_counts: Dictionary = {}

# 静态 NavigationBlockers 中存在 Tile 的格集合。
var _static_cells: Dictionary = {}


# 节点就绪时只验证静态引用；最终网格由 RegionHost 按会话顺序初始化。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(navigation_blockers), "RegionNavigationCtrl：缺少 NavigationBlockers。")


# 按区域最终场景状态建立唯一网格，并一次性扫描既有对象阻挡。
# region：当前控制器所属的正式 RegionCtrl。
func initialize(region: RegionCtrl) -> SystemResult:
	if _initialized:
		return SystemResult.success("区域导航已经初始化。")
	if not is_instance_valid(region) or get_parent() != region:
		return SystemResult.failure("RegionNavigationCtrl 必须直属目标 RegionCtrl。")
	if not is_instance_valid(navigation_blockers) or not region.is_ancestor_of(navigation_blockers):
		return SystemResult.failure("NavigationBlockers 必须属于目标区域。")
	if not is_instance_valid(region.map_layers) or not region.map_layers.has_method("get_map_size_pixels"):
		return SystemResult.failure("区域 MapLayers 缺少地图尺寸合同。")
	var map_size_value: Variant = region.map_layers.call("get_map_size_pixels")
	if not map_size_value is Vector2:
		return SystemResult.failure("区域地图尺寸类型无效。")
	var map_size := map_size_value as Vector2
	if not _is_finite_vector(map_size) or map_size.x <= 0.0 or map_size.y <= 0.0:
		return SystemResult.failure("区域地图尺寸无效。")
	if not is_zero_approx(fmod(map_size.x, CELL_SIZE.x)) or not is_zero_approx(fmod(map_size.y, CELL_SIZE.y)):
		return SystemResult.failure("区域地图尺寸必须能被 16px 导航格整除。")

	_region_ctrl = region
	_grid = AStarGrid2D.new()
	_grid.region = Rect2i(Vector2i.ZERO, Vector2i(roundi(map_size.x / CELL_SIZE.x), roundi(map_size.y / CELL_SIZE.y)))
	_grid.cell_size = Vector2(CELL_SIZE)
	_grid.offset = Vector2(CELL_SIZE) * 0.5
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_grid.update()
	_static_cells.clear()
	_source_cells.clear()
	_cell_ref_counts.clear()
	for cell: Vector2i in navigation_blockers.get_used_cells():
		if _grid.is_in_boundsv(cell):
			_static_cells[cell] = true
			_grid.set_point_solid(cell, true)

	_initialized = true
	_updating = true
	var blockers: Array[NavigationBlockerComp] = []
	for node: Node in region.find_children("*", "NavigationBlockerComp", true, false):
		blockers.append(node as NavigationBlockerComp)
	blockers.sort_custom(func(left: NavigationBlockerComp, right: NavigationBlockerComp) -> bool:
		return left.get_instance_id() < right.get_instance_id()
	)
	for blocker: NavigationBlockerComp in blockers:
		if not blocker.blocking_enabled or _is_node_pending_deletion(blocker):
			continue
		var result := _register_blocker_internal(blocker)
		if not result.succeeded:
			_reset_initialization()
			return result
	_updating = false
	_revision = 1
	grid_changed.emit(_revision)
	return SystemResult.success("区域导航已经初始化。")


# 返回当前网格是否已经建立。
# 形参：无。
func is_initialized() -> bool:
	return _initialized


# 返回当前网格版本。
# 形参：无。
func get_revision() -> int:
	return _revision


# 返回当前区域导航格尺寸。
# 形参：无。
func get_grid_size() -> Vector2i:
	return _grid.region.size if _initialized else Vector2i.ZERO


# 判断一个世界坐标是否落在当前可走格。
# world_position：准备验证的世界坐标。
func is_world_position_walkable(world_position: Vector2) -> bool:
	if not _initialized or not _is_finite_vector(world_position):
		return false
	var cell := world_to_cell(world_position)
	return _grid.is_in_boundsv(cell) and not _grid.is_point_solid(cell)


# 判断一个导航格是否位于网格内且可以通行。
# cell：准备验证的区域导航格。
func is_cell_walkable(cell: Vector2i) -> bool:
	return _initialized and _grid.is_in_boundsv(cell) and not _grid.is_point_solid(cell)


# 判断一个候选世界坐标是否可走且没有被现有 RegionActor 占用。
# world_position：资源槽位或恢复候选的世界坐标。
func can_use_spawn_position(world_position: Vector2) -> bool:
	if not is_world_position_walkable(world_position):
		return false
	return not _cell_has_region_actor(world_to_cell(world_position))


# 把世界坐标转换为当前区域 16px 导航格。
# world_position：当前区域中的世界坐标。
func world_to_cell(world_position: Vector2) -> Vector2i:
	if not is_instance_valid(_region_ctrl):
		return Vector2i(-1, -1)
	var local_position := _region_ctrl.to_local(world_position)
	return Vector2i(floori(local_position.x / CELL_SIZE.x), floori(local_position.y / CELL_SIZE.y))


# 把导航格转换为当前区域中的格中心世界坐标。
# cell：准备转换的导航格。
func cell_to_world(cell: Vector2i) -> Vector2:
	if not is_instance_valid(_region_ctrl):
		return Vector2.ZERO
	return _region_ctrl.to_global(Vector2(cell * CELL_SIZE) + Vector2(CELL_SIZE) * 0.5)


# 无副作用检查一个对象阻挡能否按当前场景变换登记。
# blocker：准备登记的 NavigationBlockerComp。
func can_register_blocker(blocker: NavigationBlockerComp) -> SystemResult:
	if not _initialized:
		return SystemResult.failure("区域导航尚未初始化。")
	if _updating:
		return SystemResult.failure("区域导航占地事务正在提交。")
	return _validate_blocker_registration(blocker)


# 无副作用检查树外候选阻挡能否按预定位置进入当前区域。
# blocker：候选对象中的 NavigationBlockerComp。
# world_position：候选对象根节点的预定世界坐标。
func can_register_blocker_at(blocker: NavigationBlockerComp, world_position: Vector2) -> SystemResult:
	if not _initialized or _updating or not is_instance_valid(blocker):
		return SystemResult.failure("当前不能预检候选导航占地。")
	var cells_result := blocker.get_footprint_cells_at(_region_ctrl, world_position)
	if not cells_result.succeeded:
		return cells_result
	return _validate_cells(cells_result.changes["cells"] as Array, blocker.get_instance_id())


# 原子登记一个对象阻挡；重叠来源使用引用计数。
# blocker：准备登记的 NavigationBlockerComp。
func register_blocker(blocker: NavigationBlockerComp) -> SystemResult:
	var validation := can_register_blocker(blocker)
	if not validation.succeeded:
		return validation
	_updating = true
	var result := _register_blocker_internal(blocker)
	_updating = false
	if result.succeeded:
		_commit_grid_change(bool(result.changes.get("changed", false)))
	return result


# 原子注销一个对象阻挡；未知来源失败且不改变网格。
# blocker：准备注销的 NavigationBlockerComp。
func unregister_blocker(blocker: NavigationBlockerComp) -> SystemResult:
	if not _initialized or _updating or not is_instance_valid(blocker):
		return SystemResult.failure("当前不能注销对象导航占地。")
	var source_id := blocker.get_instance_id()
	if not _source_cells.has(source_id):
		return SystemResult.failure("对象导航占地尚未登记。")
	_updating = true
	var changed := false
	for cell: Vector2i in _source_cells[source_id]:
		var previous_count := int(_cell_ref_counts.get(cell, 0))
		var next_count := maxi(previous_count - 1, 0)
		if next_count == 0:
			_cell_ref_counts.erase(cell)
		else:
			_cell_ref_counts[cell] = next_count
		if previous_count == 1 and not _static_cells.has(cell):
			_grid.set_point_solid(cell, false)
			changed = true
	_source_cells.erase(source_id)
	_updating = false
	_commit_grid_change(changed)
	return SystemResult.success("对象导航占地已经注销。")


# 按目标状态登记或注销一个对象阻挡。
# blocker：准备切换的 NavigationBlockerComp。
# enabled：true 登记阻挡；false 注销阻挡。
func set_blocker_enabled(blocker: NavigationBlockerComp, enabled: bool) -> SystemResult:
	var source_id := blocker.get_instance_id() if is_instance_valid(blocker) else 0
	if enabled:
		return register_blocker(blocker)
	if source_id == 0 or not _source_cells.has(source_id):
		return SystemResult.success("对象导航占地已经停用。")
	return unregister_blocker(blocker)


# 返回指定对象阻挡是否已经登记到当前网格。
# blocker：准备查询的 NavigationBlockerComp。
func has_registered_blocker(blocker: NavigationBlockerComp) -> bool:
	return is_instance_valid(blocker) and _source_cells.has(blocker.get_instance_id())


# 为同区域角色和固定目标建立稳定压缩后的世界坐标路径。
# actor：准备移动的 RegionActorCtrl。
# target：同一区域内的固定 Node2D 或 Marker2D。
func build_path(actor: RegionActorCtrl, target: Node2D) -> SystemResult:
	if not _initialized or not is_instance_valid(actor) or not is_instance_valid(target):
		return SystemResult.failure("导航角色或目标无效。", {"reason": &"TARGET_INVALID"})
	if actor.get_region_ctrl() != _region_ctrl or _find_region(target) != _region_ctrl:
		return SystemResult.failure("导航目标不在角色所属区域。", {"reason": &"TARGET_WRONG_REGION"})
	if not target.is_inside_tree() or not _is_finite_vector(target.global_position):
		return SystemResult.failure("导航目标已经失效。", {"reason": &"TARGET_INVALID"})
	var start_cell := world_to_cell(actor.global_position)
	var target_cell := world_to_cell(target.global_position)
	if not _grid.is_in_boundsv(target_cell) or _grid.is_point_solid(target_cell):
		return SystemResult.failure("导航目标被阻挡。", {"reason": &"TARGET_BLOCKED"})
	if not _grid.is_in_boundsv(start_cell) or _grid.is_point_solid(start_cell):
		return SystemResult.failure("导航角色当前位置不可走。", {"reason": &"NO_PATH"})
	var cell_path := _grid.get_id_path(start_cell, target_cell)
	if cell_path.is_empty():
		return SystemResult.failure("导航目标不存在可走路径。", {"reason": &"NO_PATH"})
	var path := _build_world_path(cell_path, actor.global_position, target.global_position)
	return SystemResult.success("导航路径已经建立。", {"path": path, "revision": _revision})


# 在锚点附近寻找稳定排序的空闲可走格中心。
# anchor：目标区域中的到达锚点。
# excluded_cells：本次批处理已经预留的导航格。
# radius_cells：从锚点向外搜索的最大格半径。
func find_arrival_position(anchor: Marker2D, excluded_cells: Dictionary = {}, radius_cells: int = 1) -> SystemResult:
	if not _initialized or not is_instance_valid(anchor) or _find_region(anchor) != _region_ctrl:
		return SystemResult.failure("到达锚点无效。")
	if radius_cells <= 0:
		return SystemResult.failure("到达搜索半径必须大于零。")
	return find_available_position(anchor.global_position, excluded_cells, radius_cells)


# 在任意区域世界坐标附近寻找稳定排序的空闲可走格中心。
# anchor_position：搜索中心的世界坐标。
# excluded_cells：本次批处理已经预留的导航格。
# radius_cells：搜索半径；负数表示扫描完整网格。
func find_available_position(
	anchor_position: Vector2,
	excluded_cells: Dictionary = {},
	radius_cells: int = -1
) -> SystemResult:
	if not _initialized or not _is_finite_vector(anchor_position):
		return SystemResult.failure("到达搜索中心无效。")
	if radius_cells == 0:
		return SystemResult.failure("到达搜索半径不能为零。")
	var anchor_cell := world_to_cell(anchor_position)
	var candidates: Array[Vector2i] = []
	var min_cell := Vector2i.ZERO if radius_cells < 0 else anchor_cell - Vector2i.ONE * radius_cells
	var max_cell := _grid.region.size - Vector2i.ONE if radius_cells < 0 else anchor_cell + Vector2i.ONE * radius_cells
	for y: int in range(min_cell.y, max_cell.y + 1):
		for x: int in range(min_cell.x, max_cell.x + 1):
			var cell := Vector2i(x, y)
			if not _grid.is_in_boundsv(cell) or _grid.is_point_solid(cell) or excluded_cells.has(cell):
				continue
			if _cell_has_region_actor(cell):
				continue
			candidates.append(cell)
	candidates.sort_custom(func(left: Vector2i, right: Vector2i) -> bool:
		var left_distance := left.distance_squared_to(anchor_cell)
		var right_distance := right.distance_squared_to(anchor_cell)
		if left_distance != right_distance:
			return left_distance < right_distance
		return left.y < right.y if left.y != right.y else left.x < right.x
	)
	if candidates.is_empty():
		return SystemResult.failure("到达锚点附近没有空闲可走格。")
	var selected := candidates[0]
	return SystemResult.success("已经找到到达位置。", {"cell": selected, "position": cell_to_world(selected)})


# 返回当前区域根控制器。
# 形参：无。
func get_region_ctrl() -> RegionCtrl:
	return _region_ctrl


# 验证正式 Spawn 和允许区域角色使用的 TravelPoint 均位于可走格。
# 形参：无。
func validate_region_targets() -> SystemResult:
	if not _initialized or not is_instance_valid(_region_ctrl):
		return SystemResult.failure("区域导航尚未初始化。")
	for child: Node in _region_ctrl.spawn_points.get_children():
		if child is Marker2D and not is_world_position_walkable((child as Marker2D).global_position):
			return SystemResult.failure("区域 Spawn %s 不在可走格。" % child.name)
	for node: Node in _region_ctrl.find_children("*", "TravelComp", true, false):
		var travel := node as TravelComp
		if travel.allow_region_actors and not is_world_position_walkable(travel.region_actor_travel_point.global_position):
			return SystemResult.failure("区域 TravelPoint %s 不在可走格。" % travel.get_path())
	var occupied_work_cells: Dictionary = {}
	var work_points: Array[WorkPointComp] = []
	for node: Node in _region_ctrl.find_children("*", "WorkPointComp", true, false):
		work_points.append(node as WorkPointComp)
	work_points.sort_custom(func(left: WorkPointComp, right: WorkPointComp) -> bool:
		return String(left.get_path()) < String(right.get_path())
	)
	for work_point: WorkPointComp in work_points:
		var validation := work_point.validate_layout(self)
		if not validation.succeeded:
			return SystemResult.failure("WorkPoint %s 布局无效：%s" % [work_point.get_path(), validation.message])
		for cell: Vector2i in validation.changes["cells"]:
			if occupied_work_cells.has(cell):
				return SystemResult.failure("WorkPoint %s 与其他操作点占用同一导航格。" % work_point.get_path())
			occupied_work_cells[cell] = work_point.get_path()
	return SystemResult.success("区域导航目标合同有效。")


# 验证 blocker 场景关系、占地、变换和动态角色占用。
# blocker：准备验证的对象阻挡。
func _validate_blocker_registration(blocker: NavigationBlockerComp) -> SystemResult:
	if not is_instance_valid(blocker) or blocker.get_region_ctrl() != _region_ctrl:
		return SystemResult.failure("对象导航阻挡不属于当前区域。")
	var cells_result := blocker.get_footprint_cells()
	if not cells_result.succeeded:
		return cells_result
	var cells: Array = cells_result.changes["cells"]
	var source_id := blocker.get_instance_id()
	if _source_cells.has(source_id):
		if _source_cells[source_id] == cells:
			return SystemResult.success("对象导航占地已经登记。", {"cells": cells, "registered": true})
		return SystemResult.failure("对象导航占地变化前必须先注销旧占地。")
	return _validate_cells(cells, source_id)


# 验证一组候选格位于网格内且没有覆盖现有区域角色。
# cells：准备占用的完整导航格集合。
# _source_id：候选来源运行时 ID，保留给后续诊断。
func _validate_cells(cells: Array, _source_id: int) -> SystemResult:
	for cell: Vector2i in cells:
		if not _grid.is_in_boundsv(cell):
			return SystemResult.failure("对象导航占地超出区域网格。")
		if _cell_has_region_actor(cell):
			return SystemResult.failure("对象导航占地覆盖了现有区域角色。")
	return SystemResult.success("对象导航占地可以登记。", {"cells": cells})


# 在已持有事务锁时登记 blocker，并按最终可走性决定是否增加 revision。
# blocker：已经通过完整预检的对象阻挡。
func _register_blocker_internal(blocker: NavigationBlockerComp) -> SystemResult:
	var validation := _validate_blocker_registration(blocker)
	if not validation.succeeded:
		return validation
	var source_id := blocker.get_instance_id()
	if _source_cells.has(source_id):
		return SystemResult.success("对象导航占地已经登记。", {"changed": false})
	var cells: Array = validation.changes["cells"]
	var changed := false
	for cell: Vector2i in cells:
		var previous_count := int(_cell_ref_counts.get(cell, 0))
		_cell_ref_counts[cell] = previous_count + 1
		if previous_count == 0 and not _static_cells.has(cell):
			_grid.set_point_solid(cell, true)
			changed = true
	_source_cells[source_id] = cells.duplicate()
	blocker.bind_navigation_ctrl(self)
	return SystemResult.success("对象导航占地已经登记。", {"changed": changed})


# 按最终可走性变化提交一次 revision 和信号。
# changed：是否至少有一个格的 solid 状态发生变化。
func _commit_grid_change(changed: bool) -> void:
	if not changed:
		return
	_revision += 1
	grid_changed.emit(_revision)


# 将 AStar cell 路径转换为世界坐标并合并连续共线点。
# cell_path：AStarGrid2D 返回的完整导航格路径。
# actor_position：角色当前真实世界坐标。
# target_position：固定目标的精确世界坐标。
func _build_world_path(
	cell_path: Array[Vector2i],
	actor_position: Vector2,
	target_position: Vector2
) -> PackedVector2Array:
	var cells := cell_path.duplicate()
	if not cells.is_empty() and cell_to_world(cells[0]).distance_to(actor_position) <= 1.0:
		cells.remove_at(0)
	var reduced: Array[Vector2i] = []
	for cell: Vector2i in cells:
		if reduced.size() >= 2:
			var previous_direction := reduced[-1] - reduced[-2]
			var next_direction := cell - reduced[-1]
			if previous_direction == next_direction:
				reduced[-1] = cell
				continue
		reduced.append(cell)
	var result := PackedVector2Array()
	for cell: Vector2i in reduced:
		result.append(cell_to_world(cell))
	if result.is_empty() or not result[-1].is_equal_approx(target_position):
		result.append(target_position)
	return result


# 判断导航格是否被当前区域任一 RegionActor 占用。
# cell：准备检查的导航格。
func _cell_has_region_actor(cell: Vector2i) -> bool:
	if not is_instance_valid(_region_ctrl) or not is_instance_valid(_region_ctrl.actors):
		return false
	for child: Node in _region_ctrl.actors.get_children():
		if child is RegionActorCtrl and world_to_cell((child as RegionActorCtrl).global_position) == cell:
			return true
	return false


# 返回节点所属的唯一 RegionCtrl。
# node：准备检查祖先链的节点。
func _find_region(node: Node) -> RegionCtrl:
	var cursor := node.get_parent()
	var found: RegionCtrl = null
	while cursor != null:
		if cursor is RegionCtrl:
			if found != null:
				return null
			found = cursor as RegionCtrl
		cursor = cursor.get_parent()
	return found


# 判断节点或区域以内任一祖先是否已经排队删除。
# node：准备检查的区域后代节点。
func _is_node_pending_deletion(node: Node) -> bool:
	var cursor := node
	while cursor != null and cursor != _region_ctrl:
		if cursor.is_queued_for_deletion():
			return true
		cursor = cursor.get_parent()
	return false


# 初始化失败时清空全部临时网格状态。
# 形参：无。
func _reset_initialization() -> void:
	_grid = null
	_region_ctrl = null
	_initialized = false
	_revision = 0
	_updating = false
	_source_cells.clear()
	_cell_ref_counts.clear()
	_static_cells.clear()


# 判断二维向量两个分量均为有限数。
# value：准备检查的二维向量。
func _is_finite_vector(value: Vector2) -> bool:
	return not is_nan(value.x) and not is_inf(value.x) and not is_nan(value.y) and not is_inf(value.y)
