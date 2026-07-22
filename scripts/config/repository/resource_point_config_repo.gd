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
