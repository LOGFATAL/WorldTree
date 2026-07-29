extends RefCounted
class_name ResourcePointConfigRepo

# 资源点配置仓库：查询资源点类型，并按区域建立稳定排序的投放规则索引。

# Luban 生成的完整配置表。
var _tables: GlobalConfig.ConfigTables

# region_id 到 ResourcePlacement 数组的只读运行时索引。
var _placements_by_region: Dictionary[StringName, Array] = {}


# 保存配置表并建立区域投放索引。
# tables_value：已经由 ConfigDb 完整加载的 Luban 配置表。
func _init(tables_value: GlobalConfig.ConfigTables) -> void:
	assert(tables_value != null, "ResourcePointConfigRepo：配置表不能为空。")
	_tables = tables_value
	_build_placement_index()


# 返回指定资源点类型配置；不存在时返回 null。
# resource_point_id：稳定资源点配置 ID。
func get_point(resource_point_id: int) -> GlobalConfig.ResourcePoint:
	return _tables.TbPoint.get_item(resource_point_id)


# 返回按资源点 ID 升序排列的完整类型目录副本。
func get_points() -> Array[GlobalConfig.ResourcePoint]:
	var result: Array[GlobalConfig.ResourcePoint] = []
	result.assign(_tables.TbPoint.get_data_list())
	result.sort_custom(func(left: GlobalConfig.ResourcePoint, right: GlobalConfig.ResourcePoint) -> bool: return left.id < right.id)
	return result


# 返回指定投放规则；不存在时返回 null。
# rule_id：稳定投放规则 ID。
func get_placement(rule_id: int) -> GlobalConfig.ResourcePlacement:
	return _tables.TbPlacement.get_item(rule_id)


# 返回指定区域按规则 ID 升序排列的投放规则副本。
# region_id：稳定区域 ID。
func get_placements_for_region(region_id: StringName) -> Array[GlobalConfig.ResourcePlacement]:
	var result: Array[GlobalConfig.ResourcePlacement] = []
	if _placements_by_region.has(region_id):
		result.assign(_placements_by_region[region_id])
	return result


# 验证投放模式、季节位标记、天气规则及普通刷新字段互斥。
# world_repo：已经通过天气目录验证的世界配置仓库。
func validate_catalog(world_repo: WorldConfigRepo) -> SystemResult:
	if world_repo == null:
		return SystemResult.failure("资源投放配置缺少天气目录。")
	for placement: GlobalConfig.ResourcePlacement in _tables.TbPlacement.get_data_list():
		if placement.id <= 0 or placement.resource_id <= 0 or placement.cap < 0:
			return SystemResult.failure("资源投放规则身份、资源点或种群上限无效。")
		if get_point(placement.resource_id) == null:
			return SystemResult.failure("资源投放规则引用了不存在的资源点。")
		var seen_weather: Dictionary[int, bool] = {}
		for rule: GlobalConfig.ResWeatherRule in placement.weather_gen_rule:
			if world_repo.get_weather(rule.weather) == null or seen_weather.has(rule.weather):
				return SystemResult.failure("资源投放规则包含无效或重复天气。")
			if rule.amend_days < 1 or rule.effect_days < 1:
				return SystemResult.failure("资源天气规则的修正或持续天数无效。")
			seen_weather[rule.weather] = true
		match placement.mode:
			GlobalConfig.ResGenMode.INITIAL:
				if placement.min_days != 0 or placement.max_days != 0 or not placement.weather_gen_rule.is_empty():
					return SystemResult.failure("INITIAL 投放规则字段组合无效。")
				if placement.season != 0:
					return SystemResult.failure("INITIAL 投放规则不能配置季节掩码。")
			GlobalConfig.ResGenMode.RESPAWN:
				if placement.min_days < 1 or placement.min_days > placement.max_days or placement.season != 0:
					return SystemResult.failure("RESPAWN 投放规则字段组合无效。")
				for rule: GlobalConfig.ResWeatherRule in placement.weather_gen_rule:
					if rule.amend_days > placement.min_days:
						return SystemResult.failure("RESPAWN 天气修正不能慢于普通最短刷新。")
			GlobalConfig.ResGenMode.WEATHER:
				if placement.min_days != 0 or placement.max_days != 0 or placement.season == 0:
					return SystemResult.failure("WEATHER 投放规则刷新区间或季节掩码无效。")
				if placement.slot_group.is_empty() or placement.weather_gen_rule.is_empty():
					return SystemResult.failure("WEATHER 投放规则必须提供槽位组和天气规则。")
			_:
				return SystemResult.failure("资源投放规则生成模式无效。")
	return SystemResult.success("资源投放目录配置有效。")


# 从完整 placement 表建立 region_id 索引。
# 形参：无。
func _build_placement_index() -> void:
	for placement: GlobalConfig.ResourcePlacement in _tables.TbPlacement.get_data_list():
		var region_id := StringName(placement.region_id)
		var placements: Array[GlobalConfig.ResourcePlacement] = []
		if _placements_by_region.has(region_id):
			placements.assign(_placements_by_region[region_id])
		placements.append(placement)
		placements.sort_custom(
			func(left: GlobalConfig.ResourcePlacement, right: GlobalConfig.ResourcePlacement) -> bool:
				return left.id < right.id
		)
		_placements_by_region[region_id] = placements
