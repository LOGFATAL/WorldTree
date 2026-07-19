extends RefCounted
class_name TwiglingConfigRepo

# 嫩枝类型配置仓库：隔离 Luban 生成表，并集中验证运行时需要的静态字段。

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
	if type_info.id <= 0 or type_info.display_name.is_empty():
		return SystemResult.failure("嫩枝类型身份字段无效：%d。" % type_id)
	if not _is_finite_positive(type_info.move_speed):
		return SystemResult.failure("嫩枝类型移动速度必须是正数：%d。" % type_id)
	if type_info.carry_slot_count <= 0:
		return SystemResult.failure("嫩枝类型携带槽位数必须为正数：%d。" % type_id)
	if not _is_finite_positive(type_info.personal_space_radius):
		return SystemResult.failure("嫩枝类型个人空间半径必须是正数：%d。" % type_id)
	if not _is_finite_positive(type_info.idle_settle_speed):
		return SystemResult.failure("嫩枝类型待机整理速度必须是正数：%d。" % type_id)
	if type_info.idle_settle_speed >= type_info.move_speed:
		return SystemResult.failure("嫩枝类型待机整理速度必须低于移动速度：%d。" % type_id)
	return SystemResult.success()


# 判断数值是否为有限正数。
# value：准备验证的数值。
func _is_finite_positive(value: float) -> bool:
	return value > 0.0 and not is_nan(value) and not is_inf(value)
