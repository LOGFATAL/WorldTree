extends Node

# 正式 Main 中开发者控制台输入、UI 覆盖、命令和旅行生命周期的集成测试。

# 测试直接实例化的正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

# 异步旅行事务允许使用的最长等待时间。
const TRAVEL_TIMEOUT_MSEC: int = 3000

# 当前测试使用的正式 Main 与控制台。
var _main: Node = null
var _console: DebugConsoleCtrl = null

# Main 永久持有的玩家、输入和区域对象。
var _player: PlayerCtrl = null
var _input_ctrl: GameInputCtrl = null
var _region_host: RegionHostCtrl = null
var _camera_follow: PixelCameraFollow = null

# Main 持有的玩法面板和公共物品会话。
var _player_panel: PlayerPanelCtrl = null
var _facility_panel: FacilityPanelCtrl = null
var _item_ui_session: ItemUiSessionCtrl = null

# 地表世界树的交互、容器和净水组件。
var _purifier_interactable: InteractableComp = null
var _purifier_input: ItemContainerComp = null
var _purifier_output: ItemContainerComp = null
var _processing: ProcessingComp = null


# 场景就绪后依次验证控制台的完整运行时合同。
# 形参：无。
func _ready() -> void:
	_reset_input_and_ui()
	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	await get_tree().process_frame
	_bind_runtime_refs()
	if not _expect(_region_host.initialize_new_session(7319).succeeded, "控制台测试应该初始化新游戏区域资源。"):
		return

	if not _test_scene_and_input_contract():
		return
	if not await _test_world_toggle_and_held_input():
		return
	if not await _test_player_panel_overlay():
		return
	if not await _test_facility_session_overlay():
		return
	if not _test_commands_history_and_completion():
		return
	if not await _test_processing_continues():
		return
	if not await _test_travel_command():
		return
	if not await _test_traveling_rejects_open():
		return
	if not await _test_exit_restores_runtime():
		return

	print("[WorldTreeTest] WT-021 debug console ctrl passed")
	get_tree().quit(0)


# 从正式 Main 场景取得后续测试需要的稳定对象。
# 形参：无。
func _bind_runtime_refs() -> void:
	_console = _main.get_node("UiRoot/DebugConsole") as DebugConsoleCtrl
	_player = _main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	_input_ctrl = _main.get_node("GameInputCtrl") as GameInputCtrl
	_region_host = _main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	_camera_follow = _main.get_node("WorldRoot/CameraRig") as PixelCameraFollow
	_player_panel = _main.get_node("UiRoot/PlayerPanel") as PlayerPanelCtrl
	_facility_panel = _main.get_node("UiRoot/FacilityPanel") as FacilityPanelCtrl
	_item_ui_session = _main.get_node("UiRoot/ItemUiSession") as ItemUiSessionCtrl
	var world_tree := _region_host.initial_region.get_node("SetPieces/WorldTreeRoot")
	_purifier_interactable = world_tree.get_node("MainInteractable") as InteractableComp
	_purifier_input = world_tree.get_node("InputContainer") as ItemContainerComp
	_purifier_output = world_tree.get_node("WaterContainer") as ItemContainerComp
	_processing = world_tree.get_node("ProcessingComp") as ProcessingComp


# 验证 debug build、InputMap、UI 层级、遮罩和五个显式命令。
# 形参：无。
func _test_scene_and_input_contract() -> bool:
	if not _expect(OS.is_debug_build(), "专项测试必须运行在 Godot debug build。"):
		return false
	if not _expect(InputMap.has_action(&"debug_console_toggle"), "项目必须注册 debug_console_toggle。"):
		return false
	var has_quoteleft := false
	for event: InputEvent in InputMap.action_get_events(&"debug_console_toggle"):
		var key_event := event as InputEventKey
		if key_event != null and key_event.physical_keycode == KEY_QUOTELEFT:
			has_quoteleft = true
	if not _expect(has_quoteleft, "控制台切换 action 必须使用 physical KEY_QUOTELEFT。"):
		return false
	var ui_root := _main.get_node("UiRoot")
	if not _expect(ui_root.get_child(ui_root.get_child_count() - 1) == _console, "DebugConsole 必须位于正式 UI 最上层。"):
		return false
	var shield := _console.get_node("InputShield") as ColorRect
	if not _expect(shield.mouse_filter == Control.MOUSE_FILTER_STOP, "InputShield 必须阻断下层鼠标输入。"):
		return false
	if not _expect(not _console.visible and not _console.is_console_open(), "控制台启动时应该隐藏。"):
		return false
	return _expect(_console.get_registry().get_commands().size() == 5, "debug build 应显式注册五个首版命令。")


# 验证世界状态切换、移动冻结、Esc 和 held E 关闭屏蔽。
# 形参：无。
func _test_world_toggle_and_held_input() -> bool:
	if not _expect(_player.is_movement_enabled(), "世界状态下玩家移动应该启用。"):
		return false
	_send_console_action(&"debug_console_toggle")
	await get_tree().process_frame
	if not _expect(_console.is_console_open() and _console.visible, "反引号 action 应打开控制台。"):
		return false
	if not _expect((_console.get_node("%CommandInput") as LineEdit).has_focus(), "打开后命令输入框应该获得焦点。"):
		return false
	if not _expect(_is_gameplay_blocked(), "打开控制台应该阻断输入并冻结移动。"):
		return false

	var previous_position := _player.global_position
	Input.action_press(&"move_right")
	_player._physics_process(1.0)
	if not _expect(_player.global_position == previous_position, "控制台打开时移动键不能推动玩家。"):
		return false
	Input.action_press(&"interact")
	if not _expect(not _input_ctrl.is_world_interact_held(), "控制台打开时 held E 必须返回 false。"):
		return false

	_send_console_action(&"debug_console_toggle")
	if not _expect(not _console.is_console_open() and _player.is_movement_enabled(), "再次切换应该恢复玩家移动。"):
		return false
	if not _expect(not _input_ctrl.is_world_interact_held(), "E 尚未松开时关闭控制台必须保持屏蔽。"):
		return false
	Input.action_release(&"move_right")
	Input.action_release(&"interact")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_press(&"interact")
	if not _expect(_input_ctrl.is_world_interact_held(), "真正松开再按下后 held E 应恢复。"):
		return false
	Input.action_release(&"interact")
	await get_tree().process_frame
	await get_tree().process_frame

	_send_console_action(&"debug_console_toggle")
	_send_console_action(&"ui_cancel")
	return _expect(not _console.is_console_open(), "Esc 应只关闭当前控制台。")


# 验证控制台覆盖玩家面板时不改变模态状态，并能通过现有信号刷新背包。
# 形参：无。
func _test_player_panel_overlay() -> bool:
	if not _expect(UiStateService.open_player_panel(_player).succeeded, "测试应该能够打开玩家面板。"):
		return false
	var player_panel_open := (
		_player_panel.visible
		and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL
	)
	if not _expect(player_panel_open, "玩家面板状态应该生效。"):
		return false
	if not _expect(_console.try_open_console(), "控制台应该允许覆盖玩家面板。"):
		return false
	_submit_command("give 1001 1")
	if not _expect(_player.item_container.get_amount(1001) == 1, "面板上方执行 give 应通过真实背包更新物品。"):
		return false
	player_panel_open = (
		_player_panel.visible
		and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL
	)
	if not _expect(player_panel_open, "give 不能重建或关闭下层面板。"):
		return false

	_send_console_action(&"ui_cancel")
	player_panel_open = (
		_player_panel.visible
		and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL
	)
	if not _expect(player_panel_open, "Esc 不能关闭下层玩家面板。"):
		return false
	if not _expect(_player.is_movement_enabled(), "控制台关闭后应恢复 movement enabled 快照。"):
		return false
	if not _expect(_player.process_mode == Node.PROCESS_MODE_DISABLED, "下层玩家面板仍应继续冻结玩家进程。"):
		return false
	if not _expect(_player_panel.try_close_panel().succeeded, "玩家面板应该能够安全关闭。"):
		return false
	return _expect(_player.item_container.try_remove_item(1001, 1), "玩家面板覆盖测试应该清理 give 物品。")


# 验证设施面板和鼠标持物会话在控制台开关前后保持同一状态。
# 形参：无。
func _test_facility_session_overlay() -> bool:
	if not _expect(_player.item_container.try_add_item(1000, 40), "设施覆盖测试应该准备一组污水。"):
		return false
	var opened := _purifier_interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(opened.succeeded and _facility_panel.visible, "设施覆盖测试应该打开正式 FacilityPanel。"):
		return false
	if not _expect(_item_ui_session.try_primary_click(_player.item_container, 0).succeeded, "测试应该把污水拿到鼠标。"):
		return false
	var cursor := _item_ui_session.get_node("CursorContainer") as ItemContainerComp
	var session_id := _item_ui_session.get_instance_id()
	var active_context := UiStateService.active_context

	if not _expect(_console.try_open_console(), "控制台应该允许覆盖设施面板。"):
		return false
	_send_console_action(&"ui_cancel")
	if not _expect(_item_ui_session.get_instance_id() == session_id and _item_ui_session.is_active(), "控制台不能重建公共物品会话。"):
		return false
	if not _expect(cursor.get_amount(1000) == 40, "控制台开关不能提交或清空鼠标持物。"):
		return false
	if not _expect(_facility_panel.visible and UiStateService.active_context == active_context, "控制台不能改变设施面板上下文。"):
		return false

	if not _expect(_item_ui_session.try_cancel_cursor_item().succeeded, "设施覆盖测试应该归还鼠标物品。"):
		return false
	if not _expect(_facility_panel.try_close_panel().succeeded, "设施覆盖测试应该安全关闭面板。"):
		return false
	return _expect(_player.item_container.try_remove_item(1000, 40), "设施覆盖测试应该清理污水。")


# 验证 UI 提交、输出前缀、历史去重、上下边界、Tab 补全和 clear。
# 形参：无。
func _test_commands_history_and_completion() -> bool:
	if not _expect(_console.try_open_console(), "命令 UI 测试应该打开控制台。"):
		return false
	var history_count_before: int = (_console.get("_command_history") as Array).size()
	_submit_command("help")
	_submit_command("give 1001 1")
	_submit_command("player.speed 250")
	_submit_command("player.speed 250")
	var entries: Array = _console.get("_output_entries")
	if not _expect(_output_contains(entries, "> give 1001 1"), "控制台应该显示原始命令。"):
		return false
	if not _expect(_output_contains(entries, "[OK]"), "成功命令应该显示固定 OK 前缀。"):
		return false
	if not _expect(_player.item_container.get_amount(1001) == 1 and _player.speed == 250.0, "UI 命令应该修改正式状态。"):
		return false

	var history: Array = _console.get("_command_history")
	if not _expect(history.size() == history_count_before + 3, "连续重复的完全相同命令只应保留一次。"):
		return false
	_send_input_key(KEY_UP)
	if not _expect(_get_command_input().text == "player.speed 250", "Up 应显示最新历史。"):
		return false
	_send_input_key(KEY_UP)
	if not _expect(_get_command_input().text == "give 1001 1", "连续 Up 应浏览更早历史。"):
		return false
	_send_input_key(KEY_DOWN)
	_send_input_key(KEY_DOWN)
	if not _expect(_get_command_input().text.is_empty(), "越过最新历史后输入框应该清空。"):
		return false

	_get_command_input().text = "pla"
	_send_input_key(KEY_TAB)
	if not _expect(_get_command_input().text == "player.speed", "单匹配 Tab 应直接补全规范名。"):
		return false
	_get_command_input().clear()
	_send_input_key(KEY_TAB)
	entries = _console.get("_output_entries")
	if not _expect(_output_contains(entries, "候选："), "多匹配 Tab 应列出稳定候选。"):
		return false

	_submit_command("clear")
	entries = _console.get("_output_entries")
	if not _expect(entries.is_empty(), "clear 应清空输出区。"):
		return false
	_send_input_key(KEY_UP)
	if not _expect(_get_command_input().text == "clear", "clear 不应该清空命令历史。"):
		return false
	_submit_command("player.speed reset")
	_console.close_console()
	if not _expect(_player.speed == 180.0, "player.speed reset 应恢复 Main 场景默认速度。"):
		return false
	return _expect(_player.item_container.try_remove_item(1001, 1), "命令 UI 测试应该清理 give 物品。")


# 验证控制台只冻结玩家，不暂停 SceneTree 中的连续加工。
# 形参：无。
func _test_processing_continues() -> bool:
	if not _expect(_purifier_input.try_add_item(1000, 3), "加工测试应该准备三轮污水。"):
		return false
	if not _expect(_processing.set_selected_recipe(1000).succeeded, "加工测试应该选择正式自动配方。"):
		return false
	_processing._run_auto_check()
	if not _expect(_console.try_open_console(), "加工期间应该能够打开控制台。"):
		return false
	await get_tree().create_timer(0.15).timeout
	if not _expect(_purifier_output.get_amount(1001) > 0, "控制台打开时 ProcessingComp 应继续计时产出。"):
		return false
	_console.close_console()
	if _processing.state != ProcessingComp.State.IDLE:
		_processing.set_selected_recipe(0)
		_processing._process(_processing.active_duration)
	var remaining_input := _purifier_input.get_amount(1000)
	var produced_output := _purifier_output.get_amount(1001)
	if remaining_input > 0:
		_purifier_input.try_remove_item(1000, remaining_input)
	if produced_output > 0:
		_purifier_output.try_remove_item(1001, produced_output)
	return true


# 验证 travel 失败保持控制台，成功则先关闭再复用正式区域事务。
# 形参：无。
func _test_travel_command() -> bool:
	var player_id := _player.get_instance_id()
	var inventory_id := _player.item_container.get_instance_id()
	var camera_id := _camera_follow.get_instance_id()
	if not _expect(_console.try_open_console(), "travel 测试应该打开控制台。"):
		return false
	_submit_command("travel missing_region missing_spawn")
	if not _expect(_console.is_console_open() and not _region_host.is_traveling(), "未知目的地失败后控制台应保持打开。"):
		return false
	_submit_command("travel res://bad.tscn spawn")
	if not _expect(_console.is_console_open(), "场景路径参数失败后控制台应保持打开。"):
		return false

	_submit_command("tp world_tree_middle from_root_surface")
	if not _expect(not _console.is_console_open() and _region_host.is_traveling(), "合法 travel 应先关闭控制台再启动事务。"):
		return false
	if not await _wait_for_region(&"world_tree_middle"):
		return false
	if not _expect(_player.get_instance_id() == player_id, "控制台旅行不能替换永久玩家。"):
		return false
	if not _expect(_player.item_container.get_instance_id() == inventory_id, "控制台旅行不能替换玩家背包。"):
		return false
	if not _expect(_camera_follow.get_instance_id() == camera_id, "控制台旅行不能替换永久相机。"):
		return false

	var returned := _region_host.request_travel(_player, &"root_surface", &"from_world_tree_middle")
	if not _expect(returned.succeeded, "travel 测试应该能够返回地表。"):
		return false
	return await _wait_for_region(&"root_surface")


# 验证正式旅行进行中拒绝打开控制台且不破坏当前事务。
# 形参：无。
func _test_traveling_rejects_open() -> bool:
	var started := _region_host.request_travel(_player, &"back_mountain", &"from_root_surface")
	if not _expect(started.succeeded and _region_host.is_traveling(), "拒绝打开测试应该先启动正式旅行。"):
		return false
	if not _expect(not _console.try_open_console(), "区域旅行中必须拒绝打开控制台。"):
		return false
	if not _expect(not _console.visible and _region_host.is_traveling(), "拒绝打开不能修改旅行事务。"):
		return false
	if not await _wait_for_region(&"back_mountain"):
		return false
	var returned := _region_host.request_travel(_player, &"root_surface", &"from_back_mountain")
	if not _expect(returned.succeeded, "旅行拒绝测试应该能够返回地表。"):
		return false
	return await _wait_for_region(&"root_surface")


# 验证控制台节点意外退出时解除输入阻塞并恢复玩家移动。
# 形参：无。
func _test_exit_restores_runtime() -> bool:
	if not _expect(_console.try_open_console(), "退出恢复测试应该打开控制台。"):
		return false
	Input.action_press(&"interact")
	_console.queue_free()
	await get_tree().process_frame
	if not _expect(not bool(_input_ctrl.get("_input_blocked")), "控制台退出必须解除 GameInputCtrl 阻塞。"):
		return false
	if not _expect(_player.is_movement_enabled(), "控制台退出必须恢复玩家移动状态。"):
		return false
	if not _expect(not _input_ctrl.is_world_interact_held(), "控制台退出必须屏蔽仍按住的 E。"):
		return false
	Input.action_release(&"interact")
	return true


# 直接向控制台的最高优先级输入入口发送一次 action 按下事件。
# action：debug_console_toggle 或 ui_cancel。
func _send_console_action(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	_console._input(event)


# 通过正式 LineEdit 信号提交一条控制台命令。
# command：准备执行的完整命令文本。
func _submit_command(command: String) -> void:
	_get_command_input().text_submitted.emit(command)


# 向 CommandInput 的 GUI 入口发送一次方向键或 Tab。
# keycode：KEY_UP、KEY_DOWN 或 KEY_TAB。
func _send_input_key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	_console._on_command_input_gui_input(event)


# 返回正式控制台的命令输入框。
# 形参：无。
func _get_command_input() -> LineEdit:
	return _console.get_node("%CommandInput") as LineEdit


# 判断输出历史中是否存在包含指定文本的逻辑行。
# entries：DebugConsoleCtrl 当前输出历史快照。
# expected_text：准备查找的纯文本片段。
func _output_contains(entries: Array, expected_text: String) -> bool:
	for entry: Dictionary in entries:
		if String(entry["text"]).contains(expected_text):
			return true
	return false


# 返回当前玩法输入和玩家移动是否已被控制台阻断。
# 形参：无。
func _is_gameplay_blocked() -> bool:
	return bool(_input_ctrl.get("_input_blocked")) and not _player.is_movement_enabled()


# 等待当前旅行结束，并验证最终活动区域和运行时恢复。
# expected_region：事务完成后期望的活动区域 ID。
func _wait_for_region(expected_region: StringName) -> bool:
	var deadline := Time.get_ticks_msec() + TRAVEL_TIMEOUT_MSEC
	while _region_host.is_traveling() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not _expect(not _region_host.is_traveling(), "控制台区域旅行等待超时。"):
		return false
	return _expect(_region_host.get_active_region_id() == expected_region, "控制台旅行抵达区域不正确。")


# 清理测试进程可能残留的物理输入和模态状态。
# 形参：无。
func _reset_input_and_ui() -> void:
	Input.action_release(&"interact")
	Input.action_release(&"move_right")
	if UiStateService.is_modal_open():
		var result := UiStateService.commit_close(UiStateService.active_modal)
		assert(result.succeeded, "DebugConsoleCtrlTest：清理模态状态失败。")


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
