extends Node
class_name RestorationState

# 复苏状态：保存当前地图复苏进度中会变化的运行时状态。
# 当前只管理第一片土地复苏和根下入口显现，后续可扩展到区域/地块级复苏。

# 复苏状态变化后发出；revived 表示首片土地是否复苏，root_cellar_revealed 表示根下入口是否显现。
signal revival_state_changed(revived: bool, root_cellar_revealed: bool)

# 首片复苏地块是否已经触发。
var revived: bool = false

# 根下遗迹入口是否已经显现。
var root_cellar_revealed: bool = false


# 场景就绪后主动广播一次当前复苏状态，方便 HUD 初始化。
# 形参：无。
func _ready() -> void:
	_emit_revival_state_changed()


# 返回当前复苏状态快照。
# 形参：无。
func get_revival_state() -> Dictionary:
	return {
		"revived": revived,
		"root_cellar_revealed": root_cellar_revealed,
	}


# 设置复苏状态。
# 形参 new_revived：首片土地是否复苏；new_root_cellar_revealed：根下入口是否显现。
func set_revival_state(new_revived: bool, new_root_cellar_revealed: bool) -> void:
	var changed: bool = revived != new_revived or root_cellar_revealed != new_root_cellar_revealed
	revived = new_revived
	root_cellar_revealed = new_root_cellar_revealed
	if changed:
		_emit_revival_state_changed()


# 触发首次复苏；返回 true 表示这是第一次复苏，调用方可以发放首次奖励。
# 形参：无。
func revive_first_patch() -> bool:
	var first_revival: bool = not revived
	set_revival_state(true, true)
	return first_revival


# 返回可存档的复苏状态。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"revived": revived,
		"root_cellar_revealed": root_cellar_revealed,
	}


# 从存档数据恢复复苏状态。
# 形参 data：由 get_save_data() 或未来 SaveService 提供的复苏状态字典。
func load_save_data(data: Dictionary) -> void:
	set_revival_state(
		bool(data.get("revived", false)),
		bool(data.get("root_cellar_revealed", false))
	)


# 发出当前复苏状态，并同步到 EventBus。
# 形参：无。
func _emit_revival_state_changed() -> void:
	revival_state_changed.emit(revived, root_cellar_revealed)

	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_revival_state_changed"):
		event_bus.call("emit_revival_state_changed", revived, root_cellar_revealed)