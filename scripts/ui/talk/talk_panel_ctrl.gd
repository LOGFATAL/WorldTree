extends Control
class_name TalkPanelCtrl

# Main 中唯一的 TALK 模态外壳：负责玩家冻结、专属 View 生命周期和安全关闭。

# 显示当前说话者名称。
@onready var _speaker_label: Label = %SpeakerLabel

# 显示公共交谈状态和错误反馈。
@onready var _message_label: Label = %MessageLabel

# 关闭当前交谈面板的按钮。
@onready var _close_button: Button = %CloseButton

# 动态承载 TalkComp 指定的专属内容。
@onready var _content_host: MarginContainer = %ContentHost

# 当前绑定的玩家。
var _player: PlayerCtrl = null

# 当前提供专属视图的 TALK 组件。
var _talk_comp: TalkComp = null

# 当前动态创建的业务内容视图。
var _talk_view: TalkView = null

# 打开前玩家是否允许移动，供关闭时精确恢复。
var _previous_movement_enabled: bool = true


# 节点就绪时验证场景节点并监听 TALK 打开请求。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(_speaker_label), "TalkPanelCtrl：缺少 SpeakerLabel。")
	assert(is_instance_valid(_message_label), "TalkPanelCtrl：缺少 MessageLabel。")
	assert(is_instance_valid(_close_button), "TalkPanelCtrl：缺少 CloseButton。")
	assert(is_instance_valid(_content_host), "TalkPanelCtrl：缺少 ContentHost。")
	_close_button.pressed.connect(_on_close_button_pressed)
	UiStateService.talk_panel_open_requested.connect(_on_talk_panel_open_requested)
	hide()


# 节点意外退出时清理 View、恢复玩家并重置仍属于 TALK 的模态状态。
# 形参：无。
func _exit_tree() -> void:
	if visible:
		_cleanup_panel()
	if UiStateService.active_modal == UiStateService.ModalUi.TALK:
		UiStateService.commit_close(UiStateService.ModalUi.TALK)


# 响应包含 Player 和 TalkComp 的正式打开请求。
# ctx：TALK 交互上下文。
func _on_talk_panel_open_requested(ctx: InteractionCtx) -> void:
	var player := ctx.actor as PlayerCtrl
	var talk_comp := ctx.action_target as TalkComp
	assert(is_instance_valid(player), "TalkPanelCtrl：TALK 缺少 PlayerCtrl。")
	assert(is_instance_valid(talk_comp), "TalkPanelCtrl：TALK 缺少 TalkComp。")
	assert(_talk_view == null, "TalkPanelCtrl：打开前旧 TalkView 没有清理。")

	var instance := talk_comp.talk_view_scene.instantiate()
	var talk_view := instance as TalkView
	assert(talk_view != null, "TalkPanelCtrl：talk_view_scene 根节点必须继承 TalkView。")
	_player = player
	_talk_comp = talk_comp
	_talk_view = talk_view
	_previous_movement_enabled = player.is_movement_enabled()
	player.set_movement_enabled(false)
	_speaker_label.text = talk_comp.speaker_name
	_message_label.text = ""
	_content_host.add_child(talk_view)
	talk_view.close_requested.connect(_on_view_close_requested)
	talk_view.setup(talk_comp.talk_target, player)
	player.tree_exiting.connect(_on_talk_target_exiting, CONNECT_ONE_SHOT)
	talk_comp.tree_exiting.connect(_on_talk_target_exiting, CONNECT_ONE_SHOT)
	talk_comp.talk_target.tree_exiting.connect(_on_talk_target_exiting, CONNECT_ONE_SHOT)
	show()


# 关闭 TALK，清理专属 View 并恢复玩家移动状态。
# 形参：无。
func try_close_panel() -> SystemResult:
	if not visible:
		return SystemResult.success("交谈面板已经关闭。")
	if UiStateService.active_modal != UiStateService.ModalUi.TALK:
		return SystemResult.failure("当前模态状态不是交谈面板。")
	_cleanup_panel()
	var result := UiStateService.commit_close(UiStateService.ModalUi.TALK)
	assert(result.succeeded, "TalkPanelCtrl：清理后提交关闭失败。")
	return SystemResult.success("交谈面板已关闭。")


# 清理 View、生命周期监听、显示文本和玩家冻结。
# 形参：无。
func _cleanup_panel() -> void:
	_disconnect_targets()
	if is_instance_valid(_talk_view):
		_talk_view.teardown()
		if _talk_view.close_requested.is_connected(_on_view_close_requested):
			_talk_view.close_requested.disconnect(_on_view_close_requested)
		_talk_view.queue_free()
	_talk_view = null
	hide()
	_speaker_label.text = ""
	_message_label.text = ""
	if is_instance_valid(_player):
		_player.set_movement_enabled(_previous_movement_enabled)
	_player = null
	_talk_comp = null


# 断开对 TalkComp 和业务目标退出树的监听。
# 形参：无。
func _disconnect_targets() -> void:
	if is_instance_valid(_player) and _player.tree_exiting.is_connected(_on_talk_target_exiting):
		_player.tree_exiting.disconnect(_on_talk_target_exiting)
	if is_instance_valid(_talk_comp) and _talk_comp.tree_exiting.is_connected(_on_talk_target_exiting):
		_talk_comp.tree_exiting.disconnect(_on_talk_target_exiting)
	if is_instance_valid(_talk_comp) and is_instance_valid(_talk_comp.talk_target):
		if _talk_comp.talk_target.tree_exiting.is_connected(_on_talk_target_exiting):
			_talk_comp.talk_target.tree_exiting.disconnect(_on_talk_target_exiting)


# 公共关闭按钮请求关闭 TALK。
# 形参：无。
func _on_close_button_pressed() -> void:
	try_close_panel()


# 专属 TalkView 请求离开时关闭 TALK。
# 形参：无。
func _on_view_close_requested() -> void:
	try_close_panel()


# TalkComp 或业务目标失效时安全关闭并恢复玩家。
# 形参：无。
func _on_talk_target_exiting() -> void:
	if visible:
		try_close_panel()
