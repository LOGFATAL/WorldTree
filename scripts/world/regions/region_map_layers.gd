extends Node2D
class_name RegionMapLayers

# 占位区域地图层入口：向永久相机提供当前区域的像素尺寸。

# 当前区域的完整地图像素尺寸。
@export var map_size_pixels: Vector2 = Vector2(1024.0, 576.0)


# 节点就绪时验证地图尺寸。
# 形参：无。
func _ready() -> void:
	assert(map_size_pixels.x > 0.0 and map_size_pixels.y > 0.0, "RegionMapLayers：地图像素尺寸必须大于零。")


# 返回当前区域用于相机边界计算的像素尺寸。
# 形参：无。
func get_map_size_pixels() -> Vector2:
	return map_size_pixels
