extends Node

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


# 静默重置单局日期，避免候选 Main 恢复前广播普通玩法信号。
# 形参：无。
func reset_session_state() -> void:
	day = 1


# 返回不包含局部版本号的正式日期快照。
# 形参：无。
func get_save_data() -> Dictionary:
	return {"day": day}


# 无副作用地验证日期存档。
# data：准备恢复的 clock 分区。
func can_load_save_data(data: Dictionary) -> SystemResult:
	if data.size() != 1 or not data.has("day"):
		return SystemResult.failure("日期存档字段无效。")

	var raw_day: Variant = data["day"]
	if not raw_day is int and not raw_day is float:
		return SystemResult.failure("日期存档中的 day 必须是数字。")

	var numeric_day := float(raw_day)
	if is_nan(numeric_day) or is_inf(numeric_day) or numeric_day != floorf(numeric_day) or numeric_day < 1.0:
		return SystemResult.failure("日期存档中的 day 必须是大于零的整数。")

	return SystemResult.success("日期存档有效。")


# 静默恢复已经通过预检的日期，不发送 day_changed。
# data：准备恢复的 clock 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation

	day = int(data["day"])
	return SystemResult.success("日期已经恢复。")


# 广播当前天数。形参：无。
func _emit_day_changed() -> void:
	day_changed.emit(day)
