extends TalkView
class_name StandardNpcView

# 普通动态 NPC 的首版 TALK 首页，只暴露聊聊和离开两个明确命令。

@onready var _chat_button := %ChatButton as Button
@onready var _leave_button := %LeaveButton as Button


func setup(talk_target: Node, player: PlayerCtrl) -> void:
	assert(talk_target is RegionActorCtrl, "StandardNpcView：talk_target 必须是 RegionActorCtrl。")
	assert(is_instance_valid(player), "StandardNpcView：缺少 PlayerCtrl。")
	_chat_button.pressed.connect(_on_chat_pressed)
	_leave_button.pressed.connect(_on_leave_pressed)


func teardown() -> void:
	if _chat_button.pressed.is_connected(_on_chat_pressed):
		_chat_button.pressed.disconnect(_on_chat_pressed)
	if _leave_button.pressed.is_connected(_on_leave_pressed):
		_leave_button.pressed.disconnect(_on_leave_pressed)


func _on_chat_pressed() -> void:
	next_dialog_requested.emit()


func _on_leave_pressed() -> void:
	close_requested.emit()
