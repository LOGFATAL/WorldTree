extends Node

# 玩家面板正常打开、物品会话和设施失效恢复模式集成测试。
@onready var _player: PlayerCtrl = $Player
@onready var _player_container: ItemContainerComp = $Player/Inventory
@onready var _panel: PlayerPanelCtrl = $PlayerPanel
@onready var _player_view: ItemContainerView = (
	$PlayerPanel/Center/WindowPanel/PanelMargin/RootVBox/PlayerCenter/PlayerInventoryView
)
@onready var _item_ui_session: ItemUiSessionCtrl = $ItemUiSession
@onready var _cursor_container: ItemContainerComp = $ItemUiSession/CursorContainer
@onready var _recovery_container: ItemContainerComp = $RecoveryContainer
@onready var _recovery_view: ItemContainerView = $RecoveryView
@onready var _facility_player_view: ItemContainerView = $FacilityPlayerView
@onready var _target: Node = $Target
@onready var _action_target: Node = $ActionTarget


func _ready() -> void:
	_reset_ui_state()

	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在玩家面板测试前完成加载。"):
		return
	if not _test_normal_open_and_close():
		return
	if not _test_recovery_mode():
		return

	print("[WorldTreeTest] player panel ctrl passed")
	get_tree().quit(0)


func _test_normal_open_and_close() -> bool:
	var previous_process_mode := _player.process_mode
	var opened := UiStateService.open_player_panel(_player)
	if not _expect(opened.succeeded, "NONE 状态应该能够打开玩家面板。"):
		return false
	if not _expect(
		_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL,
		"打开请求后玩家面板和模态状态都应处于 PLAYER_PANEL。"
	):
		return false
	if not _expect(
		_item_ui_session.is_active() and _player.process_mode == Node.PROCESS_MODE_DISABLED,
		"玩家面板打开后应启动物品会话并冻结玩家。"
	):
		return false
	var slots_grid := _player_view.get_node("SlotsPanel/SlotsMargin/SlotsScroll/SlotsGrid")
	if not _expect(slots_grid.get_child_count() == 12, "玩家面板应显示真实玩家背包的 12 个槽位。"):
		return false

	if not _expect(_player_container.try_add_item(1000, 40), "快捷转移测试应能够加入一组污水。"):
		return false
	var no_quick_target := _item_ui_session.try_left_click(_player_container, 0, true, false)
	if not _expect(
		not no_quick_target.succeeded and _player_container.get_amount(1000) == 40,
		"玩家面板没有快捷目标时 Ctrl 点击不能移动物品。"
	):
		return false

	var close_button := _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/Header/CloseButton") as Button
	close_button.pressed.emit()
	if not _expect(
		not _panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE,
		"关闭按钮应关闭玩家面板并清理模态状态。"
	):
		return false
	if not _expect(
		not _item_ui_session.is_active() and _player.process_mode == previous_process_mode,
		"玩家面板关闭后应结束物品会话并恢复玩家。"
	):
		return false
	return _expect(_player_container.try_remove_item(1000, 40), "正常打开测试结束后应能够清理玩家物品。")


func _test_recovery_mode() -> bool:
	_recovery_view.bind_container(_recovery_container)
	_facility_player_view.bind_container(_player_container)
	if not _expect(_recovery_container.try_add_item(1000, 40), "恢复模式测试应能够向设施来源容器加入污水。"):
		return false
	var source := FacilityComp.new()
	source.facility_id = 1001
	source.instance_id = &"recovery_test"

	var ctx := InteractionCtx.new(
		_player,
		_target,
		_action_target,
		source,
		source.get_interaction_object_kind(),
		source.get_interaction_object_id(),
		source.get_interaction_instance_id(),
		&"main",
		GlobalConfig.InteractCmd.PRIMARY
	)
	if not _expect(UiStateService.open_facility_panel(ctx).succeeded, "恢复模式测试应先进入设施面板状态。"):
		return false

	var bindings: Array[ItemContainerBinding] = [
		ItemContainerBinding.new(_facility_player_view, _player_container, true, true, false),
		ItemContainerBinding.new(_recovery_view, _recovery_container, true, true, false),
	]
	var begun := _item_ui_session.begin_session(_player, bindings)
	if not _expect(begun.succeeded, "恢复模式测试应先建立设施物品会话：%s" % begun.message):
		return false
	if not _expect(_item_ui_session.try_primary_click(_recovery_container, 0).succeeded, "设施来源物品应能够拿到鼠标。"):
		return false

	var recovered := UiStateService.recover_facility_to_player_panel()
	if not _expect(recovered.succeeded and _panel.visible, "设施失效后应切换到玩家面板恢复模式。"):
		return false
	if not _expect(
		UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL and _item_ui_session.is_active(),
		"恢复模式应保留现有物品会话并切换模态状态。"
	):
		return false
	if not _expect(
		_cursor_container.get_amount(1000) == 40 and _player.process_mode == Node.PROCESS_MODE_DISABLED,
		"恢复模式必须保留鼠标物品和玩家冻结状态。"
	):
		return false

	var closed := _panel.try_close_panel()
	if not _expect(closed.succeeded, "来源容器仍有效时恢复模式应能归还物品并关闭。"):
		return false
	if not _expect(
		_recovery_container.get_amount(1000) == 40 and _cursor_container.get_total_amount() == 0,
		"关闭恢复模式应优先把鼠标物品归还原来源。"
	):
		return false
	if not _expect(
		UiStateService.active_modal == UiStateService.ModalUi.NONE and not _item_ui_session.is_active(),
		"恢复模式关闭后应清理模态状态和物品会话。"
	):
		return false

	_recovery_view.unbind_container()
	_facility_player_view.unbind_container()
	return _expect(_recovery_container.try_remove_item(1000, 40), "恢复模式测试结束后应能够清理来源物品。")


func _reset_ui_state() -> void:
	if not UiStateService.is_modal_open():
		return
	var result := UiStateService.commit_close(UiStateService.active_modal)
	assert(result.succeeded, "PlayerPanelCtrlTest：测试初始化时清理模态状态失败。")


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
