extends Node2D

# 根部地表正式地图层入口：保存编辑器可维护的 TileMapLayer 分层，并给相机等系统提供地图尺寸。

# 单个地形 tile 的像素尺寸；当前正式生产基线为 32x32 px。
const TILE_SIZE: Vector2i = Vector2i(32, 32)

# 地图宽度，单位是 tile；用于计算相机边界和后续工具校验。
@export var map_width_tiles: int = 96

# 地图高度，单位是 tile；用于计算相机边界和后续工具校验。
@export var map_height_tiles: int = 48


# 返回当前正式地图的像素尺寸。
# 形参：无。
func get_map_size_pixels() -> Vector2:
	return Vector2(map_width_tiles * TILE_SIZE.x, map_height_tiles * TILE_SIZE.y)
