extends Node
class_name WeatherCtrl


signal weather_changed(current_weather_value: int, forecast_weather_value: int, forecast_day_value: int)

const WEATHER_FORECAST_SALT: String = "weather_forecast"

var current_weather: int = -1
var forecast_weather: int = -1
var forecast_day: int = 0

var _world_seed: int = 0
var _miss_counts: Dictionary[int, int] = {}
var _initialized: bool = false
var _prepared_plan: Dictionary = {}


func _ready() -> void:
	add_to_group(&"weather_ctrl")


func _exit_tree() -> void:
	_prepared_plan.clear()


func initialize_new_game(world_seed: int) -> SystemResult:
	if _initialized:
		return SystemResult.failure("天气状态已经初始化。")
	if world_seed <= 0:
		return SystemResult.failure("天气初始化需要正数 world_seed。")
	var config_result := _validate_weather_config()
	if not config_result.succeeded:
		return config_result
	if GameClockService.get_day() != 1:
		return SystemResult.failure("新游戏天气只能在第 1 天初始化。")
	_world_seed = world_seed
	_miss_counts = _make_zero_miss_counts()
	var default_weather := _get_default_weather()
	var draw_result := _build_forecast_draw(2, _miss_counts)
	if not draw_result.succeeded:
		_reset_uninitialized_state()
		return draw_result
	current_weather = default_weather.id
	forecast_weather = int(draw_result.changes["weather"])
	forecast_day = 2
	_miss_counts = draw_result.changes["miss_counts"] as Dictionary
	_initialized = true
	weather_changed.emit(current_weather, forecast_weather, forecast_day)
	return SystemResult.success("新游戏天气已经初始化。")


func prepare_next_day(previous_day: int) -> SystemResult:
	if not _initialized or not _prepared_plan.is_empty():
		return SystemResult.failure("天气计划状态无效或已有待提交计划。")
	if previous_day != GameClockService.get_day() or forecast_day != previous_day + 1:
		return SystemResult.failure("天气计划日期与当前预报不一致。")
	var state_result := _validate_runtime_state(
		current_weather, forecast_weather, forecast_day, _miss_counts, previous_day
	)
	if not state_result.succeeded:
		return state_result
	var next_forecast_day := previous_day + 2
	var draw_result := _build_forecast_draw(next_forecast_day, _miss_counts)
	if not draw_result.succeeded:
		return draw_result
	_prepared_plan = {
		"previous_day": previous_day,
		"next_current_weather": forecast_weather,
		"next_forecast_weather": int(draw_result.changes["weather"]),
		"next_forecast_day": next_forecast_day,
		"next_miss_counts": (draw_result.changes["miss_counts"] as Dictionary).duplicate(true),
	}
	return SystemResult.success("下一日天气计划已经准备。", {"plan": _prepared_plan.duplicate(true)})


func cancel_prepared_plan(plan: Dictionary) -> void:
	if _is_current_plan(plan):
		_prepared_plan.clear()


func commit_prepared_plan(plan: Dictionary) -> SystemResult:
	if not _is_current_plan(plan):
		return SystemResult.failure("天气计划已经失效或不是当前计划。")
	if GameClockService.get_day() != int(plan["previous_day"]):
		_prepared_plan.clear()
		return SystemResult.failure("天气计划提交时玩法日已经变化。")
	var next_current := int(plan["next_current_weather"])
	var next_forecast := int(plan["next_forecast_weather"])
	var next_day := int(plan["next_forecast_day"])
	var next_miss := plan["next_miss_counts"] as Dictionary
	var state_result := _validate_runtime_state(
		next_current, next_forecast, next_day, next_miss, GameClockService.get_day() + 1
	)
	if not state_result.succeeded:
		_prepared_plan.clear()
		return state_result
	current_weather = next_current
	forecast_weather = next_forecast
	forecast_day = next_day
	_miss_counts = _copy_miss_counts(next_miss)
	_prepared_plan.clear()
	weather_changed.emit(current_weather, forecast_weather, forecast_day)
	return SystemResult.success("天气计划已经提交。")


func get_current_weather_info() -> GlobalConfig.WorldWeather:
	return ConfigDb.world.get_weather(current_weather) if _initialized and ConfigDb.world != null else null


func get_forecast_weather_info() -> GlobalConfig.WorldWeather:
	return ConfigDb.world.get_weather(forecast_weather) if _initialized and ConfigDb.world != null else null


func get_save_data() -> Dictionary:
	assert(_initialized, "WeatherCtrl：天气尚未初始化，不能构建快照。")
	return {
		"current_weather": current_weather,
		"forecast_weather": forecast_weather,
		"forecast_day": forecast_day,
		"miss_counts": _serialize_miss_counts(),
	}


func can_load_save_data(data: Dictionary, world_seed: int, current_day: int) -> SystemResult:
	if world_seed <= 0 or current_day <= 0:
		return SystemResult.failure("天气快照缺少有效的 world_seed 或当前日期。")
	if not data is Dictionary or data.size() != 4 or not data.has_all([
		"current_weather", "forecast_weather", "forecast_day", "miss_counts"
	]):
		return SystemResult.failure("天气快照字段无效。")
	if not _is_weather_id(data["current_weather"]) or not _is_weather_id(data["forecast_weather"]):
		return SystemResult.failure("天气快照引用了未知天气。")
	if not _is_positive_integer(data["forecast_day"]) or int(data["forecast_day"]) != current_day + 1:
		return SystemResult.failure("天气快照 forecast_day 必须是当前日期的下一天。")
	if not data["miss_counts"] is Dictionary:
		return SystemResult.failure("天气快照 miss_counts 必须是 Dictionary。")
	var miss_result := _validate_miss_counts(data["miss_counts"] as Dictionary)
	if not miss_result.succeeded:
		return miss_result
	return _validate_runtime_state(
		int(data["current_weather"]),
		int(data["forecast_weather"]),
		int(data["forecast_day"]),
		data["miss_counts"] as Dictionary,
		current_day
	)


func load_save_data(data: Dictionary, world_seed: int, current_day: int) -> SystemResult:
	if _initialized:
		return SystemResult.failure("天气状态已经初始化。")
	var validation := can_load_save_data(data, world_seed, current_day)
	if not validation.succeeded:
		return validation
	_world_seed = world_seed
	current_weather = int(data["current_weather"])
	forecast_weather = int(data["forecast_weather"])
	forecast_day = int(data["forecast_day"])
	_miss_counts = _copy_miss_counts(data["miss_counts"] as Dictionary)
	_initialized = true
	weather_changed.emit(current_weather, forecast_weather, forecast_day)
	return SystemResult.success("天气快照已经恢复。")


func is_initialized() -> bool:
	return _initialized


func _build_forecast_draw(target_day: int, source_miss: Dictionary) -> SystemResult:
	if target_day <= 0:
		return SystemResult.failure("目标预报日期无效。")
	var miss_result := _validate_miss_counts(source_miss)
	if not miss_result.succeeded:
		return miss_result
	var target_season := GameClockService.get_season_for_day(target_day)
	var eligible: Array[GlobalConfig.WorldWeather] = []
	for weather: GlobalConfig.WorldWeather in ConfigDb.world.get_weathers():
		if weather.season & target_season:
			eligible.append(weather)
	if eligible.is_empty():
		return SystemResult.failure("目标季节没有可用天气。")
	var guarantee_candidates: Array[GlobalConfig.WorldWeather] = []
	for weather: GlobalConfig.WorldWeather in eligible:
		if _get_miss(source_miss, weather.id) >= weather.threshold:
			guarantee_candidates.append(weather)
	var selected: GlobalConfig.WorldWeather = null
	if not guarantee_candidates.is_empty():
		guarantee_candidates.sort_custom(func(left: GlobalConfig.WorldWeather, right: GlobalConfig.WorldWeather) -> bool:
			var left_excess := _get_miss(source_miss, left.id) - left.threshold
			var right_excess := _get_miss(source_miss, right.id) - right.threshold
			return left_excess > right_excess or (left_excess == right_excess and left.id < right.id)
		)
		selected = guarantee_candidates[0]
	else:
		var total_weight := 0
		for weather: GlobalConfig.WorldWeather in eligible:
			total_weight += weather.weight + _get_miss(source_miss, weather.id) * weather.increment
		if total_weight <= 0:
			return SystemResult.failure("天气有效权重总和必须大于零。")
		var rng := RandomNumberGenerator.new()
		rng.seed = _build_forecast_seed(target_day, target_season, source_miss)
		var roll := rng.randi_range(1, total_weight)
		for weather: GlobalConfig.WorldWeather in eligible:
			roll -= weather.weight + _get_miss(source_miss, weather.id) * weather.increment
			if roll <= 0:
				selected = weather
				break
	if selected == null:
		return SystemResult.failure("天气抽取没有选中结果。")
	var next_miss := _copy_miss_counts(source_miss)
	for weather: GlobalConfig.WorldWeather in eligible:
		next_miss[weather.id] = 0 if weather.id == selected.id else _get_miss(source_miss, weather.id) + 1
	return SystemResult.success("天气预报抽取完成。", {"weather": selected.id, "miss_counts": next_miss})


func _build_forecast_seed(target_day: int, target_season: int, miss_counts: Dictionary) -> int:
	var parts: Array[String] = [str(_world_seed), str(target_day), str(target_season), WEATHER_FORECAST_SALT]
	for weather: GlobalConfig.WorldWeather in ConfigDb.world.get_weathers():
		parts.append("%d:%d" % [weather.id, _get_miss(miss_counts, weather.id)])
	return "|".join(parts).hash()


func _validate_runtime_state(
	current_value: int,
	forecast_value: int,
	forecast_day_value: int,
	miss_counts: Dictionary,
	current_day: int
) -> SystemResult:
	var config_result := _validate_weather_config()
	if not config_result.succeeded:
		return config_result
	if forecast_day_value != current_day + 1:
		return SystemResult.failure("天气状态 forecast_day 必须是当前日期的下一天。")
	var current_info := ConfigDb.world.get_weather(current_value)
	var forecast_info := ConfigDb.world.get_weather(forecast_value)
	if current_info == null or forecast_info == null:
		return SystemResult.failure("天气状态引用了未知天气。")
	if not (current_info.season & GameClockService.get_season_for_day(current_day)):
		return SystemResult.failure("当前天气不允许出现在当前季节。")
	if not (forecast_info.season & GameClockService.get_season_for_day(forecast_day_value)):
		return SystemResult.failure("预报天气不允许出现在目标季节。")
	return _validate_miss_counts(miss_counts)


func _get_default_weather() -> GlobalConfig.WorldWeather:
	for weather: GlobalConfig.WorldWeather in ConfigDb.world.get_weathers():
		if weather.is_default:
			return weather
	return null


func _validate_weather_config() -> SystemResult:
	if not ConfigDb.is_loaded() or ConfigDb.world == null:
		return SystemResult.failure("天气目录缺少默认天气。")
	return ConfigDb.world.validate_weather_catalog()


func _make_zero_miss_counts() -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	for weather: GlobalConfig.WorldWeather in ConfigDb.world.get_weathers():
		result[weather.id] = 0
	return result


func _validate_miss_counts(data: Dictionary) -> SystemResult:
	var expected := _make_zero_miss_counts()
	if data.size() != expected.size():
		return SystemResult.failure("天气 miss_counts 身份集合不完整。")
	for weather_id: int in expected:
		var value: Variant = _get_miss_value(data, weather_id)
		if not _is_nonnegative_integer(value):
			return SystemResult.failure("天气 miss_counts 包含无效计数。")
	return SystemResult.success("天气 miss_counts 有效。")


func _reset_uninitialized_state() -> void:
	current_weather = -1
	forecast_weather = -1
	forecast_day = 0
	_world_seed = 0
	_miss_counts.clear()
	_initialized = false
	_prepared_plan.clear()


func _is_current_plan(plan: Dictionary) -> bool:
	return not _prepared_plan.is_empty() and plan == _prepared_plan


func _copy_miss_counts(data: Dictionary) -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	for weather: GlobalConfig.WorldWeather in ConfigDb.world.get_weathers():
		result[weather.id] = _get_miss(data, weather.id)
	return result


func _serialize_miss_counts() -> Dictionary:
	var result: Dictionary = {}
	for weather: GlobalConfig.WorldWeather in ConfigDb.world.get_weathers():
		result[str(weather.id)] = _get_miss(_miss_counts, weather.id)
	return result


func _is_weather_id(value: Variant) -> bool:
	if not _is_nonnegative_integer(value):
		return false
	return ConfigDb.world.get_weather(int(value)) != null


func _get_miss(data: Dictionary, weather_id: int) -> int:
	var value: Variant = _get_miss_value(data, weather_id)
	return int(value) if _is_nonnegative_integer(value) else 0


func _get_miss_value(data: Dictionary, weather_id: int) -> Variant:
	if data.is_empty():
		return null
	var keys := data.keys()
	return data.get(str(weather_id)) if keys[0] is String else data.get(weather_id)


func _is_positive_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number > 0.0


func _is_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= 0.0