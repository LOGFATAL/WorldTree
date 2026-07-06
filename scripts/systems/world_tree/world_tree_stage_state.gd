extends Node
class_name WorldTreeStageState

# 世界树阶段运行时状态：保存当前世界树阶段，并提供当前/下一阶段查询。
# 静态阶段数据由 DefinitionDb 读取，资源消耗由 WorldTreeActionExecutor 执行。

# 世界树阶段变化后发出；stage_id 是新阶段稳定 ID，stage_index 和 display_name 用于 HUD 快速刷新。
signal world_tree_stage_changed(stage_id: StringName, stage_index: int, display_name: String)

# 起始阶段 ID；新游戏或没有存档时从这里开始。
@export var starting_stage_id: StringName = GameIds.WORLD_TREE_STAGE_ROOT_DORMANT

# 当前阶段 ID；运行时和未来存档都会保存这个稳定 ID。
var current_stage_id: StringName = &""


# 场景就绪后确保当前阶段有有效默认值，并广播一次状态。
# 形参：无。
func _ready() -> void:
	if String(current_stage_id) == "":
		current_stage_id = _get_starting_stage_id()
	_emit_stage_changed()


# 返回当前阶段 ID。
# 形参：无。
func get_current_stage_id() -> StringName:
	if String(current_stage_id) == "":
		return _get_starting_stage_id()
	return current_stage_id


# 返回当前阶段定义；找不到时返回 null。
# 形参：无。
func get_current_stage_def() -> Resource:
	return _get_stage_def(get_current_stage_id())


# 返回下一阶段定义；没有下一阶段或找不到定义时返回 null。
# 形参：无。
func get_next_stage_def() -> Resource:
	var current_stage_def: Resource = get_current_stage_def()
	if current_stage_def == null:
		return null
	var next_stage_id: StringName = StringName(str(current_stage_def.get("next_stage_id")))
	if String(next_stage_id) == "":
		return null
	return _get_stage_def(next_stage_id)


# 尝试进入下一阶段；成功时返回 true 并广播阶段变化。
# 形参：无。
func advance_to_next_stage() -> bool:
	var next_stage_def: Resource = get_next_stage_def()
	if next_stage_def == null:
		return false

	current_stage_id = StringName(str(next_stage_def.get("stage_id")))
	_emit_stage_changed()
	return true


# 设置当前阶段 ID；用于未来读档或调试命令。
# 形参 stage_id：希望切换到的阶段稳定 ID。
func set_stage_id(stage_id: StringName) -> void:
	if String(stage_id) == "":
		return
	if _get_stage_def(stage_id) == null:
		push_warning("WorldTreeStageState: unknown stage id: %s" % stage_id)
		return
	current_stage_id = stage_id
	_emit_stage_changed()


# 返回可存档的阶段状态。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"current_stage_id": String(get_current_stage_id()),
	}


# 从存档数据恢复阶段状态；缺失或无效时回到起始阶段。
# 形参 data：由 get_save_data() 或未来 SaveService 提供的阶段状态字典。
func load_save_data(data: Dictionary) -> void:
	var loaded_stage_id: StringName = StringName(str(data.get("current_stage_id", _get_starting_stage_id())))
	if _get_stage_def(loaded_stage_id) == null:
		loaded_stage_id = _get_starting_stage_id()
	current_stage_id = loaded_stage_id
	_emit_stage_changed()


# 返回起始阶段 ID；未配置时回退到根部沉睡阶段。
# 形参：无。
func _get_starting_stage_id() -> StringName:
	if String(starting_stage_id) == "":
		return GameIds.WORLD_TREE_STAGE_ROOT_DORMANT
	return starting_stage_id


# 从 DefinitionDb 读取阶段定义。
# 形参 stage_id：阶段稳定 ID。
func _get_stage_def(stage_id: StringName) -> Resource:
	var definition_db: Node = _get_definition_db()
	if definition_db == null or not definition_db.has_method("get_world_tree_stage_def"):
		return null
	var raw_stage_def: Variant = definition_db.call("get_world_tree_stage_def", stage_id)
	return raw_stage_def as Resource


# 广播当前阶段状态。
# 形参：无。
func _emit_stage_changed() -> void:
	var stage_def: Resource = get_current_stage_def()
	var stage_index: int = 1
	var display_name: String = String(get_current_stage_id())
	if stage_def != null:
		stage_index = int(stage_def.get("stage_index"))
		if stage_def.has_method("get_safe_stage_index"):
			stage_index = int(stage_def.call("get_safe_stage_index"))
		display_name = str(stage_def.get("display_name"))

	world_tree_stage_changed.emit(get_current_stage_id(), stage_index, display_name)

	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_world_tree_stage_changed"):
		event_bus.call("emit_world_tree_stage_changed", get_current_stage_id(), stage_index, display_name)


# 返回 DefinitionDb Autoload 节点。
# 形参：无。
func _get_definition_db() -> Node:
	return get_node_or_null("/root/DefinitionDb")
