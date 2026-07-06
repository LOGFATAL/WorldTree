extends SceneTree

# 生成根部地表正式地图层资源：把占位 tile 写入 TileSet，并生成可在编辑器里继续绘制的 TileMapLayer 场景。

# 输出 TileSet 资源路径；后续正式地形 tile 也优先替换这个资源。
const TILE_SET_PATH: String = "res://assets/tilesets/root_surface_formal_terrain.tres"

# 输出正式地图层场景路径；root_surface_formal.tscn 会实例化这个场景。
const MAP_LAYERS_SCENE_PATH: String = "res://scenes/world/root_surface/root_surface_formal_map_layers.tscn"

# 正式地图层根脚本路径；该脚本提供地图尺寸接口。
const MAP_LAYERS_SCRIPT_PATH: String = "res://scripts/world/root_surface_formal_map_layers.gd"

# 地形 tile 的像素尺寸；当前第一正式切片使用 32x32 px。
const TILE_SIZE: Vector2i = Vector2i(32, 32)

# 地图宽度，单位是 tile。
const MAP_WIDTH_TILES: int = 96

# 地图高度，单位是 tile。
const MAP_HEIGHT_TILES: int = 48

# tile 稳定 ID：苔藓地表。
const TILE_MOSS: StringName = &"moss"

# tile 稳定 ID：泥土地表。
const TILE_DIRT: StringName = &"dirt"

# tile 稳定 ID：石路地表。
const TILE_STONE_PATH: StringName = &"stone_path"

# tile 稳定 ID：污染地表。
const TILE_POLLUTION: StringName = &"pollution"

# tile 稳定 ID：水体地表。
const TILE_WATER: StringName = &"water"

# tile 稳定 ID：复苏地表。
const TILE_REVIVAL: StringName = &"revival"

# 地形贴图路径表；键是 tile 稳定 ID，值是当前占位 PNG 路径。
const TILE_TEXTURE_PATHS: Dictionary = {
	TILE_MOSS: "res://assets/art/placeholder/tiles/terrain_moss_32.png",
	TILE_DIRT: "res://assets/art/placeholder/tiles/terrain_dirt_32.png",
	TILE_STONE_PATH: "res://assets/art/placeholder/tiles/terrain_stone_path_32.png",
	TILE_POLLUTION: "res://assets/art/placeholder/tiles/terrain_pollution_32.png",
	TILE_WATER: "res://assets/art/placeholder/tiles/terrain_water_32.png",
	TILE_REVIVAL: "res://assets/art/placeholder/tiles/terrain_revival_32.png",
}

# tile 稳定 ID 到 TileSet source_id 的运行时映射。
var _source_ids: Dictionary = {}


# 脚本入口：延后一帧执行生成流程，避免在 SceneTree 初始化阶段直接保存资源和退出。
# 形参：无。
func _init() -> void:
	process_frame.connect(_run_generation)


# 执行生成流程并按结果退出命令行进程。
# 形参：无。
func _run_generation() -> void:
	var result: Error = _generate()
	if result != OK:
		push_error("生成根部地表正式地图层失败，错误码：%s" % str(result))
		quit(1)
		return

	print("已生成根部地表正式地图层：%s" % MAP_LAYERS_SCENE_PATH)
	quit(0)


# 执行完整生成流程。
# 形参：无。
func _generate() -> Error:
	_source_ids.clear()

	var tile_set: TileSet = _build_tile_set()
	var tile_set_save_result: Error = ResourceSaver.save(tile_set, TILE_SET_PATH)
	if tile_set_save_result != OK:
		return tile_set_save_result

	var saved_tile_set: TileSet = ResourceLoader.load(TILE_SET_PATH) as TileSet
	if saved_tile_set == null:
		return ERR_CANT_OPEN

	var root: Node2D = _build_map_layers_scene(saved_tile_set)
	var scene: PackedScene = PackedScene.new()
	var pack_result: Error = scene.pack(root)
	if pack_result != OK:
		root.free()
		return pack_result

	var scene_save_result: Error = ResourceSaver.save(scene, MAP_LAYERS_SCENE_PATH)
	root.free()
	return scene_save_result


# 创建正式地形 TileSet，并记录每种 tile 的 source_id。
# 形参：无。
func _build_tile_set() -> TileSet:
	var tile_set: TileSet = TileSet.new()
	tile_set.tile_size = TILE_SIZE

	for tile_key_variant: Variant in TILE_TEXTURE_PATHS.keys():
		var tile_key: StringName = StringName(tile_key_variant)
		var texture_path: String = str(TILE_TEXTURE_PATHS[tile_key])
		var texture: Texture2D = ResourceLoader.load(texture_path) as Texture2D
		if texture == null:
			push_error("缺少地形贴图：%s" % texture_path)
			continue

		var atlas_source: TileSetAtlasSource = TileSetAtlasSource.new()
		atlas_source.texture = texture
		atlas_source.texture_region_size = TILE_SIZE
		atlas_source.create_tile(Vector2i.ZERO)

		var source_id: int = tile_set.add_source(atlas_source)
		_source_ids[tile_key] = source_id

	return tile_set


# 创建正式地图层场景根节点与所有 TileMapLayer 子节点。
# 形参 tile_set：要绑定到各地图层的正式 TileSet 资源。
func _build_map_layers_scene(tile_set: TileSet) -> Node2D:
	var root: Node2D = Node2D.new()
	root.name = "RootSurfaceFormalMapLayers"

	var root_script: Script = ResourceLoader.load(MAP_LAYERS_SCRIPT_PATH) as Script
	root.set_script(root_script)
	root.set("map_width_tiles", MAP_WIDTH_TILES)
	root.set("map_height_tiles", MAP_HEIGHT_TILES)

	var terrain_base: TileMapLayer = _create_layer(root, "TerrainBase", tile_set, -30)
	var terrain_path: TileMapLayer = _create_layer(root, "TerrainPath", tile_set, -29)
	var terrain_water: TileMapLayer = _create_layer(root, "TerrainWater", tile_set, -28)
	var terrain_pollution: TileMapLayer = _create_layer(root, "TerrainPollution", tile_set, -27)
	var terrain_revival: TileMapLayer = _create_layer(root, "TerrainRevival", tile_set, -26)
	var terrain_detail: TileMapLayer = _create_layer(root, "TerrainDetail", tile_set, -25)

	var map_bounds_guide: Node2D = Node2D.new()
	map_bounds_guide.name = "MapBoundsGuide"
	map_bounds_guide.z_index = -10
	root.add_child(map_bounds_guide)
	map_bounds_guide.owner = root

	_fill_base(terrain_base)
	_paint_path_layer(terrain_path)
	_paint_water_layer(terrain_water)
	_paint_pollution_layer(terrain_pollution)
	_paint_revival_layer(terrain_revival)
	_paint_detail_layer(terrain_detail)

	return root


# 创建单个 TileMapLayer，并挂到正式地图层根节点下。
# 形参 root：正式地图层根节点；layer_name：地图层节点名；tile_set：绑定的 TileSet；z_index：显示排序值。
func _create_layer(root: Node2D, layer_name: String, tile_set: TileSet, z_index: int) -> TileMapLayer:
	var layer: TileMapLayer = TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = tile_set
	layer.z_index = z_index
	root.add_child(layer)
	layer.owner = root
	return layer


# 填充基础地表层，边缘用泥土提示地图范围，中间以苔藓为主。
# 形参 layer：要填充的基础地表 TileMapLayer。
func _fill_base(layer: TileMapLayer) -> void:
	for y: int in range(MAP_HEIGHT_TILES):
		for x: int in range(MAP_WIDTH_TILES):
			var tile_key: StringName = TILE_MOSS
			if x < 6 or x > MAP_WIDTH_TILES - 7 or y < 3 or y > MAP_HEIGHT_TILES - 4:
				tile_key = TILE_DIRT
			elif (x + y * 2) % 17 == 0:
				tile_key = TILE_DIRT
			_set_tile(layer, Vector2i(x, y), tile_key)


# 绘制石路层。
# 形参 layer：石路 TileMapLayer。
func _paint_path_layer(layer: TileMapLayer) -> void:
	_paint_line(layer, Vector2i(12, 16), Vector2i(24, 16), TILE_STONE_PATH)
	_paint_line(layer, Vector2i(16, 14), Vector2i(16, 20), TILE_STONE_PATH)
	_paint_line(layer, Vector2i(20, 16), Vector2i(24, 18), TILE_STONE_PATH)


# 绘制水体层。
# 形参 layer：水体 TileMapLayer。
func _paint_water_layer(layer: TileMapLayer) -> void:
	_paint_rect(layer, Rect2i(11, 15, 3, 3), TILE_WATER)


# 绘制污染层。
# 形参 layer：污染 TileMapLayer。
func _paint_pollution_layer(layer: TileMapLayer) -> void:
	_paint_rect(layer, Rect2i(10, 14, 5, 5), TILE_POLLUTION)
	_paint_rect(layer, Rect2i(26, 18, 3, 3), TILE_POLLUTION)


# 绘制复苏预览层。
# 形参 layer：复苏 TileMapLayer。
func _paint_revival_layer(layer: TileMapLayer) -> void:
	_paint_rect(layer, Rect2i(14, 12, 5, 4), TILE_REVIVAL)


# 绘制细节覆盖层，当前用于废墟周边的泥地提示。
# 形参 layer：细节 TileMapLayer。
func _paint_detail_layer(layer: TileMapLayer) -> void:
	_paint_rect(layer, Rect2i(23, 17, 5, 4), TILE_DIRT)


# 在矩形范围内绘制指定 tile。
# 形参 layer：目标 TileMapLayer；rect：格子矩形范围；tile_key：要绘制的 tile 稳定 ID。
func _paint_rect(layer: TileMapLayer, rect: Rect2i, tile_key: StringName) -> void:
	for y: int in range(rect.position.y, rect.position.y + rect.size.y):
		for x: int in range(rect.position.x, rect.position.x + rect.size.x):
			_set_tile(layer, Vector2i(x, y), tile_key)


# 绘制横竖折线路径。
# 形参 layer：目标 TileMapLayer；start：起点格；end：终点格；tile_key：要绘制的 tile 稳定 ID。
func _paint_line(layer: TileMapLayer, start: Vector2i, end: Vector2i, tile_key: StringName) -> void:
	var current: Vector2i = start
	while current.x != end.x:
		_set_tile(layer, current, tile_key)
		current.x += _signi(end.x - current.x)
	while current.y != end.y:
		_set_tile(layer, current, tile_key)
		current.y += _signi(end.y - current.y)
	_set_tile(layer, end, tile_key)


# 在指定地图层的指定格子设置 tile。
# 形参 layer：目标 TileMapLayer；cell：格子坐标；tile_key：要设置的 tile 稳定 ID。
func _set_tile(layer: TileMapLayer, cell: Vector2i, tile_key: StringName) -> void:
	if not _source_ids.has(tile_key):
		return

	var source_id: int = int(_source_ids[tile_key])
	layer.set_cell(cell, source_id, Vector2i.ZERO, 0)


# 返回整数方向，用于逐格绘制折线路径。
# 形参 value：需要判断方向的整数差值。
func _signi(value: int) -> int:
	if value < 0:
		return -1
	if value > 0:
		return 1
	return 0
