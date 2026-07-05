extends Node
class_name GameClockService

# 游戏时间服务：当前只管理“第几天”，先不做时分秒、昼夜段、天气或夜晚结算。
# 未来睡觉、天气、NPC 作息、作物和结算系统都应以它作为日期来源。

# 当前天数变化后发出；day 是新的当前天数。
signal day_changed(day: int)

# 当前天数；MVP 从第 1 天开始。
var day: int = 1


# 服务就绪后广播一次当前天数，方便 UI 或系统初始化。
# 形参：无。
func _ready() -> void:
	_emit_day_changed()


# 返回当前天数。
# 形参：无。
func get_day() -> int:
	return day


# 设置当前天数，并自动限制到至少第 1 天。
# 形参 new_day：希望设置的新天数。
func set_day(new_day: int) -> void:
	var safe_day: int = new_day
	if safe_day < 1:
		safe_day = 1
	if day == safe_day:
		return

	day = safe_day
	_emit_day_changed()


# 推进若干天，并返回推进后的当前天数。
# 形参 days：要推进的天数；小于 1 时视为推进 1 天。
func advance_day(days: int = 1) -> int:
	var safe_days: int = days
	if safe_days < 1:
		safe_days = 1
	set_day(day + safe_days)
	return day


# 重置到第 1 天，供未来新游戏或调试流程使用。
# 形参：无。
func reset_clock() -> void:
	set_day(1)


# 返回可存档的日期数据。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"day": day,
	}


# 从存档数据恢复日期；缺失字段回到第 1 天。
# 形参 data：由 get_save_data() 或未来 SaveService 提供的日期状态字典。
func load_save_data(data: Dictionary) -> void:
	set_day(int(data.get("day", 1)))


# 广播当前天数，并同步到 EventBus。
# 形参：无。
func _emit_day_changed() -> void:
	day_changed.emit(day)

	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_day_changed"):
		event_bus.call("emit_day_changed", day)