extends Node2D
class_name PixelCameraFollow

# 像素相机跟随：让 CameraRig 跟随目标，并按真实窗口尺寸显示更多或更少的地图。
# 跟随目标路径；默认指向 WorldObjects 下的玩家节点。
@export var target_path: NodePath = NodePath("../WorldObjects/Player")

# Camera2D 子节点路径；默认指向 CameraRig 下的 Camera2D。
@export var camera_path: NodePath = NodePath("Camera2D")

# 地图层路径；如果该节点提供 get_map_size_pixels()，相机会优先读取真实地图尺寸。
@export var map_layers_path: NodePath = NodePath("../Ground")

# 备用地图像素尺寸；当地图层不可读时使用。
@export var fallback_map_size_pixels: Vector2 = Vector2(3072, 1536)

# 像素缩放倍率；2 表示世界里的 1 像素显示成屏幕上的 2 像素。
@export_range(1, 6, 1) var pixel_zoom: int = 2

# 是否把相机中心吸附到整数像素，避免像素风画面在移动时发虚。
@export var snap_to_integer_pixels: bool = true

# 是否把相机中心限制在地图边界内，避免看到地图外黑边。
@export var clamp_to_map_bounds: bool = true

# 已解析的跟随目标节点。
var _target: Node2D = null

# 已解析的 Camera2D 节点。
var _camera: Camera2D = null

# 当前用于限制相机的地图像素尺寸。
var _map_size_pixels: Vector2 = Vector2.ZERO

# 是否已经提示过目标缺失，避免每帧刷屏。
var _has_warned_missing_target: bool = false


# 场景就绪后解析目标、相机和地图尺寸，并立刻同步一次相机位置。
# 形参：无。
func _ready() -> void:
	_resolve_camera()
	_resolve_target()
	_resolve_map_size()
	_prepare_camera_node()
	_update_camera_position()


# 绑定永久相机需要跟随的运行时目标。
# target：新的相机跟随目标，当前正式目标为永久 Player。
func bind_target(target: Node2D) -> void:
	assert(is_instance_valid(target), "PixelCameraFollow：不能绑定无效目标。")
	_target = target
	_has_warned_missing_target = false


# 绑定当前活动区域的地图层，并重新读取地图像素尺寸。
# map_layers：必须提供 get_map_size_pixels() 的区域地图层节点。
func bind_map_layers(map_layers: Node) -> void:
	assert(is_instance_valid(map_layers), "PixelCameraFollow：不能绑定无效 MapLayers。")
	assert(map_layers.has_method("get_map_size_pixels"), "PixelCameraFollow：MapLayers 缺少 get_map_size_pixels()。")

	var map_size_result: Variant = map_layers.call("get_map_size_pixels")
	assert(map_size_result is Vector2, "PixelCameraFollow：地图尺寸必须是 Vector2。")

	var map_size: Vector2 = map_size_result
	assert(map_size.x > 0.0 and map_size.y > 0.0, "PixelCameraFollow：地图尺寸必须大于零。")
	_map_size_pixels = map_size


# 立即把 CameraRig 吸附到当前目标，不等待下一帧。
# 形参：无。
func snap_to_target() -> void:
	_update_camera_position()


# 每帧把相机移动到玩家附近；窗口尺寸变化后，可见世界范围会自动重新计算。
# 形参 _delta：上一帧到当前帧经过的秒数；当前不需要使用。
func _process(_delta: float) -> void:
	_update_camera_position()


# 解析 Camera2D 子节点。
# 形参：无。
func _resolve_camera() -> void:
	_camera = get_node_or_null(camera_path) as Camera2D
	if _camera == null:
		push_warning("PixelCameraFollow: Camera2D not found: %s" % str(camera_path))


# 解析需要跟随的初始目标。
# 形参：无。
func _resolve_target() -> void:
	var target := get_node_or_null(target_path) as Node2D
	if target != null:
		bind_target(target)
		return

	if not _has_warned_missing_target:
		push_warning("PixelCameraFollow: target not found: %s" % str(target_path))
		_has_warned_missing_target = true


# 解析初始区域地图尺寸；路径不可用时保留备用尺寸。
# 形参：无。
func _resolve_map_size() -> void:
	_map_size_pixels = fallback_map_size_pixels

	var map_layers := get_node_or_null(map_layers_path)
	if map_layers == null:
		return
	if not map_layers.has_method("get_map_size_pixels"):
		push_warning("PixelCameraFollow: MapLayers lacks get_map_size_pixels().")
		return

	bind_map_layers(map_layers)


# 准备 Camera2D 子节点，确保它处于 CameraRig 原点并使用整数缩放。
# 形参：无。
func _prepare_camera_node() -> void:
	if _camera == null:
		return
	_camera.position = Vector2.ZERO
	_camera.zoom = _get_camera_zoom()
	_camera.enabled = true
	_camera.make_current()


# 根据目标位置更新 CameraRig 的全局位置。
# 形参：无。
func _update_camera_position() -> void:
	if _target == null:
		_resolve_target()
		if _target == null:
			return

	if _camera != null:
		_camera.zoom = _get_camera_zoom()

	var desired_position: Vector2 = _target.global_position
	global_position = _get_camera_center_position(desired_position)


# 计算吸附和边界限制后的相机中心点。
# 形参 desired_position：相机希望跟随到的世界坐标，通常是玩家全局坐标。
func _get_camera_center_position(desired_position: Vector2) -> Vector2:
	var result: Vector2 = desired_position
	if clamp_to_map_bounds:
		result = _clamp_to_map_bounds(result)
	if snap_to_integer_pixels:
		result.x = roundf(result.x)
		result.y = roundf(result.y)
	return result


# 把相机中心限制在地图内部；窗口越大，可见世界范围越大，边界限制也会随之变化。
# 形参 desired_position：尚未限制的相机中心世界坐标。
func _clamp_to_map_bounds(desired_position: Vector2) -> Vector2:
	var result: Vector2 = desired_position
	var half_visible_world: Vector2 = _get_visible_world_size() * 0.5
	var min_position: Vector2 = half_visible_world
	var max_position: Vector2 = _map_size_pixels - half_visible_world

	if max_position.x < min_position.x:
		result.x = _map_size_pixels.x * 0.5
	else:
		result.x = clampf(result.x, min_position.x, max_position.x)

	if max_position.y < min_position.y:
		result.y = _map_size_pixels.y * 0.5
	else:
		result.y = clampf(result.y, min_position.y, max_position.y)

	return result


# 返回当前窗口下相机能看见的世界像素尺寸。
# 形参：无。
func _get_visible_world_size() -> Vector2:
	var viewport_size: Vector2 = get_viewport_rect().size
	var zoom_value: float = float(maxi(pixel_zoom, 1))
	return viewport_size / zoom_value


# 返回 Camera2D 应使用的整数缩放。
# 形参：无。
func _get_camera_zoom() -> Vector2:
	var zoom_value: float = float(maxi(pixel_zoom, 1))
	return Vector2(zoom_value, zoom_value)