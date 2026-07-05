extends Node
class_name RuntimeInstanceIdService

# 运行时实例 ID 服务：按对象类型自增生成稳定实例 ID。
# 示例：simple_purifier -> simple_purifier_0001、simple_purifier_0002。

# 每种类型下一个可用编号；键是类型 ID 字符串，值是下一个整数编号。
var _next_indices: Dictionary = {}


# 为指定类型分配一个新的运行时实例 ID。
# 形参 type_id：对象类型 ID，例如 simple_purifier 或 purification_basin_ruin_01。
func allocate_instance_id(type_id: StringName) -> StringName:
	var prefix: String = _sanitize_type_id(type_id)
	var next_index: int = int(_next_indices.get(prefix, 1))
	_next_indices[prefix] = next_index + 1
	return StringName("%s_%04d" % [prefix, next_index])


# 保留一个已经存在的实例 ID，常用于读档后让自增编号继续往后走。
# 形参 instance_id：已有实例 ID，例如 simple_purifier_0007。
func reserve_instance_id(instance_id: StringName) -> void:
	var parsed: Dictionary = parse_instance_id(instance_id)
	if parsed.is_empty():
		return
	var prefix: String = String(parsed["type_id"])
	var index: int = int(parsed["index"])
	var next_index: int = int(_next_indices.get(prefix, 1))
	if index >= next_index:
		_next_indices[prefix] = index + 1


# 查看指定类型下一次会分配的编号。
# 形参 type_id：对象类型 ID。
func get_next_index(type_id: StringName) -> int:
	return int(_next_indices.get(_sanitize_type_id(type_id), 1))


# 解析运行时实例 ID；解析失败返回空字典。
# 形参 instance_id：实例 ID，例如 simple_purifier_0007。
func parse_instance_id(instance_id: StringName) -> Dictionary:
	var text: String = String(instance_id)
	var separator_index: int = text.rfind("_")
	if separator_index <= 0 or separator_index >= text.length() - 1:
		return {}
	var prefix: String = text.substr(0, separator_index)
	var suffix: String = text.substr(separator_index + 1)
	if not suffix.is_valid_int():
		return {}
	return {
		"type_id": prefix,
		"index": int(suffix),
	}


# 返回可存档的自增计数器数据。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"next_indices": _next_indices.duplicate(true),
	}


# 从存档数据恢复自增计数器。
# 形参 data：由 get_save_data() 或未来 SaveService 提供的 ID 服务状态。
func load_save_data(data: Dictionary) -> void:
	_next_indices.clear()
	var raw_indices: Variant = data.get("next_indices", {})
	if not raw_indices is Dictionary:
		return
	var indices: Dictionary = raw_indices as Dictionary
	for key in indices.keys():
		var next_index: int = int(indices[key])
		if next_index < 1:
			next_index = 1
		_next_indices[str(key)] = next_index


# 清空所有计数器，供新游戏或测试重置使用。
# 形参：无。
func reset_allocator() -> void:
	_next_indices.clear()


# 把类型 ID 转成可以作为实例 ID 前缀的字符串。
# 形参 type_id：对象类型 ID。
func _sanitize_type_id(type_id: StringName) -> String:
	var text: String = String(type_id).strip_edges()
	if text == "":
		return "instance"
	return text.replace(" ", "_")