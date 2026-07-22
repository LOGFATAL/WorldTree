extends RefCounted
class_name ItemConfigRepo

# 物品配置查询仓库：隔离业务代码与 Luban 自动生成代码。

# Luban 生成的物品配置表。
var _table: GlobalConfig.CommonTbItem


# 创建物品配置仓库。
# table_value：Luban 生成的物品表。
func _init(table_value: GlobalConfig.CommonTbItem) -> void:
	assert(table_value != null, "ItemConfigRepo：物品配置表不能为空。")
	_table = table_value


# 根据物品 ID 查询完整物品配置。
# item_id：物品配置 ID。
func get_item(item_id: int) -> GlobalConfig.CommonItem:
	return _table.get_item(item_id)


# 按 item_id 升序返回完整有效物品目录。
# 形参：无。
func get_items() -> Array[GlobalConfig.CommonItem]:
	var result := _table.get_data_list().duplicate()
	result.sort_custom(func(left: GlobalConfig.CommonItem, right: GlobalConfig.CommonItem) -> bool:
		return left.id < right.id
	)
	return result


# 根据物品 ID 查询当前使用的显示名称。
# item_id：物品配置 ID。
func get_display_name(item_id: int) -> String:
	var item := get_item(item_id)
	return item.desc if item != null else ""


# 根据物品 ID 查询单格最大堆叠数量。
# item_id：物品配置 ID。
func get_max_stack(item_id: int) -> int:
	var item := get_item(item_id)
	if item == null:
		return 0

	return item.max_stack
