extends VBoxContainer
class_name HudCtrl

# 显示当前游戏日期、时间和日段的标签。
@onready var _day_label: Label = $DayLabel

# 显示最新玩法反馈的标签。
@onready var _feedback_label: Label = $FeedbackLabel
@onready var _weather_label: Label = $WeatherLabel


# 节点就绪后监听日期和反馈服务，并读取当前状态。形参：无。
func _ready() -> void:
	GameClockService.day_changed.connect(_on_day_changed)
	GameClockService.time_changed.connect(_on_time_changed)
	GameClockService.day_period_changed.connect(_on_day_period_changed)
	FeedbackService.feedback_message_changed.connect(_on_feedback_message_changed)
	var weather_ctrl := get_node_or_null("../../ServicesRoot/WeatherCtrl") as WeatherCtrl
	if is_instance_valid(weather_ctrl):
		weather_ctrl.weather_changed.connect(_on_weather_changed)

	var main_save_ctrl := get_node_or_null("../../ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if is_instance_valid(main_save_ctrl):
		main_save_ctrl.load_completed.connect(refresh_from_services)

	refresh_from_services()


# 主动读取最终服务状态，供初始显示和静默读档完成后统一刷新。
# 形参：无。
func refresh_from_services() -> void:
	_refresh_clock()
	_refresh_weather()
	_on_feedback_message_changed(FeedbackService.get_latest_message())


# 更新当前天数显示。
# day：新的当前游戏天数。
func _on_day_changed(day: int) -> void:
	_refresh_clock(day)


# 时间整数分钟变化后刷新完整时钟显示。
# _day/_hour/_minute：信号携带的当前值；统一从服务读取以避免组合旧状态。
func _on_time_changed(_day: int, _hour: int, _minute: int) -> void:
	_refresh_clock()


# 日段变化后刷新完整时钟显示。
# _period：信号携带的新日段；统一从服务读取。
func _on_day_period_changed(_period: GameClockService.DayPeriod) -> void:
	_refresh_clock()


# 从唯一时钟服务刷新日期、HH:MM 和日段。
# day_override：day_changed 路径传入的新日期；其他路径保持 -1。
func _refresh_clock(day_override: int = -1) -> void:
	var current_day := GameClockService.get_day() if day_override < 1 else day_override
	_day_label.text = "第 %d 天 %02d:%02d %s" % [
		current_day,
		GameClockService.get_hour(),
		GameClockService.get_minute(),
		_get_period_label(GameClockService.get_day_period()),
	]


# 返回 HUD 使用的固定中文日段名称。
# period：当前 GameClockService 日段。
func _get_period_label(period: GameClockService.DayPeriod) -> String:
	match period:
		GameClockService.DayPeriod.MORNING:
			return "清晨"
		GameClockService.DayPeriod.DAY:
			return "白天"
		GameClockService.DayPeriod.DUSK:
			return "黄昏"
		GameClockService.DayPeriod.NIGHT:
			return "夜晚"
	return ""


# 更新最新玩法反馈显示。
# message：FeedbackService 保存的最新反馈文本。
func _on_weather_changed(_current_weather: int, _forecast_weather: int, _forecast_day: int) -> void:
	_refresh_weather()


func _refresh_weather() -> void:
	var weather_ctrl := get_node_or_null("../../ServicesRoot/WeatherCtrl") as WeatherCtrl
	if not is_instance_valid(weather_ctrl) or not weather_ctrl.is_initialized():
		_weather_label.text = ""
		return
	var current := weather_ctrl.get_current_weather_info()
	var forecast := weather_ctrl.get_forecast_weather_info()
	if current == null or forecast == null:
		_weather_label.text = ""
		return
	_weather_label.text = "%s %s  明日 %s" % [
		_get_weather_icon(current.id), current.name, _get_weather_icon(forecast.id)
	]
	_weather_label.tooltip_text = "明日：%s" % forecast.name


func _get_weather_icon(weather_id: int) -> String:
	match weather_id:
		GlobalConfig.WeatherType.CLEAR:
			return "☀"
		GlobalConfig.WeatherType.CLOUDY:
			return "☁"
		GlobalConfig.WeatherType.RAIN:
			return "☂"
		GlobalConfig.WeatherType.SNOW:
			return "❄"
	return "?"


func _on_feedback_message_changed(message: String) -> void:
	_feedback_label.text = message