extends Node

func _ready() -> void:
	GameClockService.reset_session_state()
	GameClockService.reset_clock()
	if not _expect(ConfigDb.is_loaded(), "天气测试前配置必须完成加载。"):
		return
	if not _test_weather_lifecycle():
		return
	print("[WorldTreeTest] WT-044 weather ctrl passed")
	get_tree().quit(0)


func _test_weather_lifecycle() -> bool:
	var weather := WeatherCtrl.new()
	add_child(weather)
	if not _expect(weather.initialize_new_game(7319).succeeded, "新游戏天气初始化应该成功。"):
		return false
	if not _expect(weather.current_weather == GlobalConfig.WeatherType.CLEAR, "第 1 天必须固定为晴朗。"):
		return false
	if not _expect(weather.forecast_day == 2, "新游戏必须只生成第 2 天预报。"):
		return false
	if not _expect(weather.get_save_data()["miss_counts"].size() == 4, "天气快照必须保存四种天气的 miss。"):
		return false
	var normal_plan := weather.prepare_next_day(1)
	if not _expect(normal_plan.succeeded, "第 1 天应该能准备次日天气计划。"):
		return false
	if not _expect(weather.commit_prepared_plan(normal_plan.changes["plan"]).succeeded, "天气计划应该原子提交。"):
		return false
	if not _expect(weather.current_weather >= GlobalConfig.WeatherType.CLEAR, "提交后当前天气必须有效。"):
		return false
	var miss_counts: Dictionary = {0: 0, 1: 0, 2: 0, 3: 0}
	var snow := ConfigDb.world.get_weather(GlobalConfig.WeatherType.SNOW)
	miss_counts[snow.id] = snow.threshold
	var winter_draw := weather._build_forecast_draw(91, miss_counts)
	if not _expect(winter_draw.succeeded, "冬季天气抽取应该成功。"):
		return false
	if not _expect(int(winter_draw.changes["weather"]) == GlobalConfig.WeatherType.SNOW, "达到阈值的冬季雪必须优先选中。"):
		return false
	var spring_draw := weather._build_forecast_draw(1, miss_counts)
	if not _expect(spring_draw.succeeded, "春季天气抽取应该成功。"):
		return false
	if not _expect(int(spring_draw.changes["weather"]) != GlobalConfig.WeatherType.SNOW, "雪在非冬季不得参与抽取。"):
		return false
	var snapshot := weather.get_save_data()
	var restored := WeatherCtrl.new()
	add_child(restored)
	if not _expect(restored.load_save_data(snapshot, 7319, int(snapshot["forecast_day"]) - 1).succeeded, "天气快照应能精确恢复。"):
		return false
	if not _expect(restored.get_save_data() == snapshot, "恢复后的天气快照必须保持一致。"):
		return false
	return true


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false