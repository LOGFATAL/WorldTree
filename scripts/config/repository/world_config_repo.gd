# 世界领域配置查询仓库：封装 Luban 世界配置表，并为具体配置建立查询索引。

extends RefCounted
class_name WorldConfigRepo

# 当前查询仓库使用的完整 Luban 配置表。
var _tables: GlobalConfig.ConfigTables

# 条件类型和目标 ID 到候选解锁 ID 的反向索引。
var _ids_by_dependency: Dictionary[Vector2i, Array] = {}

# 区域 ID 到所属解锁 ID 的反向索引。
var _ids_by_region: Dictionary[StringName, Array] = {}

# 配置中的全部稳定解锁 ID。
var _all_ids: Array[StringName] = []


# 创建仓库并一次性建立世界配置索引。
# tables_value：ConfigDb 当前加载的完整 Luban 表。
func _init(tables_value: GlobalConfig.ConfigTables) -> void:
	assert(tables_value != null, "WorldConfigRepo：配置表不能为空。")
	_tables = tables_value
	_build_indexes()


# 根据稳定解锁 ID 查询完整规则。
# unlock_id：需要查询的世界解锁 ID。
func get_info(unlock_id: StringName) -> GlobalConfig.WorldUnlock:
	return _tables.TbUnlock.get_item(String(unlock_id))


# 返回当前唯一的全局时钟配置。
# 形参：无。
func get_clock() -> GlobalConfig.WorldClock:
	return _tables.TbClock.get_item("default")


# 返回指定稳定天气身份的完整配置；不存在时返回 null。
# weather：WeatherType 稳定枚举值。
func get_weather(weather: int) -> GlobalConfig.WorldWeather:
	return _tables.TbWeather.get_item(weather)


# 返回按稳定天气身份升序排列的完整天气目录副本。
# 形参：无。
func get_weathers() -> Array[GlobalConfig.WorldWeather]:
	var result: Array[GlobalConfig.WorldWeather] = []
	result.assign(_tables.TbWeather.get_data_list())
	result.sort_custom(func(left: GlobalConfig.WorldWeather, right: GlobalConfig.WorldWeather) -> bool: return left.id < right.id)
	return result


# 验证全局时钟表只包含 default 行，且完整游戏日现实秒数大于零。
# 形参：无。
func validate_clock() -> SystemResult:
	var rows := _tables.TbClock.get_data_list()
	if rows.size() != 1:
		return SystemResult.failure("全局时钟配置必须且只能包含 default 行。")
	var clock := get_clock()
	if clock == null or clock.id != "default":
		return SystemResult.failure("全局时钟配置缺少 default 行。")
	if is_nan(clock.game_day_real_seconds) or is_inf(clock.game_day_real_seconds):
		return SystemResult.failure("全局时钟配置必须是有限数值。")
	if clock.game_day_real_seconds <= 0.0:
		return SystemResult.failure("全局时钟配置必须大于零。")
	if clock.days_per_season != 30:
		return SystemResult.failure("全局时钟配置每季必须为 30 天。")
	return SystemResult.success("全局时钟配置有效。")


# 验证四天气、季节掩码、权重保护和唯一默认天气合同。
# 形参：无。
func validate_weather_catalog() -> SystemResult:
	var rows := get_weathers()
	var expected_ids := [
		GlobalConfig.WeatherType.CLEAR,
		GlobalConfig.WeatherType.CLOUDY,
		GlobalConfig.WeatherType.RAIN,
		GlobalConfig.WeatherType.SNOW,
	]
	if rows.size() != expected_ids.size():
		return SystemResult.failure("天气目录必须且只能包含四种首发天气。")
	var default_count := 0
	for index in rows.size():
		var weather := rows[index]
		if weather.id != expected_ids[index] or weather.key.is_empty() or weather.name.is_empty():
			return SystemResult.failure("天气目录身份、显示键或名称无效。")
		if weather.weight < 0 or weather.increment < 0 or weather.threshold < 1:
			return SystemResult.failure("天气权重、递增值或保证阈值无效。")
		var expected_season := (
			GlobalConfig.SeasonType.WINTER
			if weather.id == GlobalConfig.WeatherType.SNOW
			else GlobalConfig.SeasonType.ALL
		)
		if weather.season != expected_season:
			return SystemResult.failure("天气允许季节与首发合同不一致。")
		if weather.is_default:
			default_count += 1
			if weather.id != GlobalConfig.WeatherType.CLEAR:
				return SystemResult.failure("新游戏默认天气必须为 CLEAR。")
	if default_count != 1:
		return SystemResult.failure("天气目录必须且只能包含一个新游戏默认天气。")
	return SystemResult.success("天气目录配置有效。")

# 查询依赖指定条件来源的全部候选解锁 ID。
# condition_type：CondType 枚举值。
# target_id：条件引用的正式目标 ID。
func get_ids_by_dependency(condition_type: int, target_id: int) -> Array[StringName]:
	var result: Array[StringName] = []
	var dependency_key := Vector2i(condition_type, target_id)
	if _ids_by_dependency.has(dependency_key):
		result.assign(_ids_by_dependency[dependency_key])
	result.sort_custom(Callable(self, "_string_name_precedes"))
	return result


# 查询属于指定区域的全部解锁 ID。
# region_id：正式区域 ID。
func get_ids_by_region(region_id: StringName) -> Array[StringName]:
	var result: Array[StringName] = []
	if _ids_by_region.has(region_id):
		result.assign(_ids_by_region[region_id])
	result.sort_custom(Callable(self, "_string_name_precedes"))
	return result


# 返回配置中的全部稳定解锁 ID。
# 形参：无。
func get_all_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	result.assign(_all_ids)
	return result


# 遍历配置并建立全部查询索引。
# 形参：无。
func _build_indexes() -> void:
	for info: GlobalConfig.WorldUnlock in _tables.TbUnlock.get_data_list():
		var unlock_id := StringName(info.id)
		_all_ids.append(unlock_id)
		_add_index_entry(_ids_by_region, StringName(info.region_id), unlock_id)

		for condition: GlobalConfig.Condition in info.conds:
			var dependency_key := Vector2i(condition.type, condition.target_id)
			_add_index_entry(_ids_by_dependency, dependency_key, unlock_id)

	_all_ids.sort_custom(Callable(self, "_string_name_precedes"))


# 向反向索引中加入一个不重复的解锁 ID。
# index：需要更新的反向索引。
# key：区域 ID 或条件依赖组合键。
# unlock_id：需要加入的稳定解锁 ID。
func _add_index_entry(index: Dictionary, key: Variant, unlock_id: StringName) -> void:
	var ids: Array[StringName] = []
	if index.has(key):
		ids.assign(index[key])
	if ids.has(unlock_id):
		return

	ids.append(unlock_id)
	index[key] = ids


# 按 StringName 的文本内容提供稳定字典序。
# left_id：左侧稳定 ID。
# right_id：右侧稳定 ID。
func _string_name_precedes(left_id: StringName, right_id: StringName) -> bool:
	return String(left_id) < String(right_id)
