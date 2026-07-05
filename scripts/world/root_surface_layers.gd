extends Node2D

# 根部地表地图层：运行时创建 MVP 用 TileSet 和 TileMapLayer，占位验证地图尺寸与层级。
# 苔藓地表 tile 的稳定键。
const TILE_MOSS: StringName = &"moss"

# 泥土地表 tile 的稳定键。
const TILE_DIRT: StringName = &"dirt"

# 石路 tile 的稳定键。
const TILE_STONE_PATH: StringName = &"stone_path"

# 污染地表 tile 的稳定键。
const TILE_POLLUTION: StringName = &"pollution"

# 水面 tile 的稳定键。
const TILE_WATER: StringName = &"water"

# 复苏地表 tile 的稳定键。
const TILE_REVIVAL: StringName = &"revival"

# 地图瓦片尺寸；当前项目正式基线为 32x32 px。
const TILE_SIZE: Vector2i = Vector2i(32, 32)

# 地形贴图路径表；键是稳定 tile 键，值是工程占位 PNG 路径。
const TILE_TEXTURE_PATHS: Dictionary = {
	TILE_MOSS: "res://assets/art/placeholder/tiles/terrain_moss_32.png",
	TILE_DIRT: "res://assets/art/placeholder/tiles/terrain_dirt_32.png",
	TILE_STONE_PATH: "res://assets/art/placeholder/tiles/terrain_stone_path_32.png",
	TILE_POLLUTION: "res://assets/art/placeholder/tiles/terrain_pollution_32.png",
	TILE_WATER: "res://assets/art/placeholder/tiles/terrain_water_32.png",
	TILE_REVIVAL: "res://assets/art/placeholder/tiles/terrain_revival_32.png",
}

# 是否在场景就绪时自动生成地图层。
@export var build_on_ready: bool = true

# 地图宽度，单位是 32px tile；96 格对应 3072px，明显大于 1024px 设计视口，便于相机横向跟随。
@export var map_width_tiles: int = 96

# 地图高度，单位是 32px tile；48 格对应 1536px，明显大于 576px 设计视口，便于相机纵向跟随。
@export var map_height_tiles: int = 48

# 运行时创建的 TileSet；不直接落盘，后续布局稳定后可改成正式资源。
var _tile_set: TileSet = null

# tile 稳定键到 TileSet source_id 的映射。
var _source_ids: Dictionary = {}

# 基础地形层，铺满整个当前 MVP 地图。
var _terrain_base: TileMapLayer = null

# 覆盖地形层，用于石路、水体、污染、复苏预览等局部覆盖。
var _terrain_overlay: TileMapLayer = null

# 地图边界参考节点；后续可挂调试线框或摄像机边界数据。
var _map_bounds_guide: Node2D = null


# 场景就绪后按配置自动生成地图层。
# 形参：无。
func _ready() -> void:
	if build_on_ready:
		rebuild_layers()


# 重建 TileSet 和 TileMapLayer；后续调试按钮或工具脚本也可以调用。
# 形参：无。
func rebuild_layers() -> void:
	_clear_generated_layers()
	_tile_set = _build_tile_set()
	_create_layers()
	_fill_base()
	_paint_overlay()


# 返回地图像素尺寸，供相机边界或调试系统读取。
# 形参：无。
func get_map_size_pixels() -> Vector2:
	return Vector2(map_width_tiles * TILE_SIZE.x, map_height_tiles * TILE_SIZE.y)


# 清理已经生成过的层，避免重复创建。
# 形参：无。
func _clear_generated_layers() -> void:
	for child in get_children():
		child.queue_free()
	_source_ids.clear()
	_terrain_base = null
	_terrain_overlay = null
	_map_bounds_guide = null


# 创建占位 TileSet，并记录每种 tile 的 source_id。
# 形参：无。
func _build_tile_set() -> TileSet:
	var tile_set: TileSet = TileSet.new()
	tile_set.tile_size = TILE_SIZE

	for tile_key_variant in TILE_TEXTURE_PATHS.keys():
		var tile_key: StringName = StringName(tile_key_variant)
		var texture_path: String = str(TILE_TEXTURE_PATHS[tile_key])
		var texture: Texture2D = load(texture_path) as Texture2D
		if texture == null:
			push_error("RootSurfaceLayers: missing tile texture: %s" % texture_path)
			continue

		var atlas_source: TileSetAtlasSource = TileSetAtlasSource.new()
		atlas_source.texture = texture
		atlas_source.texture_region_size = TILE_SIZE
		atlas_source.create_tile(Vector2i.ZERO)

		var source_id: int = tile_set.add_source(atlas_source)
		_source_ids[tile_key] = source_id

	return tile_set


# 创建基础层、覆盖层和边界参考节点。
# 形参：无。
func _create_layers() -> void:
	_terrain_base = TileMapLayer.new()
	_terrain_base.name = "TerrainBase"
	_terrain_base.tile_set = _tile_set
	_terrain_base.z_index = -20
	add_child(_terrain_base)

	_terrain_overlay = TileMapLayer.new()
	_terrain_overlay.name = "TerrainOverlay"
	_terrain_overlay.tile_set = _tile_set
	_terrain_overlay.z_index = -19
	add_child(_terrain_overlay)

	_map_bounds_guide = Node2D.new()
	_map_bounds_guide.name = "MapBoundsGuide"
	_map_bounds_guide.z_index = -10
	add_child(_map_bounds_guide)


# 填充基础地形；边缘用泥地提示地图范围，中间以苔藓为主。
# 形参：无。
func _fill_base() -> void:
	if _terrain_base == null:
		return

	for y in range(map_height_tiles):
		for x in range(map_width_tiles):
			var tile_key: StringName = TILE_MOSS
			if x < 6 or x > map_width_tiles - 7 or y < 3 or y > map_height_tiles - 4:
				tile_key = TILE_DIRT
			elif (x + y * 2) % 17 == 0:
				tile_key = TILE_DIRT
			_set_tile(_terrain_base, Vector2i(x, y), tile_key)


# 绘制覆盖地形：石路、污水区、复苏预览区和废墟周边。
# 形参：无。
func _paint_overlay() -> void:
	if _terrain_overlay == null:
		return

	_paint_line(_terrain_overlay, Vector2i(12, 16), Vector2i(24, 16), TILE_STONE_PATH)
	_paint_line(_terrain_overlay, Vector2i(16, 14), Vector2i(16, 20), TILE_STONE_PATH)
	_paint_line(_terrain_overlay, Vector2i(20, 16), Vector2i(24, 18), TILE_STONE_PATH)

	_paint_rect(_terrain_overlay, Rect2i(10, 14, 5, 5), TILE_POLLUTION)
	_paint_rect(_terrain_overlay, Rect2i(11, 15, 3, 3), TILE_WATER)

	_paint_rect(_terrain_overlay, Rect2i(14, 12, 5, 4), TILE_REVIVAL)

	_paint_rect(_terrain_overlay, Rect2i(23, 17, 5, 4), TILE_DIRT)
	_paint_rect(_terrain_overlay, Rect2i(26, 18, 3, 3), TILE_POLLUTION)


# 在矩形范围绘制指定 tile。
# 形参 layer：目标 TileMapLayer；rect：格子矩形；tile_key：稳定 tile 键。
func _paint_rect(layer: TileMapLayer, rect: Rect2i, tile_key: StringName) -> void:
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			_set_tile(layer, Vector2i(x, y), tile_key)


# 绘制横竖折线路径。
# 形参 layer：目标 TileMapLayer；start：起点格；end：终点格；tile_key：稳定 tile 键。
func _paint_line(layer: TileMapLayer, start: Vector2i, end: Vector2i, tile_key: StringName) -> void:
	var current: Vector2i = start
	while current.x != end.x:
		_set_tile(layer, current, tile_key)
		current.x += _signi(end.x - current.x)
	while current.y != end.y:
		_set_tile(layer, current, tile_key)
		current.y += _signi(end.y - current.y)
	_set_tile(layer, end, tile_key)


# 在指定层和格子上设置 tile。
# 形参 layer：目标 TileMapLayer；cell：格子坐标；tile_key：稳定 tile 键。
func _set_tile(layer: TileMapLayer, cell: Vector2i, tile_key: StringName) -> void:
	if not _source_ids.has(tile_key):
		return
	var source_id: int = int(_source_ids[tile_key])
	layer.set_cell(cell, source_id, Vector2i.ZERO, 0)


# 返回整数方向，避免浮点 sign 参与格子坐标。
# 形参 value：需要判断方向的整数差值。
func _signi(value: int) -> int:
	if value < 0:
		return -1
	if value > 0:
		return 1
	return 0