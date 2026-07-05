extends Node
class_name FeedbackService

# 反馈文本服务：缓存最近一次玩法反馈，并把反馈变化广播出去。
# 它不判断玩法是否成功，也不直接操作 HUD；HUD 仍可继续监听具体系统或未来改为监听本服务。

# 反馈文本变化后发出；message 是最新反馈文本。
signal feedback_message_changed(message: String)

# 最近一次反馈文本。
var latest_message: String = ""


# 返回最近一次反馈文本。
# 形参：无。
func get_latest_message() -> String:
	return latest_message


# 写入新的反馈文本，并同步到 EventBus。
# 形参 message：最新反馈文本。
func set_message(message: String) -> void:
	latest_message = message
	feedback_message_changed.emit(latest_message)

	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_feedback_message_changed"):
		event_bus.call("emit_feedback_message_changed", latest_message)


# 清空反馈文本。
# 形参：无。
func clear_message() -> void:
	set_message("")