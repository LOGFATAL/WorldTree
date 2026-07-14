extends Control
class_name PlayerPanelCtrl

# Main 场景中唯一的公共物品 UI 会话。
@export var item_ui_session: ItemUiSessionCtrl = null

# 关闭玩家面板的按钮。
@onready var _close_button: Button = %CloseButton

# 显示玩家真实背包。
@onready var _player_view: ItemContainerView = %PlayerInventoryView

# 显示物品操作和关闭失败反馈。
@onready var _feedback_label: Label = %FeedbackLabel

# 当前面板绑定的玩家。
var _active_player: PlayerCtrl = null


# 节点就绪时验证场景装配并监听玩家面板请求。
func _ready() -> void:
	assert(item_ui_session != null, "PlayerPanelCtrl：缺少 ItemUiSessionCtrl。")
	assert(_close_button != null, "PlayerPanelCtrl：缺少 CloseButton。")
	assert(_player_view != null, "PlayerPanelCtrl：缺少 PlayerInventoryView。")
	assert(_feedback_label != null, "PlayerPanelCtrl：缺少 FeedbackLabel。")

	_close_button.pressed.connect(_on_close_button_pressed)
	item_ui_session.feedback_requested.connect(
		_on_item_session_feedback_requested
	)
	UiStateService.player_panel_open_requested.connect(
		_on_player_panel_open_requested
	)
	hide()


# 响应玩家面板打开或设施失效恢复请求。
# player：需要显示背包的玩家。
# reuse_item_session：是否保留已有鼠标物品和玩家冻结状态。
func _on_player_panel_open_requested(
	player: PlayerCtrl,
	reuse_item_session: bool
) -> void:
	assert(UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL,
		"PlayerPanelCtrl：打开请求的模态状态不是 PLAYER_PANEL。")
	assert(is_instance_valid(player), "PlayerPanelCtrl：缺少有效玩家。")
	assert(is_instance_valid(player.item_container),
		"PlayerPanelCtrl：玩家缺少物品容器。")
	assert(_active_player == null, "PlayerPanelCtrl：旧玩家引用没有清理。")

	_active_player = player
	_player_view.bind_container(player.item_container)

	var bindings: Array[ItemContainerBinding] = [
		ItemContainerBinding.new(
			_player_view,
			player.item_container,
			true,
			true,
			false
		),
	]

	var session_result: SystemResult
	if reuse_item_session:
		session_result = item_ui_session.replace_bindings(bindings)
		_feedback_label.text = "设施已经失效，请先安置鼠标物品。"
	else:
		session_result = item_ui_session.begin_session(player, bindings)
		_feedback_label.text = ""

	assert(session_result.succeeded,
		"PlayerPanelCtrl：启动玩家物品会话失败：%s" % session_result.message)
	show()


# 尝试安全归还鼠标物品并关闭玩家面板。
func try_close_panel() -> SystemResult:
	if not visible:
		return SystemResult.success("玩家面板已经关闭。")
	if UiStateService.active_modal != UiStateService.ModalUi.PLAYER_PANEL:
		return SystemResult.failure("当前模态状态不是玩家面板。")

	var prepare_result := item_ui_session.try_prepare_close()
	if not prepare_result.succeeded:
		return prepare_result

	return _close_after_prepare()


# 在鼠标物品已经安全归还后关闭玩家面板。
func _close_after_prepare() -> SystemResult:
	assert(item_ui_session.is_cursor_empty(),
		"PlayerPanelCtrl：鼠标仍有物品时不能关闭面板。")

	_player_view.unbind_container()
	hide()
	item_ui_session.end_session()
	_active_player = null
	_feedback_label.text = ""

	var commit_result := UiStateService.commit_close(
		UiStateService.ModalUi.PLAYER_PANEL
	)
	assert(commit_result.succeeded,
		"PlayerPanelCtrl：玩家面板清理后提交关闭失败。")
	return SystemResult.success("玩家面板已关闭。")


# 点击关闭按钮时执行相同的安全关闭流程。
func _on_close_button_pressed() -> void:
	var result := try_close_panel()
	_feedback_label.text = result.message


# 接收公共物品会话请求显示的操作反馈。
# message：需要显示给玩家的反馈文本。
func _on_item_session_feedback_requested(message: String) -> void:
	if visible:
		_feedback_label.text = message