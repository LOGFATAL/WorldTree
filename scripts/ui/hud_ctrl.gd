extends VBoxContainer
class_name HudCtrl

# 显示当前游戏天数的标签。
@onready var _day_label: Label = $DayLabel

# 显示最新玩法反馈的标签。
@onready var _feedback_label: Label = $FeedbackLabel


# 节点就绪后监听日期和反馈服务，并读取当前状态。形参：无。
func _ready() -> void:
	GameClockService.day_changed.connect(_on_day_changed)
	FeedbackService.feedback_message_changed.connect(_on_feedback_message_changed)
	var main_save_ctrl := get_node_or_null("../../ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if is_instance_valid(main_save_ctrl):
		main_save_ctrl.load_completed.connect(refresh_from_services)

	refresh_from_services()


# 主动读取最终服务状态，供初始显示和静默读档完成后统一刷新。
# 形参：无。
func refresh_from_services() -> void:
	_on_day_changed(GameClockService.get_day())
	_on_feedback_message_changed(FeedbackService.get_latest_message())


# 更新当前天数显示。
# day：新的当前游戏天数。
func _on_day_changed(day: int) -> void:
	_day_label.text = "第 %d 天" % day


# 更新最新玩法反馈显示。
# message：FeedbackService 保存的最新反馈文本。
func _on_feedback_message_changed(message: String) -> void:
	_feedback_label.text = message
