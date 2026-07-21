extends RefCounted
class_name InteractionConfigRepo

# 公共交互配置查询仓库：按对象 ID、交互位置和指令查询动作。

var _table: GlobalConfig.WorldTbInteraction


func _init(table_value: GlobalConfig.WorldTbInteraction) -> void:
	assert(table_value != null, "InteractionConfigRepo：交互配置表不能为空。")
	_table = table_value


# 返回指定对象 ID、位置和指令对应的交互信息。
# object_id：对象配置 ID；slot：交互位置；cmd：交互指令。
func get_interact_info(object_id: int, slot: StringName, cmd: int) -> GlobalConfig.InteractInfo:
	var row: GlobalConfig.WorldInteraction = _table.get_item(object_id)
	if row == null:
		return null

	var slot_info := row.bindings.get(String(slot)) as GlobalConfig.InteractSlot
	if slot_info == null:
		return null

	return slot_info.slots.get(cmd) as GlobalConfig.InteractInfo
