extends Node

# 游戏时间唯一所有者：管理玩法日期、显示时间、日段、正常推进和清晨时间跳跃。

const MINUTES_PER_DAY := 1440.0
const SESSION_START_MINUTE := 360.0
const FORCED_FAINT_MINUTE := 120.0
const PLAYABLE_MINUTES_PER_DAY := 1200.0

enum DayPeriod {
	MORNING,
	DAY,
	DUSK,
	NIGHT,
}

# 当前玩法日期正式变化后发出。
signal day_changed(day: int)

# 当前显示到整数分钟的时间变化后发出。
signal time_changed(day: int, hour: int, minute: int)

# 当前日段变化后发出。
signal day_period_changed(period: DayPeriod)

# 当前玩法日首次到达 02:00 时发出一次。
signal forced_faint_requested(day: int)

# 当前玩法日期；从第 1 天开始，午夜不会自行推进。
var day: int = 1

# 当前 24 小时制显示分钟，允许保留未显示的小数分钟进度。
var _minute_of_day := SESSION_START_MINUTE

# 当前配置的一整个游戏日对应的现实秒数。
var _game_day_real_seconds := 0.0

# 正式 Main 是否已经交付并允许普通时间推进。
var _session_active := false

# 当前玩法日的 02:00 请求是否已经发送。
var _forced_faint_emitted := false


# Autoload 启动时保持暂停，正式 Main 交付后才启用推进。形参：无。
# 当前配置中每季包含的玩法日数量。
var _days_per_season: int = 30


func _ready() -> void:
	set_process(false)


# 正式会话中按现实 delta 推进游戏时间。
# delta：当前帧现实秒数。
func _process(delta: float) -> void:
	_advance_real_seconds(delta)


# 返回当前玩法日期。形参：无。
func get_day() -> int:
	return day


# 返回当前显示小时。形参：无。
func get_hour() -> int:
	return int(floorf(_minute_of_day)) / 60


# 返回当前显示分钟。形参：无。
func get_minute() -> int:
	return int(floorf(_minute_of_day)) % 60


# 返回当前 24 小时制总分钟，包含未显示的小数进度。形参：无。
func get_total_minutes() -> float:
	return _minute_of_day


# 返回当前日段。形参：无。
func get_day_period() -> DayPeriod:
	var minute := int(floorf(_minute_of_day))
	if minute >= 360 and minute < 480:
		return DayPeriod.MORNING
	if minute >= 480 and minute < 1080:
		return DayPeriod.DAY
	if minute >= 1080 and minute < 1320:
		return DayPeriod.DUSK
	return DayPeriod.NIGHT


# 返回当前一整个游戏日对应的现实秒数。形参：无。
func get_game_day_real_seconds() -> float:
	return _game_day_real_seconds


# 返回一个游戏分钟对应的现实秒数。形参：无。
func get_real_seconds_per_game_minute() -> float:
	return _game_day_real_seconds / MINUTES_PER_DAY


# 从任意合法玩法日纯派生 SeasonType 位值。
# target_day：从 1 开始的玩法日。
func get_season_for_day(target_day: int) -> int:
	assert(target_day > 0, "GameClockService：季节查询 day 必须大于零。")
	var season_order := [
		GlobalConfig.SeasonType.SPRING,
		GlobalConfig.SeasonType.SUMMER,
		GlobalConfig.SeasonType.AUTUMN,
		GlobalConfig.SeasonType.WINTER,
	]
	return season_order[((target_day - 1) / _days_per_season) % season_order.size()]


# 返回目标玩法日在当前季节中的 1-based 天数。
# target_day：从 1 开始的玩法日。
func get_season_day_for_day(target_day: int) -> int:
	assert(target_day > 0, "GameClockService：季节日查询 day 必须大于零。")
	return ((target_day - 1) % _days_per_season) + 1


# 返回目标玩法日所属的 1-based 四季循环编号。
# target_day：从 1 开始的玩法日。
func get_season_cycle_for_day(target_day: int) -> int:
	assert(target_day > 0, "GameClockService：季节循环查询 day 必须大于零。")
	return ((target_day - 1) / (_days_per_season * 4)) + 1


# 返回当前玩法日派生的 SeasonType 位值。
# 形参：无。
func get_current_season() -> int:
	return get_season_for_day(day)


# 返回当前正式会话是否接受普通时间推进。形参：无。
func is_session_active() -> bool:
	return _session_active


# 设置当前天数，并自动限制到至少第 1 天。
# new_day：希望设置的新天数。
func set_day(new_day: int) -> void:
	var safe_day := maxi(new_day, 1)
	if day == safe_day:
		return
	day = safe_day
	_emit_day_changed()
	_emit_time_changed()


# 推进若干天，并返回推进后的当前天数；正式夜晚应使用 commit_next_morning()。
# days：要推进的天数；小于 1 时视为推进 1 天。
func advance_day(days: int = 1) -> int:
	set_day(day + maxi(days, 1))
	return day


# 重置到第 1 天 06:00，供新游戏和测试使用。形参：无。
func reset_clock() -> void:
	var previous_period := get_day_period()
	day = 1
	_minute_of_day = SESSION_START_MINUTE
	_forced_faint_emitted = false
	_emit_day_changed()
	_emit_time_changed()
	_emit_period_if_changed(previous_period)
	set_process(_session_active)


# 静默重置单局时间，避免候选 Main 恢复前广播普通玩法信号。形参：无。
func reset_session_state() -> void:
	_session_active = false
	day = 1
	_minute_of_day = SESSION_START_MINUTE
	_forced_faint_emitted = false
	_game_day_real_seconds = 0.0
	set_process(false)


# 切换正式会话推进状态；启用时读取并验证当前全局时钟配置。
# active：true 允许普通推进，false 保持当前时间但暂停。
func set_session_active(active: bool) -> SystemResult:
	if active:
		var config_result := _load_clock_config()
		if not config_result.succeeded:
			return config_result
	_session_active = active
	set_process(active and not _forced_faint_emitted)
	if active:
		_emit_time_changed()
		day_period_changed.emit(get_day_period())
	return SystemResult.success("游戏时钟会话状态已经更新。")


# 计算从当前时间到次日 06:00 的游戏分钟和等价现实秒，不修改时钟。
# 形参：无。
func prepare_next_morning_jump() -> SystemResult:
	var config_result := _ensure_clock_config()
	if not config_result.succeeded:
		return config_result
	var skipped_game_minutes := SESSION_START_MINUTE - _minute_of_day
	if skipped_game_minutes <= 0.0:
		skipped_game_minutes += MINUTES_PER_DAY
	return SystemResult.success("清晨时间跳跃已经计算。", {
		"skipped_game_minutes": skipped_game_minutes,
		"simulated_real_seconds": skipped_game_minutes * get_real_seconds_per_game_minute(),
	})


# 夜晚领域提交完成后推进玩法日，并把显示时间设置为次日 06:00。
# 形参：无。
func commit_next_morning() -> int:
	var previous_period := get_day_period()
	day += 1
	_minute_of_day = SESSION_START_MINUTE
	_forced_faint_emitted = false
	_emit_day_changed()
	_emit_time_changed()
	_emit_period_if_changed(previous_period)
	set_process(_session_active)
	return day


# 返回包含日期、时间和配置基线的正式时钟快照。形参：无。
func get_save_data() -> Dictionary:
	return {
		"day": day,
		"minute_of_day": _minute_of_day,
		"game_day_real_seconds": _game_day_real_seconds,
	}


# 无副作用地验证时钟存档及其配置基线。
# data：准备恢复的 clock 分区。
func can_load_save_data(data: Dictionary) -> SystemResult:
	var config_result := _ensure_clock_config()
	if not config_result.succeeded:
		return config_result
	if data.size() != 3 or not data.has_all(["day", "minute_of_day", "game_day_real_seconds"]):
		return SystemResult.failure("时钟存档字段无效。")
	if not _is_positive_integer(data["day"]):
		return SystemResult.failure("时钟存档中的 day 必须是大于零的整数。")
	if not _is_finite_number(data["minute_of_day"]):
		return SystemResult.failure("时钟存档中的 minute_of_day 必须是有限数值。")
	if not _is_finite_number(data["game_day_real_seconds"]):
		return SystemResult.failure("时钟存档中的配置基线必须是有限数值。")
	var minute := float(data["minute_of_day"])
	if minute < 0.0 or minute >= MINUTES_PER_DAY:
		return SystemResult.failure("时钟存档中的 minute_of_day 超出 24 小时范围。")
	if minute > FORCED_FAINT_MINUTE and minute < SESSION_START_MINUTE:
		return SystemResult.failure("时钟存档不能位于 02:00 至 06:00 的跳过区间。")
	if not is_equal_approx(float(data["game_day_real_seconds"]), _game_day_real_seconds):
		return SystemResult.failure("时钟存档的游戏日时长与当前配置不一致。")
	return SystemResult.success("时钟存档有效。")


# 静默恢复已经通过预检的日期和时间，不发送玩法信号。
# data：准备恢复的 clock 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation
	day = int(data["day"])
	_minute_of_day = float(data["minute_of_day"])
	_forced_faint_emitted = is_equal_approx(_minute_of_day, FORCED_FAINT_MINUTE)
	set_process(_session_active and not _forced_faint_emitted)
	return SystemResult.success("时钟已经恢复。")


# 按现实秒推进正式时钟，并在首次抵达 02:00 时停止。
# real_seconds：需要消费的现实秒数。
func _advance_real_seconds(real_seconds: float) -> void:
	if not _session_active or _forced_faint_emitted or real_seconds <= 0.0:
		return
	if is_nan(real_seconds) or is_inf(real_seconds):
		return
	var config_result := _ensure_clock_config()
	if not config_result.succeeded:
		set_process(false)
		return
	var previous_display_minute := int(floorf(_minute_of_day))
	var previous_period := get_day_period()
	var elapsed := _get_playable_elapsed_minutes(_minute_of_day)
	var game_minutes := real_seconds / get_real_seconds_per_game_minute()
	var next_elapsed := minf(elapsed + game_minutes, PLAYABLE_MINUTES_PER_DAY)
	_minute_of_day = fmod(SESSION_START_MINUTE + next_elapsed, MINUTES_PER_DAY)
	var reached_faint := is_equal_approx(next_elapsed, PLAYABLE_MINUTES_PER_DAY)
	if reached_faint:
		_minute_of_day = FORCED_FAINT_MINUTE
	if int(floorf(_minute_of_day)) != previous_display_minute:
		_emit_time_changed()
	_emit_period_if_changed(previous_period)
	if reached_faint:
		_forced_faint_emitted = true
		set_process(false)
		forced_faint_requested.emit(day)


# 返回当前时间从 06:00 开始经过的可玩分钟数。
# minute：24 小时制显示分钟。
func _get_playable_elapsed_minutes(minute: float) -> float:
	if minute >= SESSION_START_MINUTE:
		return minute - SESSION_START_MINUTE
	return MINUTES_PER_DAY - SESSION_START_MINUTE + minute


# 读取当前生成配置中的 default 时钟行。
# 形参：无。
func _load_clock_config() -> SystemResult:
	if not ConfigDb.is_loaded() or ConfigDb.world == null:
		return SystemResult.failure("全局时钟配置尚未加载。")
	var validation := ConfigDb.world.validate_clock()
	if not validation.succeeded:
		return validation
	var clock := ConfigDb.world.get_clock()
	_game_day_real_seconds = clock.game_day_real_seconds
	_days_per_season = clock.days_per_season
	return SystemResult.success("全局时钟配置已经读取。")

# 确保当前时钟已经读取有效配置。形参：无。
func _ensure_clock_config() -> SystemResult:
	if _game_day_real_seconds > 0.0:
		return SystemResult.success()
	return _load_clock_config()


# 广播当前玩法日期。形参：无。
func _emit_day_changed() -> void:
	day_changed.emit(day)


# 广播当前整数分钟显示。形参：无。
func _emit_time_changed() -> void:
	time_changed.emit(day, get_hour(), get_minute())


# 只在日段真实变化后广播。
# previous_period：时间推进或跳跃前的日段。
func _emit_period_if_changed(previous_period: DayPeriod) -> void:
	var current_period := get_day_period()
	if current_period != previous_period:
		day_period_changed.emit(current_period)


# 判断 Variant 是否为有限数值。
# value：准备验证的值。
func _is_finite_number(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var numeric := float(value)
	return not is_nan(numeric) and not is_inf(numeric)


# 判断 Variant 是否为大于零的整数。
# value：准备验证的值。
func _is_positive_integer(value: Variant) -> bool:
	if not _is_finite_number(value):
		return false
	var numeric := float(value)
	return numeric == floorf(numeric) and numeric >= 1.0
