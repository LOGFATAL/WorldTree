@tool
extends Node2D

const TILE_SIZE := 32
const FILL_SIZE := 512
const MAP_CELLS := 16
const VIEWPORT_SIZE := Vector2(1024, 576)
const TERRAIN_ORIGIN := Vector2(256, 32)
const PLAYER_FOOT := Vector2(512, 392)

@export var show_grid := true
@export var show_labels := true
@export var show_player_footprint := true

var _grid_toggle_held := false
var _label_toggle_held := false


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()
		return

	var grid_pressed := Input.is_key_pressed(KEY_F1)
	if grid_pressed and not _grid_toggle_held:
		show_grid = not show_grid
		queue_redraw()
	_grid_toggle_held = grid_pressed

	var label_pressed := Input.is_key_pressed(KEY_F2)
	if label_pressed and not _label_toggle_held:
		show_labels = not show_labels
		queue_redraw()
	_label_toggle_held = label_pressed


func _draw() -> void:
	var terrain_rect := Rect2(TERRAIN_ORIGIN, Vector2(FILL_SIZE, FILL_SIZE))

	if show_grid:
		_draw_tile_grid(terrain_rect)

	draw_rect(terrain_rect, Color(0.72, 0.64, 0.12, 0.9), false, 2.0)

	if show_player_footprint:
		var footprint := Rect2(PLAYER_FOOT - Vector2(16, 6), Vector2(32, 12))
		draw_rect(footprint, Color(0.1, 0.02, 0.0, 0.65), true)
		draw_rect(footprint, Color(0.95, 0.78, 0.32, 0.9), false, 1.0)

	if show_labels:
		_draw_labels(terrain_rect)


func _draw_tile_grid(bounds: Rect2) -> void:
	var grid_color := Color(0.7, 0.62, 0.1, 0.38)
	for i in range(MAP_CELLS + 1):
		var x := bounds.position.x + i * TILE_SIZE
		draw_line(Vector2(x, bounds.position.y), Vector2(x, bounds.position.y + bounds.size.y), grid_color, 1.0)
		var y := bounds.position.y + i * TILE_SIZE
		draw_line(Vector2(bounds.position.x, y), Vector2(bounds.position.x + bounds.size.x, y), grid_color, 1.0)


func _draw_labels(bounds: Rect2) -> void:
	_draw_label("World Tree moss fill validation", Vector2(24, 30), 18, Color(0.92, 0.9, 0.78))
	_draw_label("512px world-space fill sampled through a 32px-cell red mask", Vector2(24, 54), 14, Color(0.76, 0.78, 0.68))
	_draw_label("F1: grid  F2: labels", Vector2(24, 78), 13, Color(0.56, 0.62, 0.58))
	_draw_label("16 x 16 logical cells", bounds.position + Vector2(0, -8), 13, Color(0.88, 0.78, 0.3))
	_draw_label("player scale reference", PLAYER_FOOT + Vector2(24, 4), 12, Color(0.95, 0.78, 0.32))


func _draw_label(text: String, position: Vector2, size: int, color: Color) -> void:
	var font := ThemeDB.fallback_font
	if font == null:
		return
	draw_string(font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)
