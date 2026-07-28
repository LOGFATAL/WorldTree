extends Node

# WT-043 正式时钟配置、日段、02:00 幂等和清晨跳跃测试。

var _forced_faint_days: Array[int] = []


# 依次验证配置换算、日段边界、强制昏倒和快照恢复。形参：无。
func _ready() -> void:
	GameClockService.reset_session_state()
	GameClockService.forced_faint_requested.connect(_on_forced_faint_requested)
	var activation := GameClockService.set_session_active(true)
	if not _expect(activation.succeeded, "正式时钟无法读取全局配置。"):
		return
	if not _test_config_and_initial_time():
		return
	if not _test_period_boundaries():
		return
	if not _test_forced_faint_and_jump():
		return
	if not _test_snapshot_validation():
		return
	GameClockService.set_session_active(false)
	GameClockService.reset_session_state()
	print("[WorldTreeTest] game clock service passed")
	get_tree().quit(0)


# 验证 default=1080 的基础换算和新会话时间。
# 形参：无。
func _test_config_and_initial_time() -> bool:
	return _expect(
		GameClockService.get_day() == 1
		and GameClockService.get_hour() == 6
		and GameClockService.get_minute() == 0
		and is_equal_approx(GameClockService.get_game_day_real_seconds(), 1080.0)
		and is_equal_approx(GameClockService.get_real_seconds_per_game_minute(), 0.75),
		"新会话时间或 default 时钟换算错误。"
	)


# 验证四个日段的起止边界。
# 形参：无。
func _test_period_boundaries() -> bool:
	var cases: Array = [
		[360.0, GameClockService.DayPeriod.MORNING],
		[479.0, GameClockService.DayPeriod.MORNING],
		[480.0, GameClockService.DayPeriod.DAY],
		[1079.0, GameClockService.DayPeriod.DAY],
		[1080.0, GameClockService.DayPeriod.DUSK],
		[1319.0, GameClockService.DayPeriod.DUSK],
		[1320.0, GameClockService.DayPeriod.NIGHT],
		[119.0, GameClockService.DayPeriod.NIGHT],
	]
	for case: Array in cases:
		var restore := GameClockService.load_save_data(_clock_data(2, float(case[0])))
		if not _expect(restore.succeeded, "日段边界 fixture 无法恢复。"):
			return false
		if not _expect(GameClockService.get_day_period() == int(case[1]), "日段边界分类错误：%s。" % case[0]):
			return false
	return true


# 验证 02:00 只请求一次，并正确计算到次日 06:00 的补算秒数。
# 形参：无。
func _test_forced_faint_and_jump() -> bool:
	if not _expect(GameClockService.load_save_data(_clock_data(2, 119.0)).succeeded, "01:59 fixture 无法恢复。"):
		return false
	GameClockService._advance_real_seconds(0.75)
	GameClockService._advance_real_seconds(30.0)
	if not _expect(
		GameClockService.get_hour() == 2
		and GameClockService.get_minute() == 0
		and _forced_faint_days == [2],
		"02:00 强制昏倒请求没有保持幂等。"
	):
		return false
	var jump := GameClockService.prepare_next_morning_jump()
	if not _expect(
		jump.succeeded
		and is_equal_approx(float(jump.changes["skipped_game_minutes"]), 240.0)
		and is_equal_approx(float(jump.changes["simulated_real_seconds"]), 180.0),
		"02:00 到 06:00 的时间跳跃换算错误。"
	):
		return false
	GameClockService.commit_next_morning()
	return _expect(
		GameClockService.get_day() == 3
		and GameClockService.get_hour() == 6
		and GameClockService.get_minute() == 0,
		"清晨提交没有推进玩法日并恢复 06:00。"
	)


# 验证快照保存完整字段，并拒绝配置基线和睡眠跳过区间错误。
# 形参：无。
func _test_snapshot_validation() -> bool:
	var snapshot := GameClockService.get_save_data()
	if not _expect(GameClockService.can_load_save_data(snapshot).succeeded, "当前时钟快照应该有效。"):
		return false
	var wrong_baseline := snapshot.duplicate(true)
	wrong_baseline["game_day_real_seconds"] = 900.0
	if not _expect(not GameClockService.can_load_save_data(wrong_baseline).succeeded, "错误配置基线必须拒绝。"):
		return false
	var skipped_interval := snapshot.duplicate(true)
	skipped_interval["minute_of_day"] = 180.0
	return _expect(
		not GameClockService.can_load_save_data(skipped_interval).succeeded,
		"02:00 至 06:00 的跳过区间不能进入存档。"
	)


# 构造使用当前正式配置基线的时钟快照。
# day_value/minute_value：目标玩法日和 24 小时制分钟。
func _clock_data(day_value: int, minute_value: float) -> Dictionary:
	return {
		"day": day_value,
		"minute_of_day": minute_value,
		"game_day_real_seconds": 1080.0,
	}


# 记录强制昏倒请求的玩法日。
# day_value：请求发生时的玩法日。
func _on_forced_faint_requested(day_value: int) -> void:
	_forced_faint_days.append(day_value)


# 验证测试条件，失败时输出错误并结束测试。
# condition/message：必须满足的条件及失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	GameClockService.set_session_active(false)
	get_tree().quit(1)
	return false
