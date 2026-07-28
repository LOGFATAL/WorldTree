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
	return SystemResult.success("全局时钟配置有效。")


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
