extends Control
class_name TaskBoardPanelCtrl

# Main 中唯一的全局任务控制器。
@export var task_ctrl: TwiglingTaskCtrl = null

@onready var _close_button: Button = %CloseButton
@onready var _task_board_view: TaskBoardView = %TaskBoardView
@onready var _discard_dialog: ConfirmationDialog = %DiscardDialog

# 当前面板冻结的玩家。
var _player: PlayerCtrl = null

# 当前打开面板的世界布告栏组件。
var _task_board_comp: TaskBoardComp = null

# 打开前玩家是否允许移动，关闭时精确恢复。
var _movement_was_enabled: bool = true

# 当前放弃确认是否用于关闭整个面板。
var _close_pending: bool = false


# 节点就绪时验证依赖并监听模态打开和放弃确认。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(task_ctrl), "TaskBoardPanelCtrl：缺少 TwiglingTaskCtrl。")
	assert(is_instance_valid(_task_board_view), "TaskBoardPanelCtrl：缺少 TaskBoardView。")
	_close_button.pressed.connect(_on_close_button_pressed)
	_task_board_view.discard_confirmation_requested.connect(_on_view_discard_confirmation_requested)
	_discard_dialog.confirmed.connect(_on_discard_confirmed)
	_discard_dialog.canceled.connect(_on_discard_cancelled)
	UiStateService.task_board_open_requested.connect(_on_task_board_open_requested)
	hide()


# 响应 UiStateService 的任务布告栏打开请求并冻结玩家移动。
# ctx：包含 Player 和 TaskBoardComp 的正式交互上下文。
func _on_task_board_open_requested(ctx: InteractionCtx) -> void:
	var player := ctx.actor as PlayerCtrl
	var board := ctx.action_target as TaskBoardComp
	assert(is_instance_valid(player), "TaskBoardPanelCtrl：OPEN 交互者必须是 PlayerCtrl。")
	assert(is_instance_valid(board), "TaskBoardPanelCtrl：OPEN 目标必须是 TaskBoardComp。")
	assert(_player == null and _task_board_comp == null, "TaskBoardPanelCtrl：旧面板会话没有清理。")

	_player = player
	_task_board_comp = board
	_movement_was_enabled = player.is_movement_enabled()
	player.set_movement_enabled(false)
	player.tree_exiting.connect(_on_player_tree_exiting, CONNECT_ONE_SHOT)
	board.tree_exiting.connect(_on_task_board_tree_exiting, CONNECT_ONE_SHOT)
	_task_board_view.setup(task_ctrl)
	_close_pending = false
	show()


# 尝试关闭面板；脏草稿存在时先显示放弃确认。
# 形参：无。
func try_close_panel() -> SystemResult:
	if not visible:
		return SystemResult.success("任务布告栏已经关闭。")
	if UiStateService.active_modal != UiStateService.ModalUi.TASK_BOARD:
		return SystemResult.failure("当前模态状态不是任务布告栏。")
	if _discard_dialog.visible:
		return SystemResult.success("正在确认是否放弃草稿。")
	if _task_board_view.has_dirty_draft():
		_close_pending = true
		_discard_dialog.popup_centered()
		return SystemResult.success("等待确认是否放弃草稿。")
	return _force_close()


# Esc 优先取消当前放弃确认；没有确认框时执行普通关闭请求。
# 形参：无。
func try_cancel_or_close_panel() -> SystemResult:
	if _discard_dialog.visible:
		_discard_dialog.hide()
		_on_discard_cancelled()
		return SystemResult.success("已取消放弃草稿。")
	return try_close_panel()


# 关闭按钮复用键盘关闭事务。
# 形参：无。
func _on_close_button_pressed() -> void:
	try_close_panel()


# View 内部切换被脏草稿阻止时显示同一个放弃确认。
# 形参：无。
func _on_view_discard_confirmation_requested() -> void:
	_close_pending = false
	if not _discard_dialog.visible:
		_discard_dialog.popup_centered()


# 确认放弃后关闭面板或执行 View 的待定切换。
# 形参：无。
func _on_discard_confirmed() -> void:
	if _close_pending:
		_force_close()
	else:
		_task_board_view.confirm_discard_action()
	_close_pending = false


# 取消放弃确认时保持面板、草稿和玩家冻结。
# 形参：无。
func _on_discard_cancelled() -> void:
	if not _close_pending:
		_task_board_view.cancel_discard_action()
	_close_pending = false


# 玩家退出树时强制清理面板，不再尝试恢复无效玩家。
# 形参：无。
func _on_player_tree_exiting() -> void:
	_force_close(false)


# 布告栏退出树时丢弃本地草稿并恢复仍有效的玩家。
# 形参：无。
func _on_task_board_tree_exiting() -> void:
	_force_close(true)


# 完整清理 View、世界引用和移动状态后提交 TASK_BOARD 关闭。
# restore_movement：目标退出时恢复玩家；玩家自身退出时传 false。
func _force_close(restore_movement: bool = true) -> SystemResult:
	if not visible and UiStateService.active_modal != UiStateService.ModalUi.TASK_BOARD:
		return SystemResult.success("任务布告栏已经关闭。")
	_disconnect_world_targets()
	_discard_dialog.hide()
	_task_board_view.discard_draft()
	_task_board_view.teardown()
	hide()
	if restore_movement and is_instance_valid(_player):
		_player.set_movement_enabled(_movement_was_enabled)
	_player = null
	_task_board_comp = null
	_close_pending = false
	if UiStateService.active_modal == UiStateService.ModalUi.TASK_BOARD:
		var result := UiStateService.commit_close(UiStateService.ModalUi.TASK_BOARD)
		assert(result.succeeded, "TaskBoardPanelCtrl：清理后提交关闭失败。")
	return SystemResult.success("任务布告栏已关闭。")


# 断开仍有效的玩家和世界目标退出回调。
# 形参：无。
func _disconnect_world_targets() -> void:
	if is_instance_valid(_player) and _player.tree_exiting.is_connected(_on_player_tree_exiting):
		_player.tree_exiting.disconnect(_on_player_tree_exiting)
	if is_instance_valid(_task_board_comp) and _task_board_comp.tree_exiting.is_connected(_on_task_board_tree_exiting):
		_task_board_comp.tree_exiting.disconnect(_on_task_board_tree_exiting)
