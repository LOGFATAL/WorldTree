extends Node

# 存档服务：负责把全局服务和当前地图注册的局部状态保存到 user:// 下的 JSON 文件。
# 本服务不保存 Node 或 Resource 引用，只保存稳定 ID、整数、布尔值和字典。

# 存档完成后广播；path 是 Godot user:// 路径。
signal save_completed(path: String)

# 读档完成后广播；path 是 Godot user:// 路径。
signal load_completed(path: String)

# 新游戏重置完成后广播。
signal new_game_started()

# 存档失败后广播；message 是给 UI 或日志使用的中文说明。
signal save_failed(message: String)

# 读档失败后广播；message 是给 UI 或日志使用的中文说明。
signal load_failed(message: String)

# 默认存档路径；MVP 阶段先只做一个槽位。
@export var default_save_path: String = "user://save_slot_1.json"

# 当前地图注册进来的可存档状态节点；键是状态名，值是 WeakRef。
var _registered_state_nodes: Dictionary = {}


# 注册一个当前场景的可存档状态节点。
# 形参 state_key：存档里的状态键；state_node：实现 get_save_data/load_save_data 的节点。
func register_state_node(state_key: StringName, state_node: Node) -> void:
	if String(state_key) == "" or state_node == null:
		return
	_registered_state_nodes[String(state_key)] = weakref(state_node)


# 注销一个当前场景的可存档状态节点。
# 形参 state_key：存档里的状态键；state_node：要注销的节点，用于避免误删新注册节点。
func unregister_state_node(state_key: StringName, state_node: Node) -> void:
	var key: String = String(state_key)
	if key == "" or not _registered_state_nodes.has(key):
		return
	var stored_ref: WeakRef = _registered_state_nodes[key] as WeakRef
	if stored_ref == null or stored_ref.get_ref() == state_node:
		_registered_state_nodes.erase(key)


# 保存当前游戏状态。
# 形参 path：可选存档路径；为空时使用 default_save_path。
func save_game(path: String = "") -> bool:
	var save_path: String = _resolve_save_path(path)
	var save_data: Dictionary = _build_save_data()
	var json_text: String = JSON.stringify(save_data, "\t")
	var file: FileAccess = FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		var message: String = "无法写入存档：%s" % save_path
		_emit_save_failed(message)
		return false

	file.store_string(json_text)
	file.close()
	save_completed.emit(save_path)
	_set_feedback_message("已保存游戏。")
	return true


# 读取当前游戏状态。
# 形参 path：可选存档路径；为空时使用 default_save_path。
func load_game(path: String = "") -> bool:
	var save_path: String = _resolve_save_path(path)
	if not FileAccess.file_exists(save_path):
		var missing_message: String = "没有找到存档：%s" % save_path
		_emit_load_failed(missing_message)
		return false

	var file: FileAccess = FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		var open_message: String = "无法读取存档：%s" % save_path
		_emit_load_failed(open_message)
		return false

	var json_text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(json_text)
	if not parsed is Dictionary:
		var parse_message: String = "存档格式无效：%s" % save_path
		_emit_load_failed(parse_message)
		return false

	_apply_save_data(parsed as Dictionary)
	load_completed.emit(save_path)
	_set_feedback_message("已读取存档。")
	return true


# 开始新游戏；会重置全局状态和当前地图已注册的局部状态。
# 形参：无。
func start_new_game() -> void:
	_reset_global_services()
	for key in _registered_state_nodes.keys():
		var state_node: Node = _get_registered_state_node(str(key))
		if state_node != null and state_node.has_method("load_save_data"):
			state_node.call("load_save_data", {})
	new_game_started.emit()
	_set_feedback_message("已开始新游戏。")


# 返回默认存档文件是否存在。
# 形参：无。
func has_save_file() -> bool:
	return FileAccess.file_exists(_resolve_save_path(""))


# 构建完整存档字典。
# 形参：无。
func _build_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"saved_unix_time": int(Time.get_unix_time_from_system()),
		"global": _build_global_save_data(),
		"world": _build_registered_world_save_data(),
	}


# 构建全局服务存档数据。
# 形参：无。
func _build_global_save_data() -> Dictionary:
	return {
		"game_clock": _get_save_data_from_node("/root/GameClockService"),
		"resource_bank": _get_save_data_from_node("/root/ResourceBankService"),
		"runtime_instance_ids": _get_save_data_from_node("/root/RuntimeInstanceIdService"),
	}


# 构建当前地图注册状态的存档数据。
# 形参：无。
func _build_registered_world_save_data() -> Dictionary:
	var world_data: Dictionary = {}
	_cleanup_invalid_state_refs()
	for key in _registered_state_nodes.keys():
		var state_node: Node = _get_registered_state_node(str(key))
		if state_node == null or not state_node.has_method("get_save_data"):
			continue
		var raw_data: Variant = state_node.call("get_save_data")
		if raw_data is Dictionary:
			world_data[str(key)] = raw_data
	return world_data


# 应用完整存档字典。
# 形参 save_data：从 JSON 解析出的完整存档数据。
func _apply_save_data(save_data: Dictionary) -> void:
	var global_data: Dictionary = _get_dictionary(save_data, "global")
	_load_node_from_data("/root/GameClockService", _get_dictionary(global_data, "game_clock"))
	_load_node_from_data("/root/ResourceBankService", _get_dictionary(global_data, "resource_bank"))
	_load_node_from_data("/root/RuntimeInstanceIdService", _get_dictionary(global_data, "runtime_instance_ids"))

	var world_data: Dictionary = _get_dictionary(save_data, "world")
	for key in world_data.keys():
		var state_node: Node = _get_registered_state_node(str(key))
		if state_node == null or not state_node.has_method("load_save_data"):
			continue
		var state_data: Dictionary = _get_dictionary(world_data, str(key))
		state_node.call("load_save_data", state_data)


# 重置全局服务到新游戏状态。
# 形参：无。
func _reset_global_services() -> void:
	var game_clock: Node = get_node_or_null("/root/GameClockService")
	if game_clock != null and game_clock.has_method("reset_clock"):
		game_clock.call("reset_clock")

	var resource_bank: Node = get_node_or_null("/root/ResourceBankService")
	if resource_bank != null and resource_bank.has_method("reset_amounts"):
		resource_bank.call("reset_amounts")

	var runtime_ids: Node = get_node_or_null("/root/RuntimeInstanceIdService")
	if runtime_ids != null and runtime_ids.has_method("reset_allocator"):
		runtime_ids.call("reset_allocator")


# 从节点读取存档数据。
# 形参 node_path：目标节点的绝对路径。
func _get_save_data_from_node(node_path: String) -> Dictionary:
	var node: Node = get_node_or_null(NodePath(node_path))
	if node == null or not node.has_method("get_save_data"):
		return {}
	var raw_data: Variant = node.call("get_save_data")
	if raw_data is Dictionary:
		return raw_data as Dictionary
	return {}


# 把字典数据交给节点读取。
# 形参 node_path：目标节点的绝对路径；data：该节点的存档数据。
func _load_node_from_data(node_path: String, data: Dictionary) -> void:
	var node: Node = get_node_or_null(NodePath(node_path))
	if node != null and node.has_method("load_save_data"):
		node.call("load_save_data", data)


# 解析存档路径。
# 形参 path：调用方传入的路径；为空时使用默认路径。
func _resolve_save_path(path: String) -> String:
	if path.strip_edges() == "":
		return default_save_path
	return path


# 获取已注册状态节点。
# 形参 key：注册状态键。
func _get_registered_state_node(key: String) -> Node:
	if not _registered_state_nodes.has(key):
		return null
	var state_ref: WeakRef = _registered_state_nodes[key] as WeakRef
	if state_ref == null:
		_registered_state_nodes.erase(key)
		return null
	var state_node: Node = state_ref.get_ref() as Node
	if state_node == null:
		_registered_state_nodes.erase(key)
	return state_node


# 清理已经失效的注册节点引用。
# 形参：无。
func _cleanup_invalid_state_refs() -> void:
	for key in _registered_state_nodes.keys():
		var state_ref: WeakRef = _registered_state_nodes[key] as WeakRef
		if state_ref == null or state_ref.get_ref() == null:
			_registered_state_nodes.erase(key)


# 从字典安全读取子字典。
# 形参 source：来源字典；key：字段名。
func _get_dictionary(source: Dictionary, key: String) -> Dictionary:
	var raw_value: Variant = source.get(key, {})
	if raw_value is Dictionary:
		return raw_value as Dictionary
	return {}


# 广播存档失败。
# 形参 message：失败说明。
func _emit_save_failed(message: String) -> void:
	save_failed.emit(message)
	_set_feedback_message(message)


# 广播读档失败。
# 形参 message：失败说明。
func _emit_load_failed(message: String) -> void:
	load_failed.emit(message)
	_set_feedback_message(message)


# 设置全局反馈文本。
# 形参 message：中文反馈文本。
func _set_feedback_message(message: String) -> void:
	var feedback_service: Node = get_node_or_null("/root/FeedbackService")
	if feedback_service != null and feedback_service.has_method("set_message"):
		feedback_service.call("set_message", message)
		return

	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_feedback_message_changed"):
		event_bus.call("emit_feedback_message_changed", message)
