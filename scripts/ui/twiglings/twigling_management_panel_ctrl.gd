extends Control
class_name TwiglingManagementPanelCtrl

# 小人统一管理外壳：负责模态、页签、来源生命周期和玩家冻结。

@export var task_ctrl: TwiglingTaskCtrl = null
@export var roster_ctrl: TwiglingRosterCtrl = null
@export var region_host_ctrl: RegionHostCtrl = null
@export var craft_work_ctrl: TwiglingCraftWorkCtrl = null

@onready var _close_button: Button = %CloseButton
@onready var _tabs: TabBar = %ManagementTabs
@onready var _task_host: Control = %TaskHost
@onready var _twigling_host: Control = %TwiglingHost
@onready var _task_board_view: TaskBoardView = %TaskBoardView
@onready var _management_view: TwiglingManagementView = %TwiglingManagementView
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _discard_dialog: ConfirmationDialog = %DiscardDialog

var _player: PlayerCtrl = null
var _source: Node = null
var _movement_was_enabled := true
var _active_tab := 0
var _pending_tab := -1
var _pending_close := false


func _ready() -> void:
	assert(is_instance_valid(task_ctrl), "TwiglingManagementPanelCtrl：缺少 TwiglingTaskCtrl。")
	assert(is_instance_valid(roster_ctrl), "TwiglingManagementPanelCtrl：缺少 TwiglingRosterCtrl。")
	assert(is_instance_valid(region_host_ctrl), "TwiglingManagementPanelCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(craft_work_ctrl), "TwiglingManagementPanelCtrl：缺少 TwiglingCraftWorkCtrl。")
	_close_button.pressed.connect(try_close_panel)
	_tabs.tab_changed.connect(_on_tab_changed)
	_discard_dialog.confirmed.connect(_on_discard_confirmed)
	_discard_dialog.canceled.connect(_on_discard_cancelled)
	_management_view.request_view_requested.connect(_on_request_view_requested)
	UiStateService.twigling_management_open_requested.connect(_on_open_requested)
	hide()


func _on_open_requested(player: PlayerCtrl, source: Node, initial_tab: StringName) -> void:
	assert(is_instance_valid(player), "TwiglingManagementPanelCtrl：打开玩家无效。")
	assert(is_instance_valid(source), "TwiglingManagementPanelCtrl：打开来源无效。")
	assert(_player == null and _source == null, "TwiglingManagementPanelCtrl：旧面板会话没有清理。")
	_player = player
	_source = source
	_movement_was_enabled = player.is_movement_enabled()
	player.set_movement_enabled(false)
	player.tree_exiting.connect(_on_player_tree_exiting, CONNECT_ONE_SHOT)
	source.tree_exiting.connect(_on_source_tree_exiting, CONNECT_ONE_SHOT)
	_task_board_view.setup(task_ctrl)
	_management_view.setup(task_ctrl, roster_ctrl, region_host_ctrl, craft_work_ctrl)
	_tabs.current_tab = 0 if initial_tab == &"tasks" else 1
	_active_tab = _tabs.current_tab
	_pending_tab = -1
	_pending_close = false
	_feedback_label.text = ""
	_apply_tab(_tabs.current_tab)
	show()


func try_close_panel() -> SystemResult:
	if not visible:
		return SystemResult.success("小人管理已经关闭。")
	if _discard_dialog.visible:
		return SystemResult.success("正在确认是否放弃草稿。")
	if _task_board_view.has_dirty_draft():
		_pending_close = true
		_discard_dialog.popup_centered()
		return SystemResult.success("等待确认是否放弃草稿。")
	return _force_close()


func try_cancel_or_close_panel() -> SystemResult:
	if _discard_dialog.visible:
		_discard_dialog.hide()
		_on_discard_cancelled()
		return SystemResult.success("已取消放弃草稿。")
	return try_close_panel()


func _on_tab_changed(tab: int) -> void:
	if tab == _active_tab:
		return
	if _active_tab == 0 and _task_board_view.has_dirty_draft():
		_pending_tab = tab
		_pending_close = false
		_tabs.current_tab = _active_tab
		_discard_dialog.popup_centered()
		return
	_active_tab = tab
	_apply_tab(tab)


func _apply_tab(tab: int) -> void:
	_task_host.visible = tab == 0
	_twigling_host.visible = tab == 1


func _on_discard_confirmed() -> void:
	_task_board_view.discard_draft()
	_discard_dialog.hide()
	if _pending_close:
		_pending_close = false
		_force_close()
		return
	if _pending_tab >= 0:
		_tabs.current_tab = _pending_tab
		_active_tab = _pending_tab
		_apply_tab(_pending_tab)
		_pending_tab = -1


func _on_discard_cancelled() -> void:
	_discard_dialog.hide()
	_pending_tab = -1
	_pending_close = false
	_tabs.current_tab = _active_tab
	_apply_tab(_active_tab)


func _on_request_view_requested(request_id: StringName) -> void:
	if _task_board_view.select_request(request_id):
		_tabs.current_tab = 0
		_apply_tab(0)
		_feedback_label.text = "已定位到对应任务。"
	else:
		_feedback_label.text = "任务已经结束。"


func _on_player_tree_exiting() -> void:
	_force_close(false)


func _on_source_tree_exiting() -> void:
	_force_close(true)


func _force_close(restore_movement: bool = true) -> SystemResult:
	if not visible and UiStateService.active_modal != UiStateService.ModalUi.TWIGLING_MANAGEMENT:
		return SystemResult.success("小人管理已经关闭。")
	_disconnect_targets()
	_discard_dialog.hide()
	_task_board_view.discard_draft()
	_task_board_view.teardown()
	_management_view.teardown()
	hide()
	if restore_movement and is_instance_valid(_player):
		_player.set_movement_enabled(_movement_was_enabled)
	_player = null
	_source = null
	_active_tab = 0
	_pending_tab = -1
	_pending_close = false
	if UiStateService.active_modal == UiStateService.ModalUi.TWIGLING_MANAGEMENT:
		var result := UiStateService.commit_close(UiStateService.ModalUi.TWIGLING_MANAGEMENT)
		assert(result.succeeded, "TwiglingManagementPanelCtrl：提交关闭失败。")
	return SystemResult.success("小人管理已经关闭。")


func _disconnect_targets() -> void:
	if is_instance_valid(_player) and _player.tree_exiting.is_connected(_on_player_tree_exiting):
		_player.tree_exiting.disconnect(_on_player_tree_exiting)
	if is_instance_valid(_source) and _source.tree_exiting.is_connected(_on_source_tree_exiting):
		_source.tree_exiting.disconnect(_on_source_tree_exiting)
