@tool
extends Node2D

const TILE = 96.0
const MAP_W = 48
const MAP_H = 32

var day = 1
var polluted_water = 0
var clean_water = 0
var tree_water = 0
var revived = false
var root_cellar_revealed = false
var show_blockout_overlay = false
var show_hud = true
var message = "WASD / 方向键移动，E / Space 交互。先去左侧污水池采水。F2 隐藏提示。"
var message_timer = 0.0
var _debug_toggle_held = false
var _hud_toggle_held = false
var _player_position = Vector2(14.9, 22.3) * TILE

var _interaction_points = [
	{
		"id": "polluted_pool_01",
		"name": "污水池",
		"center": Vector2(8, 12),
		"radius": 3.4,
		"color": Color(0.72, 0.18, 1.0, 0.75),
	},
	{
		"id": "simple_purifier_01",
		"name": "简陋净化器",
		"center": Vector2(38, 17),
		"radius": 2.2,
		"color": Color(0.16, 0.83, 0.95, 0.8),
	},
	{
		"id": "world_tree_feed_point",
		"name": "世界树供水点",
		"center": Vector2(24, 14),
		"radius": 2.0,
		"color": Color(0.48, 0.93, 0.66, 0.85),
	},
	{
		"id": "treehouse_bed",
		"name": "树屋床铺",
		"center": Vector2(14, 20),
		"radius": 2.3,
		"color": Color(1.0, 0.7, 0.25, 0.8),
	},
	{
		"id": "old_basin_ruin_01",
		"name": "废弃净水池",
		"center": Vector2(25, 24),
		"radius": 3.2,
		"color": Color(0.2, 0.65, 0.85, 0.65),
	},
]


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()
		return

	var debug_pressed = Input.is_key_pressed(KEY_F1)
	if debug_pressed and not _debug_toggle_held:
		show_blockout_overlay = not show_blockout_overlay
		if show_blockout_overlay:
			_set_message("调试层已开启。")
		else:
			_set_message("调试层已关闭。")
	_debug_toggle_held = debug_pressed

	var hud_pressed = Input.is_key_pressed(KEY_F2)
	if hud_pressed and not _hud_toggle_held:
		show_hud = not show_hud
		if show_hud:
			_set_message("提示层已开启。")
	_hud_toggle_held = hud_pressed

	if message_timer > 0.0:
		message_timer = max(0.0, message_timer - delta)
	queue_redraw()


func _draw() -> void:
	if show_blockout_overlay:
		_draw_base_ground()
		_draw_revived_patch()
		_draw_stone_paths()
		_draw_water_and_corruption()
		_draw_large_set_pieces()
		_draw_interaction_markers()
		_draw_grid()
	else:
		_draw_story_feedback()
	if show_hud:
		_draw_hud()


func get_walk_position(current_position: Vector2, desired_position: Vector2) -> Vector2:
	var clamped = desired_position
	clamped.x = clamp(clamped.x, 16.0, MAP_W * TILE - 16.0)
	clamped.y = clamp(clamped.y, 16.0, MAP_H * TILE - 16.0)

	if not _is_blocked(clamped):
		return clamped

	var x_only = Vector2(clamped.x, current_position.y)
	if not _is_blocked(x_only):
		return x_only

	var y_only = Vector2(current_position.x, clamped.y)
	if not _is_blocked(y_only):
		return y_only

	return current_position


func update_player_position(world_position: Vector2) -> void:
	_player_position = world_position
	queue_redraw()


func try_interact(player_position: Vector2) -> void:
	var tile_position = player_position / TILE

	if root_cellar_revealed and tile_position.distance_to(Vector2(24, 14)) <= 2.0:
		_set_message("根下遗迹入口已经打开。下一步要制作地下室场景。")
		return

	var nearest = null
	var nearest_distance = 999.0
	for point in _interaction_points:
		var distance = tile_position.distance_to(point["center"])
		if distance <= point["radius"] and distance < nearest_distance:
			nearest = point
			nearest_distance = distance

	if nearest == null:
		_set_message("这里没有可交互目标。沿着石路去发光位置看看。")
		return

	match nearest["id"]:
		"polluted_pool_01":
			polluted_water += 1
			_set_message("获得污水 +1。把它带到右侧净化器。")
		"simple_purifier_01":
			if polluted_water <= 0:
				_set_message("净化器需要污水。先去左侧污水池采集。")
			else:
				polluted_water -= 1
				clean_water += 1
				_set_message("获得淡水 +1。把淡水带回世界树。")
		"world_tree_feed_point":
			if clean_water <= 0:
				_set_message("世界树需要淡水。先净化污水。")
			else:
				clean_water -= 1
				tree_water += 1
				_set_message("世界树吸收了淡水。回树屋睡觉，进入夜晚结算。")
		"treehouse_bed":
			_resolve_sleep()
		"old_basin_ruin_01":
			_set_message("发现废弃净水池。它会成为根下遗迹后的第一个修复目标。")


func _resolve_sleep() -> void:
	day += 1
	if tree_water > 0:
		tree_water = 0
		revived = true
		root_cellar_revealed = true
		_set_message("清晨：根须亮起，苔藓复苏，隐藏入口打开了。")
	else:
		_set_message("清晨：昨夜没有淡水被吸收，土地依旧干涸。")


func _set_message(text: String) -> void:
	message = text
	message_timer = 5.0
	queue_redraw()


func _is_blocked(world_position: Vector2) -> bool:
	for rect in _blocking_rects():
		if rect.has_point(world_position):
			return true
	return false


func _blocking_rects() -> Array:
	return [
		_tile_rect(16, 0, 16, 12), # trunk
		_tile_rect(2, 8, 12, 8), # polluted pool
		_tile_rect(36, 14, 5, 5), # purifier platform core
		_tile_rect(20, 22, 12, 7), # ruined basin wall/water
		_tile_rect(11, 17, 6, 4), # treehouse body
	]


func _draw_base_ground() -> void:
	for y in range(MAP_H):
		for x in range(MAP_W):
			var edge = x
			if y < edge:
				edge = y
			var right_edge = MAP_W - 1 - x
			if right_edge < edge:
				edge = right_edge
			var bottom_edge = MAP_H - 1 - y
			if bottom_edge < edge:
				edge = bottom_edge
			var jitter = _tile_jitter(x, y) * 0.012
			var color = Color(0.26 + jitter, 0.21 + jitter, 0.13 + jitter)
			if edge <= 1:
				color = Color(0.11, 0.11, 0.15)
			draw_rect(_tile_rect(x, y, 1, 1), color)
			if _tile_hash(x, y, 7) == 0:
				var start = Vector2(x * TILE + 6.0, y * TILE + 8.0)
				draw_line(start, start + Vector2(14.0, 8.0), Color(0.08, 0.07, 0.06, 0.45), 1.0)


func _draw_revived_patch() -> void:
	var center = Vector2(24.0, 17.0)
	var should_draw = revived
	for y in range(10, 24):
		for x in range(14, 34):
			var normalized = Vector2((float(x) - center.x) / 6.0, (float(y) - center.y) / 4.0)
			if normalized.length() <= 1.0:
				var color = Color(0.22, 0.30, 0.14, 0.35)
				if should_draw:
					color = Color(0.19, 0.38, 0.18, 0.75)
				draw_rect(_tile_rect(x, y, 1, 1), color)
				if _tile_hash(x, y, 3) == 0:
					draw_circle(Vector2(x * TILE + 17.0, y * TILE + 16.0), 2.0, Color(0.46, 0.76, 0.28, 0.7))


func _draw_stone_paths() -> void:
	var rects = [
		_tile_rect(13, 15, 20, 3),
		_tile_rect(13, 18, 6, 5),
		_tile_rect(22, 16, 5, 8),
		_tile_rect(34, 14, 8, 6),
		_tile_rect(18, 23, 17, 8),
		_tile_rect(7, 14, 8, 5),
	]

	for rect in rects:
		_draw_stone_rect(rect)


func _draw_stone_rect(rect: Rect2) -> void:
	var x0 = int(rect.position.x / TILE)
	var y0 = int(rect.position.y / TILE)
	var w = int(rect.size.x / TILE)
	var h = int(rect.size.y / TILE)
	for y in range(y0, y0 + h):
		for x in range(x0, x0 + w):
			var color = Color(
				0.48 + _tile_jitter(x, y) * 0.018,
				0.40 + _tile_jitter(x + 2, y) * 0.014,
				0.27 + _tile_jitter(x, y + 3) * 0.01
			)
			draw_rect(_tile_rect(x, y, 1, 1), color)
			draw_rect(_tile_rect(x, y, 1, 1), Color(0.22, 0.18, 0.13, 0.45), false, 1.0)


func _draw_water_and_corruption() -> void:
	_draw_ellipse(_tile_center(Vector2(8, 12)), Vector2(6.0, 4.0) * TILE, Color(0.12, 0.02, 0.23, 0.9))
	_draw_ellipse(_tile_center(Vector2(8, 12)), Vector2(4.4, 2.6) * TILE, Color(0.34, 0.05, 0.52, 0.92))
	_draw_ellipse(_tile_center(Vector2(8, 12)), Vector2(2.8, 1.4) * TILE, Color(0.68, 0.15, 1.0, 0.65))

	_draw_ellipse(_tile_center(Vector2(42, 23)), Vector2(4.5, 3.0) * TILE, Color(0.10, 0.02, 0.20, 0.9))
	_draw_ellipse(_tile_center(Vector2(42, 23)), Vector2(2.8, 1.6) * TILE, Color(0.56, 0.10, 0.82, 0.65))

	draw_rect(_tile_rect(20, 24, 12, 5), Color(0.05, 0.28, 0.32, 0.95))
	draw_rect(_tile_rect(21, 25, 10, 3), Color(0.10, 0.55, 0.62, 0.8))
	for i in range(18):
		var x = 21.0 + float((i * 7) % 10)
		var y = 25.0 + float((i * 5) % 3)
		draw_circle(_tile_center(Vector2(x, y)), 2.0, Color(0.35, 0.95, 1.0, 0.75))


func _draw_large_set_pieces() -> void:
	# World Tree root mass and trunk.
	_draw_ellipse(_tile_center(Vector2(24, 13)), Vector2(12.0, 6.0) * TILE, Color(0.18, 0.12, 0.08, 0.82))
	draw_rect(_tile_rect(17, 0, 14, 14), Color(0.28, 0.17, 0.09, 0.96))
	for i in range(12):
		var x = 17.0 + float(i)
		draw_line(_tile_center(Vector2(x, 0)), _tile_center(Vector2(x + sin(float(i)) * 1.5, 14)), Color(0.55, 0.36, 0.18, 0.72), 3.0)

	var roots = [
		[Vector2(23, 13), Vector2(18, 17), Vector2(14, 21), Vector2(12, 26)],
		[Vector2(25, 13), Vector2(30, 17), Vector2(36, 18), Vector2(40, 20)],
		[Vector2(24, 14), Vector2(24, 19), Vector2(24, 24), Vector2(24, 29)],
		[Vector2(20, 13), Vector2(15, 15), Vector2(9, 15)],
		[Vector2(28, 14), Vector2(33, 18), Vector2(41, 23)],
	]
	for root in roots:
		_draw_root(root)

	draw_rect(_tile_rect(23, 14, 3, 3), Color(0.08, 0.07, 0.05, 0.9))
	draw_rect(_tile_rect(23, 14, 3, 3), Color(0.58, 0.38, 0.16, 0.9), false, 2.0)
	if root_cellar_revealed:
		_draw_ellipse(_tile_center(Vector2(24, 14)), Vector2(1.2, 0.8) * TILE, Color(0.02, 0.04, 0.08, 1.0))
		_draw_ellipse(_tile_center(Vector2(24, 14)), Vector2(1.5, 1.0) * TILE, Color(0.10, 0.72, 0.78, 0.22))

	# Treehouse.
	draw_rect(_tile_rect(12, 18, 5, 4), Color(0.28, 0.17, 0.09, 1.0))
	draw_rect(_tile_rect(11, 17, 7, 1), Color(0.17, 0.10, 0.06, 1.0))
	draw_rect(_tile_rect(14, 21, 1, 2), Color(0.08, 0.06, 0.04, 1.0))

	# Purifier.
	draw_rect(_tile_rect(36, 13, 4, 5), Color(0.26, 0.28, 0.25, 1.0))
	draw_circle(_tile_center(Vector2(38, 15)), 24.0, Color(0.07, 0.53, 0.62, 1.0))
	draw_circle(_tile_center(Vector2(38, 15)), 34.0, Color(0.20, 0.93, 1.0, 0.18))
	draw_line(_tile_center(Vector2(38, 13)), _tile_center(Vector2(38, 16)), Color(0.35, 0.96, 1.0, 0.95), 3.0)

	# Basin ruins.
	draw_rect(_tile_rect(19, 23, 14, 7), Color(0.23, 0.20, 0.15, 1.0), false, 6.0)
	draw_rect(_tile_rect(21, 25, 10, 3), Color(0.08, 0.38, 0.44, 0.9))


func _draw_root(points: Array) -> void:
	var packed = PackedVector2Array()
	for point in points:
		packed.append(_tile_center(point))
	for i in range(packed.size() - 1):
		draw_line(packed[i], packed[i + 1], Color(0.08, 0.05, 0.03, 1.0), 13.0)
		draw_line(packed[i], packed[i + 1], Color(0.32, 0.20, 0.10, 1.0), 8.0)
		draw_line(packed[i], packed[i + 1], Color(0.58, 0.36, 0.18, 0.75), 2.0)


func _draw_interaction_markers() -> void:
	for point in _interaction_points:
		draw_circle(_tile_center(point["center"]), 10.0, point["color"])
		draw_circle(_tile_center(point["center"]), point["radius"] * TILE, Color(point["color"].r, point["color"].g, point["color"].b, 0.08))

	if root_cellar_revealed:
		draw_circle(_tile_center(Vector2(24, 14)), 13.0, Color(0.65, 1.0, 0.95, 0.95))


func _draw_story_feedback() -> void:
	if not root_cellar_revealed:
		return

	var center = _tile_center(Vector2(24, 14))
	_draw_ellipse(center, Vector2(58.0, 32.0), Color(0.05, 0.10, 0.12, 0.62))
	_draw_ellipse(center, Vector2(72.0, 42.0), Color(0.18, 0.95, 0.88, 0.13))
	draw_circle(center, 9.0, Color(0.55, 1.0, 0.92, 0.9))


func _draw_grid() -> void:
	for x in range(MAP_W + 1):
		var alpha_x = 0.025
		if x % 4 == 0:
			alpha_x = 0.08
		draw_line(Vector2(x * TILE, 0), Vector2(x * TILE, MAP_H * TILE), Color(1, 1, 1, alpha_x), 1.0)
	for y in range(MAP_H + 1):
		var alpha_y = 0.025
		if y % 4 == 0:
			alpha_y = 0.08
		draw_line(Vector2(0, y * TILE), Vector2(MAP_W * TILE, y * TILE), Color(1, 1, 1, alpha_y), 1.0)


func _draw_hud() -> void:
	var panel = Rect2(Vector2(16, 16), Vector2(760, 108))
	draw_rect(panel, Color(0.02, 0.025, 0.035, 0.62))
	draw_rect(panel, Color(0.85, 0.70, 0.35, 0.50), false, 2.0)
	var font = ThemeDB.fallback_font
	var hud = "第 %d 天   污水：%d   淡水：%d   世界树储水：%d" % [day, polluted_water, clean_water, tree_water]
	draw_string(font, Vector2(30, 46), hud, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(0.95, 0.90, 0.76))
	draw_string(font, Vector2(30, 78), message, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.84, 0.95, 0.90))
	draw_string(font, Vector2(30, 106), _get_nearby_prompt(), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.98, 0.82, 0.42))


func _get_nearby_prompt() -> String:
	if _player_position == null:
		return ""
	var tile_position = _player_position / TILE

	if root_cellar_revealed and tile_position.distance_to(Vector2(24, 14)) <= 2.0:
		return "靠近：根下遗迹入口。按 E / Space 查看。"

	var nearest = null
	var nearest_distance = 999.0
	for point in _interaction_points:
		var distance = tile_position.distance_to(point["center"])
		if distance <= point["radius"] and distance < nearest_distance:
			nearest = point
			nearest_distance = distance

	if nearest == null:
		return "目标：污水池 -> 净化器 -> 世界树 -> 树屋睡觉。F1 调试，F2 隐藏提示。"

	match nearest["id"]:
		"polluted_pool_01":
			return "靠近：污水池。按 E / Space 采集污水。"
		"simple_purifier_01":
			return "靠近：简陋净化器。按 E / Space 净化污水。"
		"world_tree_feed_point":
			return "靠近：世界树供水点。按 E / Space 交付淡水。"
		"treehouse_bed":
			return "靠近：树屋床铺。按 E / Space 睡觉结算。"
		"old_basin_ruin_01":
			return "靠近：废弃净水池。按 E / Space 查看。"

	return ""


func _draw_ellipse(center: Vector2, radius: Vector2, color: Color) -> void:
	var points = PackedVector2Array()
	for i in range(56):
		var angle = TAU * float(i) / 56.0
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	draw_colored_polygon(points, color)


func _tile_rect(x: int, y: int, w: int, h: int) -> Rect2:
	return Rect2(float(x) * TILE, float(y) * TILE, float(w) * TILE, float(h) * TILE)


func _tile_center(tile_position: Vector2) -> Vector2:
	return (tile_position + Vector2(0.5, 0.5)) * TILE


func _tile_hash(x: int, y: int, mod_value: int) -> int:
	return abs((x * 928371 + y * 364479 + 17) % mod_value)


func _tile_jitter(x: int, y: int) -> float:
	return float(_tile_hash(x, y, 11) - 5)
