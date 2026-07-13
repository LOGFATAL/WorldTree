extends Node

# 设施加工面板打开、鼠标持物、快捷转移、完整交换与安全关闭集成测试。

# 测试使用的真实净水器场景。
@onready var _purifier: Node2D = $SimplePurifier

# 测试使用的真实玩家场景。
@onready var _player: PlayerController = $Player

# 测试使用的设施加工面板控制器。
@onready var _panel: ProcessingPanelController = $ProcessingPanel

# 玩家场景中的真实背包容器。
@onready var _player_inventory: ItemContainerComp = $Player/Inventory

# 净水器场景中的真实输入容器。
@onready var _input_container: ItemContainerComp = $SimplePurifier/InputContainer

# 净水器场景中的真实输出容器。
@onready var _output_container: ItemContainerComp = $SimplePurifier/OutputContainer

# 净水器场景中的主交互组件。
@onready var _interactable: InteractableComp = $SimplePurifier/MainInteractable

# 面板中真实保存鼠标持有物品的单槽容器。
@onready var _cursor_container: ItemContainerComp = $ProcessingPanel/CursorContainer


# 依次执行设施面板完整交互链路的全部验收场景。
# 形参：无。
func _ready() -> void:
	UiStateService.close_facility_panel()

	if not _test_open_duplicate_guard_and_close_button():
		return
	if not _test_cursor_pickup_return_and_shortcuts():
		return
	if not _test_complete_cross_container_swap():
		return
	if not await _test_target_exit_cleanup():
		return

	print("[WorldTreeTest] FLOW-05 processing panel controller passed")
	get_tree().quit(0)


# 验证打开面板、拒绝重复打开、冻结玩家以及关闭按钮恢复状态。
# 形参：无。
func _test_open_duplicate_guard_and_close_button() -> bool:
	var previous_process_mode := _player.process_mode
	var opened := _interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(opened.succeeded, "净水器 PRIMARY 交互应该打开设施面板。"):
		return false
	if not _expect(_panel.visible and UiStateService.is_facility_panel_open(), "打开请求后设施面板与 UI 状态服务都应该处于打开状态。"):
		return false
	if not _expect(_player.process_mode == Node.PROCESS_MODE_DISABLED, "设施面板打开期间应该禁用玩家移动和交互处理。"):
		return false

	var active_context := UiStateService.active_context
	var duplicate := _interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(not duplicate.succeeded, "已有设施面板打开时应该拒绝第二次打开请求。"):
		return false
	if not _expect(UiStateService.active_context == active_context, "重复打开失败后不能覆盖原活动上下文。"):
		return false

	var close_button := _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/FacilityHeader/CloseButton") as Button
	if not _expect(close_button != null, "设施加工视图应该提供关闭按钮。"):
		return false
	close_button.pressed.emit()

	if not _expect(not _panel.visible and not UiStateService.is_facility_panel_open(), "点击关闭按钮后应该关闭面板并清理 UI 状态。"):
		return false
	return _expect(_player.process_mode == previous_process_mode, "关闭设施面板后应该恢复玩家原本的进程模式。")


# 验证鼠标真实拿取、右键归还、Ctrl 转移和 Shift+Ctrl 批量转移。
# 形参：无。
func _test_cursor_pickup_return_and_shortcuts() -> bool:
	if not _expect(_player_inventory.try_add_item(1000, 40), "玩家背包应该能够加入一组污水。"):
		return false
	if not _expect(_open_panel(), "鼠标和快捷转移测试应该能够打开设施面板。"):
		return false

	var picked := _panel.try_left_click(ProcessingPanelController.ContainerRole.PLAYER, _player_inventory, 0, false, false)
	if not _expect(picked.succeeded, "左键点击玩家槽应该把整组物品真实拿到鼠标上。"):
		return false
	if not _expect(_player_inventory.get_stack(0) == null and _cursor_container.get_amount(1000) == 40, "拿取后来源槽应为空且鼠标容器应持有 40 份污水。"):
		return false

	var returned := _panel.try_return_cursor_item()
	if not _expect(returned.succeeded and _cursor_container.get_total_amount() == 0, "右键归还应该清空鼠标容器。"):
		return false
	if not _expect(_player_inventory.get_amount(1000) == 40, "归还后玩家背包应重新持有原物品。"):
		return false

	if not _expect(_player_inventory.try_add_item(1000, 40), "玩家背包应该能够再加入一组污水。"):
		return false
	var batch_transfer := _panel.try_left_click(ProcessingPanelController.ContainerRole.PLAYER, _player_inventory, 0, true, true)
	if not _expect(batch_transfer.succeeded, "Shift+Ctrl 应该尝试转移玩家背包中的全部同类物品。"):
		return false
	if not _expect(_input_container.get_amount(1000) == 50 and _player_inventory.get_amount(1000) == 30, "净水器输入槽容量为 50，批量转移后玩家应保留 30 份污水。"):
		return false

	var quick_return := _panel.try_left_click(ProcessingPanelController.ContainerRole.INPUT, _input_container, 0, true, false)
	if not _expect(quick_return.succeeded, "Ctrl 点击设施输入槽应该把当前物品堆快速转回玩家背包。"):
		return false
	if not _expect(_input_container.get_amount(1000) == 0 and _player_inventory.get_amount(1000) == 80, "快速取回后全部污水都应回到玩家背包。"):
		return false

	var closed := _panel.try_close_panel()
	if not _expect(closed.succeeded, "鼠标为空时设施面板应该能够安全关闭。"):
		return false
	return _expect(_player_inventory.try_remove_item(1000, 80), "快捷转移测试结束后应该能够清理测试物品。")


# 验证不同容器的不同物品只有在双方完整容纳时才能交换。
# 形参：无。
func _test_complete_cross_container_swap() -> bool:
	var test_input := _make_exchange_container()
	var test_output := _make_default_container(1)
	_panel.bind_containers(_player_inventory, test_input, test_output)

	if not _expect(_player_inventory.try_add_item(1000, 40) and test_input.try_add_item(1003, 999), "超量交换测试物品初始化失败。"):
		return false
	var picked := _panel.try_primary_click(ProcessingPanelController.ContainerRole.PLAYER, _player_inventory, 0)
	if not _expect(picked.succeeded, "超量交换测试应该先把玩家污水拿到鼠标上。"):
		return false

	var rejected := _panel.try_primary_click(ProcessingPanelController.ContainerRole.INPUT, test_input, 0)
	if not _expect(not rejected.succeeded, "目标槽的 999 个生命芽无法完整进入玩家来源槽，交换必须被拒绝。"):
		return false
	if not _expect(_cursor_container.get_amount(1000) == 40 and test_input.get_amount(1003) == 999 and _player_inventory.get_stack(0) == null, "交换失败后鼠标、目标槽和来源槽状态都必须保持不变。"):
		return false
	if not _expect(_panel.try_return_cursor_item().succeeded, "交换失败后鼠标物品应该能够归还玩家来源槽。"):
		return false

	if not _expect(_player_inventory.try_remove_item(1000, 40) and test_input.try_remove_item(1003, 999), "超量交换测试物品清理失败。"):
		return false
	if not _expect(_player_inventory.try_add_item(1000, 40) and test_input.try_add_item(1003, 40), "完整交换测试物品初始化失败。"):
		return false
	if not _expect(_panel.try_primary_click(ProcessingPanelController.ContainerRole.PLAYER, _player_inventory, 0).succeeded, "完整交换测试应该先拿起玩家污水。"):
		return false

	var swapped := _panel.try_primary_click(ProcessingPanelController.ContainerRole.INPUT, test_input, 0)
	if not _expect(swapped.succeeded, "双方都能完整容纳 40 个物品时应该允许跨容器交换。"):
		return false
	if not _expect(_cursor_container.get_total_amount() == 0, "完整交换完成后鼠标容器应该清空。"):
		return false
	if not _expect(_player_inventory.get_amount(1003) == 40 and test_input.get_amount(1000) == 40, "完整交换后双方槽位应该持有对方原物品。"):
		return false

	_panel.unbind_containers()
	return true


# 验证设施退出场景时归还鼠标物品、关闭面板并恢复玩家状态。
# 形参：无。
func _test_target_exit_cleanup() -> bool:
	if not _expect(_player_inventory.try_remove_item(1003, 40), "设施退出测试前应该清理交换得到的生命芽。"):
		return false
	if not _expect(_player_inventory.try_add_item(1000, 40), "设施退出测试应该能够加入一组污水。"):
		return false

	var previous_process_mode := Node.PROCESS_MODE_ALWAYS
	_player.process_mode = previous_process_mode
	if not _expect(_open_panel(), "设施退出测试应该能够重新打开面板。"):
		return false
	if not _expect(_panel.try_primary_click(ProcessingPanelController.ContainerRole.PLAYER, _player_inventory, 0).succeeded, "设施退出前应该能够把玩家物品拿到鼠标上。"):
		return false

	_purifier.queue_free()
	await get_tree().process_frame

	if not _expect(_cursor_container.get_total_amount() == 0 and _player_inventory.get_amount(1000) == 40, "设施退出时应该把鼠标物品归还玩家背包。"):
		return false
	if not _expect(not _panel.visible and not UiStateService.is_facility_panel_open(), "设施退出后应该关闭面板并清理 UI 状态。"):
		return false
	return _expect(_player.process_mode == previous_process_mode, "设施退出关闭面板后应该恢复玩家进程模式。")


# 通过真实 PRIMARY 交互打开当前净水器面板。
# 形参：无。
func _open_panel() -> bool:
	var result := _interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	return result.succeeded and _panel.visible and UiStateService.is_facility_panel_open()


# 创建允许污水和生命芽、单槽容量为 999 的交换测试容器。
# 形参：无。
func _make_exchange_container() -> ItemContainerComp:
	var slot_info := GlobalConfig.StorageSlotInfo.new({
		"slot_id": 0,
		"max_stack": 999,
		"item_ids": [1000, 1003],
		"item_types": [],
	})
	var slot_infos: Array[GlobalConfig.StorageSlotInfo] = [slot_info]
	var container := ItemContainerComp.new()
	container.setup_configured_slots(slot_infos)
	add_child(container)
	return container


# 创建具有指定普通槽位数量的测试容器。
# slot_count：测试容器需要创建的槽位数量。
func _make_default_container(slot_count: int) -> ItemContainerComp:
	var container := ItemContainerComp.new()
	container.setup_default_slots(slot_count)
	add_child(container)
	return container


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
