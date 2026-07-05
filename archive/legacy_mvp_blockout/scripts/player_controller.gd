@tool
extends Node2D

@export var world_path: NodePath
@export var speed = 180.0

var _world: Node = null
var _interact_held = false


func _ready() -> void:
	_world = get_node_or_null(world_path)
	queue_redraw()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()
		return

	if _world != null and _world.has_method("update_player_position"):
		_world.update_player_position(position)

	var input_vector = Vector2.ZERO

	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input_vector.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input_vector.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input_vector.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input_vector.y += 1.0

	if input_vector.length() > 0.0:
		var desired_position = position + input_vector.normalized() * speed * delta
		if _world != null and _world.has_method("get_walk_position"):
			position = _world.get_walk_position(position, desired_position)
		else:
			position = desired_position
		if _world != null and _world.has_method("update_player_position"):
			_world.update_player_position(position)
		queue_redraw()

	var interact_pressed = Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_SPACE)
	if interact_pressed and not _interact_held and _world != null and _world.has_method("try_interact"):
		_world.try_interact(position)
	_interact_held = interact_pressed


func _draw() -> void:
	_draw_pixel_ellipse(Vector2(0, 2), Vector2(13, 5), Color(0.02, 0.015, 0.01, 0.40))


func _draw_pixel_ellipse(center: Vector2, radius: Vector2, color: Color) -> void:
	var points = PackedVector2Array()
	for i in range(28):
		var angle = TAU * float(i) / 28.0
		points.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	draw_colored_polygon(points, color)
