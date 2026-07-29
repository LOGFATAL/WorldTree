extends Node

# HudCtrl 当前天数与最新反馈显示的集成测试。

# 正式 HUD 场景。
const HUD_SCENE: PackedScene = preload("res://scenes/ui/hud.tscn")


# 验证 HUD 初始读取、信号刷新和旧标签清理。形参：无。
func _ready() -> void:
	GameClockService.set_day(7)
	FeedbackService.set_message("HUD 初始反馈")

	var hud := HUD_SCENE.instantiate() as HudCtrl
	add_child(hud)
	var day_label := hud.get_node("DayLabel") as Label
	var feedback_label := hud.get_node("FeedbackLabel") as Label
	var weather_label := hud.get_node("WeatherLabel") as Label

	if not _expect(hud.get_child_count() == 3 and weather_label != null, "HUD 应该保留日期、天气和反馈标签。"):
		return
	if not _expect(
		day_label.text == "第 7 天 06:00 清晨" and feedback_label.text == "HUD 初始反馈",
		"HUD 没有读取服务当前状态。"
	):
		return
	if not _expect(not _has_legacy_labels(hud), "HUD 场景仍然存在已经退役的旧标签。"):
		return

	GameClockService.set_day(8)
	FeedbackService.set_message("HUD 更新反馈")
	if not _expect(day_label.text == "第 8 天 06:00 清晨", "day_changed 没有更新 DayLabel。"):
		return
	if not _expect(feedback_label.text == "HUD 更新反馈", "feedback_message_changed 没有更新 FeedbackLabel。"):
		return

	hud.free()
	print("[WorldTreeTest] HUD ctrl passed")
	get_tree().quit(0)


# 判断 HUD 是否仍包含任何旧标签。
# hud：需要检查的正式 HUD 实例。
func _has_legacy_labels(hud: HudCtrl) -> bool:
	var legacy_names := [
		"ResourceLabel",
		"StageLabel",
		"GoalLabel",
		"RevivalLabel",
		"BuildingLabel",
		"RuleLabel",
	]
	for node_name: String in legacy_names:
		if hud.has_node(node_name):
			return true
	return false


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
