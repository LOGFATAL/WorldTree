extends RefCounted
class_name TwiglingConfigRepo

# 嫩枝类型配置仓库：隔离 Luban 生成表，并集中验证运行时需要的静态字段。

# 新建小人从配置 Lv1 开始；运行时等级由 TwiglingCtrl 独立持有。
const BASE_LEVEL: int = 1

# 当前运行时正式支持的五种小人工种。
const SUPPORTED_WORK_KINDS: Array[int] = [
	GlobalConfig.WorkKind.GATHER,
	GlobalConfig.WorkKind.CRAFT,
	GlobalConfig.WorkKind.FARM,
	GlobalConfig.WorkKind.RANCH,
	GlobalConfig.WorkKind.COMBAT,
]

# Luban 生成的嫩枝类型表。
var _table: GlobalConfig.TwiglingTbType


# 创建嫩枝类型配置仓库。
# table_value：Luban 生成的嫩枝类型表。
func _init(table_value: GlobalConfig.TwiglingTbType) -> void:
	assert(table_value != null, "TwiglingConfigRepo：嫩枝类型配置表不能为空。")
	_table = table_value


# 根据类型 ID 查询完整类型配置。
# type_id：稳定嫩枝类型 ID。
func get_type(type_id: int) -> GlobalConfig.TwiglingType:
	return _table.get_item(type_id)


# 根据类型 ID 和等级查询对应的等级配置。
# type_id：稳定嫩枝类型 ID。
# level：准备查询的正整数等级。
func get_level_info(type_id: int, level: int) -> GlobalConfig.TwiglingInfo:
	var type_info := get_type(type_id)
	if type_info == null or level <= 0:
		return null
	return type_info.level_infos.get(level) as GlobalConfig.TwiglingInfo


# 查询当前正式小人使用的基础 Lv1 配置。
# type_id：稳定嫩枝类型 ID。
func get_base_level_info(type_id: int) -> GlobalConfig.TwiglingInfo:
	return get_level_info(type_id, BASE_LEVEL)


# 返回类型配置中的最高等级。
# type_id：稳定嫩枝类型 ID。
func get_max_level(type_id: int) -> int:
	var type_info := get_type(type_id)
	if type_info == null or type_info.level_infos.is_empty():
		return 0
	var max_level := 0
	for raw_level: Variant in type_info.level_infos.keys():
		if raw_level is int or raw_level is float:
			max_level = maxi(max_level, int(raw_level))
	return max_level


# 查询类型配置中冻结的稳定工种；类型不存在时返回 0。
# type_id：稳定嫩枝类型 ID。
func get_work_kind(type_id: int) -> int:
	var type_info := get_type(type_id)
	return type_info.work_kind if type_info != null else 0


# 验证全部嫩枝类型配置，并在任一字段非法时阻止启动。
# 形参：无。
func validate_catalog() -> SystemResult:
	var types := _table.get_data_list()
	if types.is_empty():
		return SystemResult.failure("嫩枝类型配置不能为空。")
	for type_info: GlobalConfig.TwiglingType in types:
		var result := validate_type(type_info.id)
		if not result.succeeded:
			return result
	return SystemResult.success()


# 验证单个嫩枝类型的静态字段。
# type_id：准备验证的稳定嫩枝类型 ID。
func validate_type(type_id: int) -> SystemResult:
	var type_info := get_type(type_id)
	if type_info == null:
		return SystemResult.failure("嫩枝类型配置不存在：%d。" % type_id)
	if type_info.id <= 0 or type_info.name.is_empty():
		return SystemResult.failure("嫩枝类型身份字段无效：%d。" % type_id)
	if type_info.work_kind not in SUPPORTED_WORK_KINDS:
		return SystemResult.failure("嫩枝类型工种无效：%d。" % type_id)
	if not _is_finite_positive(type_info.radius):
		return SystemResult.failure("嫩枝类型个人空间半径必须是正数：%d。" % type_id)
	if not _is_finite_positive(type_info.idle_settle_speed):
		return SystemResult.failure("嫩枝类型待机整理速度必须是正数：%d。" % type_id)
	if type_info.level_infos.is_empty() or get_base_level_info(type_id) == null:
		return SystemResult.failure("嫩枝类型必须配置基础 Lv1：%d。" % type_id)
	var levels: Array[int] = []
	for raw_level: Variant in type_info.level_infos.keys():
		if not raw_level is int and not raw_level is float:
			return SystemResult.failure("嫩枝类型等级键必须是整数：%d。" % type_id)
		var level_number := float(raw_level)
		if level_number != floorf(level_number):
			return SystemResult.failure("嫩枝类型等级键必须是整数：%d。" % type_id)
		levels.append(int(raw_level))
	levels.sort()
	for index in levels.size():
		if levels[index] != index + 1:
			return SystemResult.failure("嫩枝类型等级必须从 Lv1 连续配置：%d。" % type_id)
	var previous_slot_count := 0
	for index in levels.size():
		var level := levels[index]
		var level_info := get_level_info(type_id, level)
		if level <= 0 or level_info == null:
			return SystemResult.failure("嫩枝类型等级配置无效：%d / Lv%d。" % [type_id, level])
		if not _is_finite_positive(level_info.move_speed):
			return SystemResult.failure("嫩枝类型移动速度必须是正数：%d / Lv%d。" % [type_id, level])
		if level_info.slot_count <= 0:
			return SystemResult.failure("嫩枝类型携带槽位数必须为正数：%d / Lv%d。" % [type_id, level])
		if level_info.upgrade_exp < 0:
			return SystemResult.failure("嫩枝类型升级经验不能为负数：%d / Lv%d。" % [type_id, level])
		if type_info.idle_settle_speed >= level_info.move_speed:
			return SystemResult.failure("嫩枝类型待机整理速度必须低于移动速度：%d / Lv%d。" % [type_id, level])
		if index < levels.size() - 1 and level_info.upgrade_exp <= 0:
			return SystemResult.failure("非最高等级必须配置正升级经验：%d / Lv%d。" % [type_id, level])
		if index == levels.size() - 1 and level_info.upgrade_exp != 0:
			return SystemResult.failure("最高等级升级经验必须为 0：%d / Lv%d。" % [type_id, level])
		if previous_slot_count > level_info.slot_count:
			return SystemResult.failure("嫩枝等级槽位数不能减少：%d / Lv%d。" % [type_id, level])
		previous_slot_count = level_info.slot_count
	return SystemResult.success()


# 判断数值是否为有限正数。
# value：准备验证的数值。
func _is_finite_positive(value: float) -> bool:
	return value > 0.0 and not is_nan(value) and not is_inf(value)
