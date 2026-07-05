extends Node
class_name PurifierRuntimeState

# 净化器运行时状态：保存当前地图使用的净化器类型和等级。
# 静态输入输出仍由 PurifierDef / PurifierLevelDef 提供，这里只保存“现在是几级”。

# 净化器等级变化后发出；purifier_id 是设备类型 ID，level 是新等级。
signal purifier_level_changed(purifier_id: StringName, level: int)

# 当前管理的净化器类型 ID。
@export var purifier_id: StringName = GameIds.PURIFIER_SIMPLE

# 当前净化器等级。
@export var current_level: int = 1


# 场景就绪后规范化等级并广播一次当前状态。
# 形参：无。
func _ready() -> void:
	set_current_level(current_level)


# 返回当前净化器等级。
# 形参：无。
func get_current_level() -> int:
	if current_level < 1:
		return 1
	return current_level


# 设置当前净化器等级；小于 1 的输入会被修正为 1。
# 形参 level：希望设置的新等级。
func set_current_level(level: int) -> void:
	var safe_level: int = level
	if safe_level < 1:
		safe_level = 1
	if current_level == safe_level:
		return

	current_level = safe_level
	purifier_level_changed.emit(purifier_id, current_level)


# 解锁至少到指定等级；只提升，不降低。
# 形参 level：希望至少达到的等级。
func unlock_level(level: int) -> void:
	if level > get_current_level():
		set_current_level(level)


# 返回可存档的净化器运行时数据。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"purifier_id": String(purifier_id),
		"current_level": get_current_level(),
	}


# 从存档数据恢复净化器运行时状态。
# 形参 data：由 get_save_data() 或未来 SaveService 提供的净化器状态字典。
func load_save_data(data: Dictionary) -> void:
	purifier_id = StringName(str(data.get("purifier_id", String(GameIds.PURIFIER_SIMPLE))))
	set_current_level(int(data.get("current_level", 1)))