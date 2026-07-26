extends Node

# 通用设施面板动态详情、容器权限、物品事务与生命周期集成测试。

# 测试使用的真实净水器场景。
@onready var _purifier: Node2D = $SimplePurifier

# 测试设施失效恢复模式的第二个真实净水器场景。
@onready var _recovery_purifier: Node2D = $RecoveryPurifier

# 测试设施来源物品安全归还的第三个真实净水器场景。
@onready var _return_purifier: Node2D = $ReturnPurifier

# 测试使用的真实玩家场景。
@onready var _player: PlayerCtrl = $Player

# 测试使用的通用设施面板。
@onready var _panel: FacilityPanelCtrl = $FacilityPanel

# 设施失效且鼠标物品无法归还时使用的玩家恢复面板。
@onready var _player_panel: PlayerPanelCtrl = $PlayerPanel

# 测试使用的公共物品 UI 会话。
@onready var _item_ui_session: ItemUiSessionCtrl = $ItemUiSession

# 玩家场景中的真实背包容器。
@onready var _player_inventory: ItemContainerComp = $Player/Inventory

# 净水器场景中的真实输入容器。
@onready var _input_container: ItemContainerComp = $SimplePurifier/InputContainer

# 恢复模式净水器的真实输入容器。
@onready var _recovery_input_container: ItemContainerComp = $RecoveryPurifier/InputContainer

# 安全归还净水器的真实输入容器。
@onready var _return_input_container: ItemContainerComp = $ReturnPurifier/InputContainer

# 净水器场景中的真实输出容器。
@onready var _output_container: ItemContainerComp = $SimplePurifier/OutputContainer

# 净水器场景中的真实加工组件。
@onready var _processing_comp: ProcessingComp = $SimplePurifier/ProcessingComp

# 第二台净水器的加工组件，用于验证首选配方实例隔离。
@onready var _recovery_processing_comp: ProcessingComp = $RecoveryPurifier/ProcessingComp

# 净水器场景中的主交互组件。
@onready var _interactable: InteractableComp = $SimplePurifier/MainInteractable

# 恢复模式净水器的主交互组件。
@onready var _recovery_interactable: InteractableComp = $RecoveryPurifier/MainInteractable

# 安全归还净水器的主交互组件。
@onready var _return_interactable: InteractableComp = $ReturnPurifier/MainInteractable

# 公共会话中真实保存鼠标物品的单槽容器。
@onready var _cursor_container: ItemContainerComp = $ItemUiSession/CursorContainer


# 依次执行通用设施面板的全部验收场景。
# 形参：无。
func _ready() -> void:
	_reset_ui_state()

	if not _test_open_dynamic_detail_and_close():
		return
	if not _test_cursor_return_and_shortcuts():
		return
	if not _test_preferred_recipe_memory():
		return
	if not _test_processing_view_start():
		return
	if not _test_output_block_highlight():
		return
	if not _test_output_put_permission():
		return
	if not _test_container_role_directions():
		return
	if not _test_complete_cross_container_swap():
		return
	if not await _test_facility_origin_target_exit_cleanup():
		return
	if not await _test_target_exit_recovery():
		return
	if not await _test_target_exit_cleanup():
		return

	print("[WorldTreeTest] facility panel ctrl passed")
	get_tree().quit(0)


# 验证真实 OPEN、动态 ProcessingView、重复打开保护和玩家状态恢复。
# 形参：无。
func _test_open_dynamic_detail_and_close() -> bool:
	var previous_process_mode := _player.process_mode
	var opened := _interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(opened.succeeded, "净水器 PRIMARY 交互应该打开通用设施面板。"):
		return false
	if not _expect(
		_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.FACILITY,
		"打开请求后面板和 UI 状态服务都应该处于设施状态。"
	):
		return false
	if not _expect(_player.process_mode == Node.PROCESS_MODE_DISABLED, "面板打开期间应该禁用玩家处理。"):
		return false

	var detail_host := _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	if not _expect(detail_host.get_child_count() == 1, "DetailHost 应该只加载一个详情视图。"):
		return false
	if not _expect(detail_host.get_child(0) is ProcessingView, "净水器应该动态加载 ProcessingView。"):
		return false
	var header := "Center/WindowPanel/PanelMargin/RootVBox/Header"
	var title := _panel.get_node(header + "/IdentityColumn/FacilityTitle") as Label
	var status := _panel.get_node(header + "/IdentityColumn/FacilityStatusLabel") as Label
	var level := _panel.get_node(header + "/LevelLabel") as Label
	if not _expect(title.text == "净水器" and level.text == "Lv.1", "设施面板头部应显示正式名称和等级。"):
		return false
	if not _expect(status.text == "未选择配方", "设施面板头部应显示设施级统一摘要。"):
		return false

	var active_context := UiStateService.active_context
	var duplicate := _interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(not duplicate.succeeded, "已有面板打开时应该拒绝第二次打开。"):
		return false
	if not _expect(UiStateService.active_context == active_context, "重复打开失败后不能覆盖活动上下文。"):
		return false

	var close_button := _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/Header/CloseButton") as Button
	close_button.pressed.emit()
	if not _expect(not _panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE, "公共关闭按钮应该关闭面板。"):
		return false
	return _expect(_player.process_mode == previous_process_mode, "关闭面板后应该恢复玩家原进程模式。")


# 验证真实鼠标拿取、归还、Ctrl 转移和 Shift+Ctrl 批量投入。
# 形参：无。
func _test_cursor_return_and_shortcuts() -> bool:
	if not _expect(_player_inventory.try_add_item(1000, 40), "玩家背包应该能够加入第一组污水。"):
		return false
	if not _expect(_open_panel(), "鼠标与快捷转移测试应该能够打开面板。"):
		return false

	var picked := _item_ui_session.try_left_click(_player_inventory, 0, false, false)
	if not _expect(picked.succeeded, "普通左键应该把整组物品真实拿到鼠标。"):
		return false
	if not _expect(
		_player_inventory.get_stack(0) == null and _cursor_container.get_amount(1000) == 40,
		"拿取后来源槽应为空且鼠标持有 40 份污水。"
	):
		return false
	if not _expect(_item_ui_session.try_cancel_cursor_item().succeeded, "右键语义应该能够归还鼠标物品。"):
		return false

	if not _expect(_player_inventory.try_add_item(1000, 40), "玩家背包应该能够加入第二组污水。"):
		return false
	var batch_transfer := _item_ui_session.try_left_click(_player_inventory, 0, true, true)
	if not _expect(batch_transfer.succeeded, "Shift+Ctrl 应该尝试投入全部同类物品。"):
		return false
	if not _expect(
		_input_container.get_amount(1000) == 50 and _player_inventory.get_amount(1000) == 30,
		"输入仓装满 50 后玩家应保留 30 份污水。"
	):
		return false

	var quick_return := _item_ui_session.try_left_click(_input_container, 0, true, false)
	if not _expect(quick_return.succeeded, "Ctrl 点击设施输入仓应该把当前物品堆转回背包。"):
		return false
	if not _expect(
		_input_container.get_amount(1000) == 0 and _player_inventory.get_amount(1000) == 80,
		"快捷取回后玩家应持有全部 80 份污水。"
	):
		return false

	if not _expect(_panel.try_close_panel().succeeded, "鼠标为空时应该能够安全关闭面板。"):
		return false
	return _expect(_player_inventory.try_remove_item(1000, 80), "快捷转移测试结束后应该能够清理污水。")


# 验证玩家选择会保存在当前设施实例，关闭重开恢复且不影响另一实例。
# 形参：无。
func _test_preferred_recipe_memory() -> bool:
	if not _expect(_open_panel(), "首选配方测试应该能够打开面板。"):
		return false
	var detail_host := _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	var processing_view := detail_host.get_child(0) as ProcessingView
	var recipe_option := processing_view.get_node("RecipeRow/RecipeOption") as OptionButton
	var none_option_valid := recipe_option.get_item_text(0) == "无"
	none_option_valid = none_option_valid and int(recipe_option.get_item_metadata(0)) == 0
	if not _expect(none_option_valid, "第一项必须是元数据为 0 的无。"):
		return false
	var action_box := processing_view.get_node("StorageRow/ActionCenter/ActionVBox")
	var has_command_button := action_box.get_children().any(func(child: Node) -> bool: return child is Button)
	if not _expect(not has_command_button, "加工视图不得保留命令按钮。"):
		return false
	if not _expect(_processing_comp.get_selected_recipe_id() == 0, "首次打开不能自动写入普通配方选择。"):
		return false
	recipe_option.item_selected.emit(1)
	if not _expect(_processing_comp.get_selected_recipe_id() == 1000, "玩家选择后应该记录普通配方选择。"):
		return false
	if not _expect(_recovery_processing_comp.get_selected_recipe_id() == 0, "另一设施实例不能共享普通配方选择。"):
		return false
	if not _expect(_panel.try_close_panel().succeeded and _open_panel(), "首选配方测试应该能够关闭并重开面板。"):
		return false
	detail_host = _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	processing_view = detail_host.get_child(0) as ProcessingView
	recipe_option = processing_view.get_node("RecipeRow/RecipeOption") as OptionButton
	if not _expect(recipe_option.get_selected_id() == 1000, "重开面板应该恢复当前设施首选配方。"):
		return false
	return _expect(_panel.try_close_panel().succeeded, "首选配方测试结束后应该能够关闭面板。")


# 验证 ProcessingView 在关闭重开后恢复自动加工状态。
# 形参：无。
func _test_processing_view_start() -> bool:
	if not _expect(_input_container.try_add_item(1000, 2), "加工视图测试应该能够加入两份污水。"):
		return false
	if not _expect(_open_panel(), "加工视图测试应该能够打开面板。"):
		return false

	var detail_host := _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	var processing_view := detail_host.get_child(0) as ProcessingView
	if not _expect(processing_view != null, "加工视图测试应该取得 ProcessingView。"):
		return false

	var recipe_option := processing_view.get_node("RecipeRow/RecipeOption") as OptionButton
	recipe_option.item_selected.emit(1)
	_processing_comp._run_auto_check()
	if not _expect(_processing_comp.state == ProcessingComp.State.RUNNING, "选择配方后 ProcessingComp 应进入运行状态。"):
		return false
	var status_label := processing_view.get_node("StatusRow/StatusLabel") as Label
	var panel_status := _panel.get_node(
		"Center/WindowPanel/PanelMargin/RootVBox/Header/IdentityColumn/FacilityStatusLabel"
	) as Label
	if not _expect(
		status_label.text == "状态：自动加工中" and panel_status.text == "自动加工中",
		"ProcessingView 和 FacilityPanel 应复用自动加工摘要文本：detail=%s panel=%s。"
		% [status_label.text, panel_status.text]
	):
		return false
	if not _expect(_input_container.get_amount(1000) == 1, "开始加工后应该只扣除当前轮的一份污水。"):
		return false

	if not _expect(_panel.try_close_panel().succeeded, "关闭设施面板不应该停止加工。"):
		return false
	if not _expect(_processing_comp.state == ProcessingComp.State.RUNNING, "面板关闭后 ProcessingComp 应继续运行。"):
		return false
	if not _expect(_open_panel(), "加工运行期间应该能够重新打开设施面板。"):
		return false

	detail_host = _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	processing_view = detail_host.get_child(0) as ProcessingView
	status_label = processing_view.get_node("StatusRow/StatusLabel") as Label
	if not _expect(_processing_comp.state == ProcessingComp.State.RUNNING, "重新打开面板后应该恢复自动加工状态。"):
		return false

	recipe_option = processing_view.get_node("RecipeRow/RecipeOption") as OptionButton
	recipe_option.item_selected.emit(0)
	if not _expect(_processing_comp.is_stopping(), "选择无应该等待当前轮完成。"):
		return false
	if not _expect(
		status_label.text == "状态：当前轮完成后停止" and panel_status.text == "当前轮完成后停止",
		"停止意图应同时刷新加工详情和设施面板头部：detail=%s panel=%s。"
		% [status_label.text, panel_status.text]
	):
		return false

	_processing_comp._process(_processing_comp.active_duration)
	if not _expect(_processing_comp.state == ProcessingComp.State.IDLE, "当前轮完成后应该正式停止加工。"):
		return false
	if not _expect(_processing_comp.last_stop_reason == ProcessingComp.StopReason.MANUAL, "延迟停止应该记录手动停机原因。"):
		return false
	if not _expect(status_label.text == "状态：未选择配方" and panel_status.text == "未选择配方", "完成停止后统一摘要应恢复未选择配方。"):
		return false
	if not _expect(_input_container.get_amount(1000) == 1 and _output_container.get_amount(1001) == 1, "延迟停止不能提前扣除下一轮原料。"):
		return false
	if not _expect(_panel.try_close_panel().succeeded, "加工视图测试结束后应该能够关闭面板。"):
		return false
	if not _expect(_input_container.try_remove_item(1000, 1), "加工视图测试应该能够清理剩余污水。"):
		return false
	return _expect(_output_container.try_remove_item(1001, 1), "加工视图测试应该能够清理产出净水。")


# 验证输出等待和阻塞状态高亮整个 OutputView，解除后立即恢复普通边框。
# 形参：无。
func _test_output_block_highlight() -> bool:
	if not _expect(_input_container.try_add_item(1000, 2), "输出高亮测试应该能够加入两轮污水。"):
		return false
	if not _expect(_open_panel(), "输出高亮测试应该能够打开面板。"):
		return false
	var detail_host := _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	var processing_view := detail_host.get_child(0) as ProcessingView
	var output_panel := processing_view.get_node("StorageRow/OutputPanel") as PanelContainer
	var normal_style := output_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if not _expect(is_zero_approx(normal_style.border_color.a), "空闲时输出边框应该透明。"):
		return false
	var recipe_option := processing_view.get_node("RecipeRow/RecipeOption") as OptionButton
	recipe_option.item_selected.emit(1)
	_processing_comp._run_auto_check()
	if not _expect(_fill_output(_output_container, _build_cycle_items(true)), "当前轮运行期间应该能够占满输出仓。"):
		return false
	_processing_comp._process(_processing_comp.active_duration)
	var blocked_style := output_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if not _expect(_processing_comp.state == ProcessingComp.State.BLOCKED_OUTPUT, "输出占满后应该进入 BLOCKED_OUTPUT。"):
		return false
	if not _expect(blocked_style.border_color.a > 0.9, "BLOCKED_OUTPUT 应该高亮输出边框。"):
		return false
	if not _expect(_panel.try_close_panel().succeeded and _open_panel(), "阻塞状态应该能够关闭并重开面板。"):
		return false
	detail_host = _panel.get_node("Center/WindowPanel/PanelMargin/RootVBox/DetailHost")
	processing_view = detail_host.get_child(0) as ProcessingView
	output_panel = processing_view.get_node("StorageRow/OutputPanel") as PanelContainer
	var reopened_style := output_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if not _expect(reopened_style.border_color.a > 0.9, "重开面板应该恢复输出阻塞高亮。"):
		return false
	if not _expect(reopened_style.get_border_width(SIDE_LEFT) == 2, "普通和阻塞边框必须保持固定尺寸。"):
		return false
	if not _expect(_output_container.try_remove_item(1001, 1), "阻塞测试应该能够腾出当前轮空间。"):
		return false
	_processing_comp._process(0.0)
	_processing_comp._run_auto_check()
	_processing_comp._run_auto_check()
	if not _expect(_processing_comp.state == ProcessingComp.State.WAITING_OUTPUT, "下一轮空间不足应该进入 WAITING_OUTPUT。"):
		return false
	if not _expect(_output_container.try_remove_item(1001, 1), "等待输出测试应该能够腾出下一轮空间。"):
		return false
	_processing_comp._process(0.0)
	_processing_comp._run_auto_check()
	var running_style := output_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if not _expect(_processing_comp.state == ProcessingComp.State.RUNNING, "输出空间恢复后应该继续下一轮。"):
		return false
	if not _expect(is_zero_approx(running_style.border_color.a), "恢复 RUNNING 后输出边框应该立即透明。"):
		return false
	_processing_comp.set_selected_recipe(0)
	_processing_comp._process(_processing_comp.active_duration)
	if not _expect(_panel.try_close_panel().succeeded, "输出高亮测试结束后应该能够关闭面板。"):
		return false
	return _expect(_output_container.try_remove_item(1001, 50), "输出高亮测试应该能够清理全部净水。")


# 验证 output 绑定只能取出，不能手动放入物品。
# 形参：无。
func _test_output_put_permission() -> bool:
	if not _expect(_player_inventory.try_add_item(1000, 40), "输出权限测试应该能够加入污水。"):
		return false
	if not _expect(_open_panel(), "输出权限测试应该能够打开面板。"):
		return false
	if not _expect(_item_ui_session.try_primary_click(_player_inventory, 0).succeeded, "输出权限测试应该先拿起玩家物品。"):
		return false

	var denied := _item_ui_session.try_primary_click(_output_container, 0)
	if not _expect(not denied.succeeded, "output 容器应该拒绝手动放入物品。"):
		return false
	if not _expect(_cursor_container.get_amount(1000) == 40, "放入被拒绝后鼠标物品必须保持不变。"):
		return false
	if not _expect(_item_ui_session.try_cancel_cursor_item().succeeded, "权限拒绝后应该能够归还鼠标物品。"):
		return false
	if not _expect(_panel.try_close_panel().succeeded, "输出权限测试结束后应该能够关闭面板。"):
		return false
	return _expect(_player_inventory.try_remove_item(1000, 40), "输出权限测试应该能够清理污水。")


# 验证 output 可以取出后放入 input，而 input 物品不能手动放入 output。
# 形参：无。
func _test_container_role_directions() -> bool:
	_input_container.setup_configured_slots(_make_role_test_slot_infos())
	if not _expect(_output_container.try_add_item(1001, 1), "容器方向测试应该能够向 output 加入净水。"):
		return false
	if not _expect(_open_panel(), "容器方向测试应该能够打开面板。"):
		return false

	if not _expect(_item_ui_session.try_primary_click(_output_container, 0).succeeded, "output 应该允许拿取物品。"):
		return false
	if not _expect(_item_ui_session.try_primary_click(_input_container, 0).succeeded, "从 output 取出的物品应该允许放入兼容的 input。"):
		return false
	if not _expect(
		_output_container.get_total_amount() == 0 and _input_container.get_amount(1001) == 1,
		"output -> input 后物品应该完整转移。"
	):
		return false

	if not _expect(_item_ui_session.try_primary_click(_input_container, 0).succeeded, "input 应该允许拿取物品。"):
		return false
	var denied := _item_ui_session.try_primary_click(_output_container, 0)
	if not _expect(not denied.succeeded, "input -> output 应该被 output 的禁止放入规则拒绝。"):
		return false
	if not _expect(
		_cursor_container.get_amount(1001) == 1 and _output_container.get_total_amount() == 0,
		"input -> output 被拒绝后鼠标和 output 必须保持不变。"
	):
		return false
	if not _expect(_item_ui_session.try_cancel_cursor_item().succeeded, "方向测试结束前应该能够归还鼠标物品。"):
		return false
	if not _expect(_panel.try_close_panel().succeeded, "容器方向测试结束后应该能够关闭面板。"):
		return false
	if not _expect(_input_container.try_remove_item(1001, 1), "容器方向测试应该能够清理净水。"):
		return false

	_input_container.setup_configured_slots(ConfigDb.facility.get_storage_slots(
		_processing_comp.facility_comp.facility_id,
		_processing_comp.facility_comp.level,
		&"input"
	))
	return true


# 验证跨容器交换只有在双方权限和容量都允许时才会执行。
# 形参：无。
func _test_complete_cross_container_swap() -> bool:
	_input_container.setup_configured_slots(_make_exchange_slot_infos())
	if not _expect(_open_panel(), "跨容器交换测试应该能够打开面板。"):
		return false

	if not _expect(
		_player_inventory.try_add_item(1000, 40) and _input_container.try_add_item(1003, 999),
		"超量交换测试物品初始化失败。"
	):
		return false
	if not _expect(_item_ui_session.try_primary_click(_player_inventory, 0).succeeded, "超量交换测试应该先拿起玩家污水。"):
		return false

	var rejected := _item_ui_session.try_primary_click(_input_container, 0)
	if not _expect(not rejected.succeeded, "目标槽的 999 个物品无法完整进入玩家来源槽，交换必须被拒绝。"):
		return false
	if not _expect(
		_cursor_container.get_amount(1000) == 40 and _input_container.get_amount(1003) == 999,
		"交换失败后鼠标和目标槽必须保持不变。"
	):
		return false
	if not _expect(_item_ui_session.try_cancel_cursor_item().succeeded, "交换失败后应该能够归还鼠标物品。"):
		return false

	if not _expect(
		_player_inventory.try_remove_item(1000, 40) and _input_container.try_remove_item(1003, 999),
		"超量交换测试清理失败。"
	):
		return false
	if not _expect(_player_inventory.try_add_item(1000, 40) and _input_container.try_add_item(1003, 40), "完整交换测试物品初始化失败。"):
		return false
	if not _expect(_item_ui_session.try_primary_click(_player_inventory, 0).succeeded, "完整交换测试应该先拿起玩家污水。"):
		return false

	var swapped := _item_ui_session.try_primary_click(_input_container, 0)
	if not _expect(swapped.succeeded, "双方都能完整容纳时应该允许跨容器交换。"):
		return false
	if not _expect(_cursor_container.get_total_amount() == 0, "完整交换后鼠标容器应该清空。"):
		return false
	if not _expect(
		_player_inventory.get_amount(1003) == 40 and _input_container.get_amount(1000) == 40,
		"交换后双方应该持有对方原物品。"
	):
		return false

	if not _expect(
		_player_inventory.try_remove_item(1003, 40) and _input_container.try_remove_item(1000, 40),
		"完整交换测试清理失败。"
	):
		return false
	return _expect(_panel.try_close_panel().succeeded, "完整交换测试结束后应该能够关闭面板。")


# 验证鼠标物品来自设施时，设施销毁会把物品转入玩家背包并正常关闭面板。
# 形参：无。
func _test_facility_origin_target_exit_cleanup() -> bool:
	if not _expect(_return_input_container.try_add_item(1000, 40), "设施来源退出测试应该向设施输入槽加入污水。"):
		return false

	var previous_process_mode := Node.PROCESS_MODE_ALWAYS
	_player.process_mode = previous_process_mode
	var opened := _return_interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(opened.succeeded and _panel.visible, "设施来源退出测试应该能够打开面板。"):
		return false
	if not _expect(_item_ui_session.try_primary_click(_return_input_container, 0).succeeded, "设施销毁前应该能够把设施物品拿到鼠标。"):
		return false

	_return_purifier.queue_free()
	await get_tree().process_frame

	if not _expect(
		_cursor_container.get_total_amount() == 0 and _player_inventory.get_amount(1000) == 40,
		"设施销毁时应该把设施来源的鼠标物品安全转入玩家背包。"
	):
		return false
	if not _expect(
		not _panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE,
		"设施来源物品归还后应该正常关闭设施面板。"
	):
		return false
	if not _expect(_player.process_mode == previous_process_mode, "设施来源物品归还后应该恢复玩家进程模式。"):
		return false
	return _expect(_player_inventory.try_remove_item(1000, 40), "设施来源退出测试应该能够清理玩家物品。")


# 验证设施销毁时归还鼠标物品、关闭面板并恢复玩家状态。
# 形参：无。
func _test_target_exit_cleanup() -> bool:
	if not _expect(_player_inventory.try_add_item(1000, 40), "目标退出测试应该能够加入污水。"):
		return false

	var previous_process_mode := Node.PROCESS_MODE_ALWAYS
	_player.process_mode = previous_process_mode
	if not _expect(_open_panel(), "目标退出测试应该能够打开面板。"):
		return false
	if not _expect(_item_ui_session.try_primary_click(_player_inventory, 0).succeeded, "设施退出前应该能够把玩家物品拿到鼠标。"):
		return false

	_purifier.queue_free()
	await get_tree().process_frame

	if not _expect(
		_cursor_container.get_total_amount() == 0 and _player_inventory.get_amount(1000) == 40,
		"设施退出时应该把鼠标物品归还玩家背包。"
	):
		return false
	if not _expect(
		not _panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE,
		"设施退出后应该关闭面板并清理 UI 状态。"
	):
		return false
	return _expect(_player.process_mode == previous_process_mode, "设施退出后应该恢复玩家进程模式。")


# 验证设施销毁且鼠标物品无法归还时切换到玩家恢复面板。
# 形参：无。
func _test_target_exit_recovery() -> bool:
	if not _expect(_player_inventory.try_add_item(1000, 480), "恢复模式测试应该填满玩家背包。"):
		return false
	if not _expect(_recovery_input_container.try_add_item(1000, 40), "恢复模式测试应该向设施输入槽加入污水。"):
		return false

	var previous_process_mode := Node.PROCESS_MODE_ALWAYS
	_player.process_mode = previous_process_mode
	var opened := _recovery_interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(opened.succeeded and _panel.visible, "恢复模式测试应该打开第二个净水器面板。"):
		return false
	if not _expect(_item_ui_session.try_primary_click(_recovery_input_container, 0).succeeded, "恢复模式测试应该把设施物品拿到鼠标。"):
		return false
	if not _expect(_recovery_input_container.try_add_item(1000, 50), "恢复模式测试应该重新填满设施来源槽。"):
		return false

	_recovery_purifier.queue_free()
	await get_tree().process_frame

	if not _expect(not _panel.visible and _player_panel.visible, "设施失效且无法归还时应该隐藏设施面板并显示玩家面板。"):
		return false
	if not _expect(
		UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL and _item_ui_session.is_active(),
		"恢复模式应该保留物品会话并切换模态状态。"
	):
		return false
	if not _expect(
		_cursor_container.get_amount(1000) == 40 and _player.process_mode == Node.PROCESS_MODE_DISABLED,
		"恢复模式应该保留鼠标物品和玩家冻结状态。"
	):
		return false

	if not _expect(_player_inventory.try_remove_item(1000, 40), "恢复模式测试应该能够释放玩家背包空间。"):
		return false
	if not _expect(_player_panel.try_close_panel().succeeded, "释放空间后玩家恢复面板应该能够安全关闭。"):
		return false
	if not _expect(
		_cursor_container.get_total_amount() == 0 and _player.process_mode == previous_process_mode,
		"恢复面板关闭后应该清空鼠标并恢复玩家状态。"
	):
		return false
	return _expect(_player_inventory.try_remove_item(1000, 480), "恢复模式测试结束后应该能够清理玩家物品。")


# 通过真实 PRIMARY 交互打开当前净水器面板。
# 形参：无。
func _open_panel() -> bool:
	var result := _interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	return result.succeeded and _panel.visible and UiStateService.active_modal == UiStateService.ModalUi.FACILITY


# 把测试开始前残留的模态状态恢复为 NONE。
func _reset_ui_state() -> void:
	if not UiStateService.is_modal_open():
		return
	var result := UiStateService.commit_close(UiStateService.active_modal)
	assert(result.succeeded, "FacilityPanelCtrlTest：测试初始化时清理模态状态失败。")


# 创建允许污水和生命芽、单槽容量为 999 的测试配置。
# 形参：无。
func _make_exchange_slot_infos() -> Array[GlobalConfig.StorageSlotInfo]:
	var slot_info := GlobalConfig.StorageSlotInfo.new({
		"slot_id": 0,
		"max_stack": 999,
		"item_ids": [1000, 1003],
		"item_types": [],
	})
	return [slot_info]


# 创建允许净水、单槽容量为 50 的 input 权限测试配置。
# 形参：无。
func _make_role_test_slot_infos() -> Array[GlobalConfig.StorageSlotInfo]:
	var slot_info := GlobalConfig.StorageSlotInfo.new({
		"slot_id": 0,
		"max_stack": 50,
		"item_ids": [1001],
		"item_types": [],
	})
	return [slot_info]


# 按正式净水配方构建一轮输入或输出物品。
# outputs：是否构建产物。
func _build_cycle_items(outputs: bool) -> Array[ItemStack]:
	var recipe := ConfigDb.recipe.get_recipe(1000)
	var info := ConfigDb.facility.get_processing_recipe(11000, 1, 1000)
	var pairs: Array[GlobalConfig.ItemPair] = recipe.outputs if outputs else recipe.inputs
	var result: Array[ItemStack] = []
	for pair: GlobalConfig.ItemPair in pairs:
		result.append(ItemStack.new(pair.id, pair.amount * info.batch_size))
	return result


# 填满输出仓，确保下一轮检查只会在释放空间后进行。
# output/items：准备填充的容器和单轮产物。
func _fill_output(output: ItemContainerComp, items: Array[ItemStack]) -> bool:
	while output.can_add_items(items):
		if not output.try_add_items(items):
			return false
	return true


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
