extends Node2D
class_name WeatherViewCtrl

@export var region_ctrl: RegionCtrl = null
@export var canvas_modulate: CanvasModulate = null

var _weather_ctrl: WeatherCtrl = null
var _current_weather: int = GlobalConfig.WeatherType.CLEAR
var _region_active := true


func _ready() -> void:
	assert(is_instance_valid(region_ctrl), "WeatherViewCtrl：缺少 RegionCtrl。")
	assert(is_instance_valid(canvas_modulate), "WeatherViewCtrl：缺少 CanvasModulate。")
	_region_active = region_ctrl.is_region_active()
	region_ctrl.region_active_changed.connect(_on_region_active_changed)
	_weather_ctrl = get_tree().get_first_node_in_group(&"weather_ctrl") as WeatherCtrl
	if not is_instance_valid(_weather_ctrl):
		GameLog.error(GameLog.SYSTEM, "室外区域缺少 WeatherCtrl。", {"region_id": String(region_ctrl.region_id)})
		_apply_weather()
		return
	_weather_ctrl.weather_changed.connect(_on_weather_changed)
	if _weather_ctrl.is_initialized():
		_current_weather = _weather_ctrl.current_weather
	_apply_weather()


func _exit_tree() -> void:
	if is_instance_valid(_weather_ctrl) and _weather_ctrl.weather_changed.is_connected(_on_weather_changed):
		_weather_ctrl.weather_changed.disconnect(_on_weather_changed)


func _draw() -> void:
	if not _region_active:
		return
	var size := _get_region_size()
	match _current_weather:
		GlobalConfig.WeatherType.CLOUDY:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0.35, 0.39, 0.43, 0.12))
		GlobalConfig.WeatherType.RAIN:
			for x in range(12, int(size.x), 48):
				for y in range(8, int(size.y), 64):
					draw_line(Vector2(x, y), Vector2(x - 8, y + 20), Color(0.55, 0.75, 0.95, 0.7), 2.0)
		GlobalConfig.WeatherType.SNOW:
			for x in range(16, int(size.x), 56):
				for y in range(16, int(size.y), 56):
					draw_circle(Vector2(x + (y % 24), y), 3.0, Color(0.95, 0.98, 1.0, 0.85))


func _on_weather_changed(current_weather: int, _forecast_weather: int, _forecast_day: int) -> void:
	_current_weather = current_weather
	_apply_weather()


func _on_region_active_changed(active: bool) -> void:
	_region_active = active
	_apply_weather()


func _apply_weather() -> void:
	visible = _region_active
	canvas_modulate.color = _get_weather_tint() if _region_active else Color.WHITE
	queue_redraw()


func _get_weather_tint() -> Color:
	match _current_weather:
		GlobalConfig.WeatherType.CLOUDY:
			return Color(0.84, 0.86, 0.88)
		GlobalConfig.WeatherType.RAIN:
			return Color(0.72, 0.80, 0.90)
		GlobalConfig.WeatherType.SNOW:
			return Color(0.90, 0.95, 1.0)
	return Color.WHITE


func _get_region_size() -> Vector2:
	if region_ctrl.map_layers != null and region_ctrl.map_layers.has_method("get_map_size_pixels"):
		var size: Variant = region_ctrl.map_layers.call("get_map_size_pixels")
		if size is Vector2:
			return size
	return Vector2(1024, 576)