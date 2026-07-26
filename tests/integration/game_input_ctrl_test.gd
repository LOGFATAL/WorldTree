extends Node

# 全局输入操作矩阵、事件单分支和 held-interact 屏蔽集成测试。
@onready var _player: PlayerCtrl = $Player
@onready var _player_container: ItemContainerComp = $Player/Inventory
@onready var _interactor: PlayerInteractor = $Player/InteractionDetector
@onready var _interactable: Area2D = $SimplePurifier/MainInteractable
@onready var _player_panel: PlayerPanelCtrl = $PlayerPanel
@onready var _facility_panel: FacilityPanelCtrl = $FacilityPanel
@onready var _item_ui_session: ItemUiSessionCtrl = $ItemUiSession
@onready var _input_ctrl: GameInputCtrl = $GameInputCtrl
@onready var _twigling_management_panel: TwiglingManagementPanelCtrl = $TwiglingManagementPanel

var _interaction_request_count := 0


func _ready() -> void:
	_reset_ui_state()
	_interactor.connect(&"interaction_requested", _on_interaction_requested)
	_interactor._on_area_entered(_interactable)

	if not await _test_player_panel_actions():
		return
	if not await _test_close_failure_feedback():
		return
	if not await _test_facility_actions():
		return
	if not await _test_management_actions():
		return
	if not await _test_held_interact_suppression():
		return

	print("[WorldTreeTest] game input ctrl passed")
	get_tree().quit(0)


func _test_player_panel_actions() -> bool:
	await _send_action(&"player_panel_toggle")
	if not _expect(
		_player_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL,
		"世界状态按 B 应打开玩家面板。"
	):
		return false

	await _send_action(&"interact")
	if not _expect(_player_panel.visible and _interaction_request_count == 0, "玩家面板中的 E 应被消费且不关闭面板或执行世界交互。"):
		return false

	var echo_event := InputEventKey.new()
	echo_event.physical_keycode = KEY_B
	echo_event.pressed = true
	echo_event.echo = true
	_input_ctrl._unhandled_input(echo_event)
	if not _expect(_player_panel.visible, "按键 echo 不得重复切换玩家面板。"):
		return false

	await _send_action(&"player_panel_toggle")
	if not _expect(
		not _player_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE,
		"玩家面板中的 B 应安全关闭面板。"
	):
		return false

	await _send_action(&"player_panel_toggle")
	await _send_action(&"ui_cancel")
	return _expect(
		not _player_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE,
		"玩家面板中的 Esc 应安全关闭面板。"
	)


func _test_close_failure_feedback() -> bool:
	if not _expect(_player_container.try_add_item(1000, 480), "关闭失败测试应填满玩家背包。"):
		return false
	await _send_action(&"player_panel_toggle")
	if not _expect(_item_ui_session.try_primary_click(_player_container, 0).succeeded, "关闭失败测试应先把一组污水拿到鼠标。"):
		return false
	if not _expect(_player_container.try_add_item(1003, 1), "关闭失败测试应占用鼠标物品的原来源槽。"):
		return false

	await _send_action(&"player_panel_toggle")
	var feedback_label := _player_panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/FeedbackLabel") as Label
	if not _expect(
		_player_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL,
		"鼠标物品无法归还时 B 不得关闭玩家面板。"
	):
		return false
	if not _expect(not feedback_label.text.is_empty(), "键盘关闭失败时玩家面板应显示反馈。"):
		return false

	if not _expect(_player_container.try_remove_item(1003, 1), "关闭失败测试应能够释放原来源槽。"):
		return false
	if not _expect(_item_ui_session.try_cancel_cursor_item().succeeded, "释放空间后鼠标物品应能归还。"):
		return false
	await _send_action(&"player_panel_toggle")
	return _expect(_player_container.try_remove_item(1000, 480), "关闭失败测试结束后应能够清理玩家物品。")


func _test_facility_actions() -> bool:
	_interactor._on_area_entered(_interactable)
	await _send_action(&"interact")
	if not _expect(
		_facility_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.FACILITY,
		"世界状态按 E 应只执行一次交互并打开设施面板。"
	):
		return false
	if not _expect(_interaction_request_count == 1, "一次 E 事件只能发出一次世界交互请求。"):
		return false

	await _send_action(&"player_panel_toggle")
	if not _expect(_facility_panel.visible and not _player_panel.visible, "设施面板中的 B 应被消费且不切换面板。"):
		return false

	await _send_action(&"interact")
	if not _expect(
		not _facility_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE,
		"设施面板中的 E 应安全关闭设施面板。"
	):
		return false
	return _expect(_interaction_request_count == 1, "关闭设施面板的 E 不得穿透成第二次世界交互。")


func _test_held_interact_suppression() -> bool:
	Input.action_press(&"interact")
	if not _expect(_input_ctrl.is_world_interact_held(), "世界状态按住 E 时 held 查询应返回 true。"):
		return false

	if not _expect(UiStateService.open_player_panel(_player).succeeded, "held 测试应能够打开玩家面板。"):
		return false
	if not _expect(not _input_ctrl.is_world_interact_held(), "模态面板打开时 held 查询应返回 false。"):
		return false
	if not _expect(_player_panel.try_close_panel().succeeded, "held 测试应能够关闭玩家面板。"):
		return false
	if not _expect(not _input_ctrl.is_world_interact_held(), "E 仍按住时关闭面板必须保持屏蔽。"):
		return false

	Input.action_release(&"interact")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_press(&"interact")
	if not _expect(_input_ctrl.is_world_interact_held(), "真正松开再按下 E 后 held 查询应恢复。"):
		return false
	Input.action_release(&"interact")
	await get_tree().process_frame
	await get_tree().process_frame
	return true


func _test_management_actions() -> bool:
	var source := FacilityComp.new()
	source.facility_id = 11003
	source.instance_id = &"facility_11003_test"
	var board := TaskBoardComp.new()
	board.facility_comp = source
	var ctx := InteractionCtx.new(
		_player, board, board, source, 11003, source.instance_id, &"main", GlobalConfig.InteractCmd.PRIMARY
	)
	if not _expect(UiStateService.open_twigling_management(_player, board, &"tasks").succeeded, "世界状态应该能够打开小人管理模态。"):
		return false
	await _send_action(&"player_panel_toggle")
	if not _expect(UiStateService.active_modal == UiStateService.ModalUi.TWIGLING_MANAGEMENT, "任务布告栏中的 B 应被消费且无动作。"):
		return false
	await _send_action(&"interact")
	return _expect(
		UiStateService.active_modal == UiStateService.ModalUi.NONE and _twigling_management_panel.close_count == 1,
		"任务布告栏中的 E 应路由到唯一面板关闭命令。"
	)


func _send_action(action: StringName) -> void:
	var pressed_event := InputEventAction.new()
	pressed_event.action = action
	pressed_event.pressed = true
	Input.parse_input_event(pressed_event)
	await get_tree().process_frame

	var released_event := InputEventAction.new()
	released_event.action = action
	released_event.pressed = false
	Input.parse_input_event(released_event)
	await get_tree().process_frame
	await get_tree().process_frame


func _on_interaction_requested(_interactable: Area2D) -> void:
	_interaction_request_count += 1


func _reset_ui_state() -> void:
	Input.action_release(&"interact")
	if not UiStateService.is_modal_open():
		return
	var result := UiStateService.commit_close(UiStateService.active_modal)
	assert(result.succeeded, "GameInputCtrlTest：测试初始化时清理模态状态失败。")


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
