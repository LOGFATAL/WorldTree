extends Node2D
class_name RegionCtrl

# 单个区域的运行时合同：保存区域身份、出生点及画面和物理激活状态。

# 当前区域的稳定字符串 ID。
@export var region_id: StringName = &""

# 当前区域的地图层根节点。
@export var map_layers: Node = null

# 当前区域用于容纳 NPC 等区域角色的节点。
@export var actors: Node2D = null

# 当前区域全部出生点 Marker2D 的父节点。
@export var spawn_points: Node2D = null

# 当前区域负责验证和应用世界解锁效果的控制器。
@export var region_unlock_ctrl: RegionUnlockCtrl = null

# 按 snake_case Spawn ID 索引的出生点。
var _spawns: Dictionary[StringName, Marker2D] = {}

# 区域中 CollisionShape2D 实例 ID 到原始 disabled 状态。
var _collision_shape_states: Dictionary[int, bool] = {}

# 区域中 CollisionPolygon2D 实例 ID 到原始 disabled 状态。
var _collision_polygon_states: Dictionary[int, bool] = {}

# 区域中 Area2D 实例 ID 到原始 monitoring 状态。
var _area_monitoring_states: Dictionary[int, bool] = {}

# 区域中 Area2D 实例 ID 到原始 monitorable 状态。
var _area_monitorable_states: Dictionary[int, bool] = {}

# 区域中 TileMapLayer 实例 ID 到原始碰撞状态。
var _tile_map_collision_states: Dictionary[int, bool] = {}

# 当前区域是否参与画面、物理和交互。
var _is_region_active: bool = true


# 节点就绪时验证区域合同，并保存出生点和物理节点原始状态。
# 形参：无。
func _ready() -> void:
	assert(not region_id.is_empty(), "RegionCtrl：region_id 不能为空。")
	assert(map_layers != null, "RegionCtrl：缺少 MapLayers。")
	assert(map_layers.has_method("get_map_size_pixels"), "RegionCtrl：MapLayers 必须提供 get_map_size_pixels()。")
	assert(actors != null, "RegionCtrl：缺少 Actors。")
	assert(spawn_points != null, "RegionCtrl：缺少 SpawnPoints。")
	assert(is_instance_valid(region_unlock_ctrl), "RegionCtrl：缺少 RegionUnlockCtrl。")
	assert(region_unlock_ctrl.get_parent() == self, "RegionCtrl：RegionUnlockCtrl 必须是区域根节点的直接子节点。")

	_build_spawn_index()
	_capture_activation_states(self)


# 返回指定稳定 ID 对应的区域出生点。
# spawn_id：需要查找的 snake_case Spawn ID。
func get_spawn(spawn_id: StringName) -> Marker2D:
	return _spawns.get(spawn_id) as Marker2D


# 切换当前区域的画面、物理碰撞和 Area2D 检测。
# active：true 恢复原始状态；false 完全停用区域物理和显示。
func set_region_active(active: bool) -> void:
	if _is_region_active == active:
		return

	_is_region_active = active
	visible = active

	for instance_id: int in _collision_shape_states:
		var collision_shape := instance_from_id(instance_id) as CollisionShape2D
		if is_instance_valid(collision_shape):
			collision_shape.disabled = _collision_shape_states[instance_id] if active else true

	for instance_id: int in _collision_polygon_states:
		var collision_polygon := instance_from_id(instance_id) as CollisionPolygon2D
		if is_instance_valid(collision_polygon):
			collision_polygon.disabled = _collision_polygon_states[instance_id] if active else true

	for instance_id: int in _area_monitoring_states:
		var area := instance_from_id(instance_id) as Area2D
		if not is_instance_valid(area):
			continue
		area.monitoring = _area_monitoring_states[instance_id] if active else false
		area.monitorable = _area_monitorable_states[instance_id] if active else false

	for instance_id: int in _tile_map_collision_states:
		var tile_map_layer := instance_from_id(instance_id) as TileMapLayer
		if is_instance_valid(tile_map_layer):
			tile_map_layer.collision_enabled = _tile_map_collision_states[instance_id] if active else false


# 返回当前区域是否参与画面、物理和交互。
# 形参：无。
func is_region_active() -> bool:
	return _is_region_active


# 按 Marker2D 节点名的 snake_case 形式建立 Spawn 索引。
# 形参：无。
func _build_spawn_index() -> void:
	_spawns.clear()

	for child: Node in spawn_points.get_children():
		var marker := child as Marker2D
		assert(marker != null, "RegionCtrl：SpawnPoints 只能包含 Marker2D。")

		var spawn_id := StringName(String(marker.name).to_snake_case())
		assert(not spawn_id.is_empty(), "RegionCtrl：Spawn ID 不能为空。")
		assert(not _spawns.has(spawn_id), "RegionCtrl：存在重复 Spawn ID：%s。" % spawn_id)
		_spawns[spawn_id] = marker


# 递归记录区域内所有需要在激活和停用时恢复的物理状态。
# node：当前正在检查的区域节点。
func _capture_activation_states(node: Node) -> void:
	for child: Node in node.get_children():
		if child is CollisionShape2D:
			var collision_shape := child as CollisionShape2D
			_collision_shape_states[collision_shape.get_instance_id()] = collision_shape.disabled

		elif child is CollisionPolygon2D:
			var collision_polygon := child as CollisionPolygon2D
			_collision_polygon_states[collision_polygon.get_instance_id()] = collision_polygon.disabled

		elif child is Area2D:
			var area := child as Area2D
			_area_monitoring_states[area.get_instance_id()] = area.monitoring
			_area_monitorable_states[area.get_instance_id()] = area.monitorable

		elif child is TileMapLayer:
			var tile_map_layer := child as TileMapLayer
			_tile_map_collision_states[tile_map_layer.get_instance_id()] = tile_map_layer.collision_enabled

		_capture_activation_states(child)
