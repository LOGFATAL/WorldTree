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