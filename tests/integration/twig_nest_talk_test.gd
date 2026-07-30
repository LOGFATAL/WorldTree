extends Node

# WT-038 NPC 身份、TALK 输入矩阵和目标失效生命周期专项测试。

# 正式 Main 场景。
const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")


# 依次验证 TALK 输入、NPC 失效和巢庭领域目标失效。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "TwigNestTalkTest：ConfigDb 应该已经加载。"):
		return
	if not await _test_input_and_npc_lifecycle():
		return
	_reset_session_state()
	if not await _test_nest_lifecycle():
		return
	_reset_session_state()
	print("[WorldTreeTest] WT-038 twig nest talk passed")
	get_tree().quit(0)


# 验证 NPC 身份、E/B/Esc 路由、held 屏蔽和 NPC 退出树时的安全关闭。
# 形参：无。
func _test_input_and_npc_lifecycle() -> bool:
	var main := _create_main(380040)
	var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var root_surface := region_host.get_registered_region(&"root_surface")
	var nest_root := root_surface.get_node("Interactables/TwigNest01")
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	var repair := nest_root.get_node("FacilityRepairComp") as FacilityRepairComp
	var repair_costs := repair.get_repair_costs()
	if not _expect(player.item_container.try_add_items(repair_costs), "TALK 测试应该能准备巢庭修复材料。"):
		return false
	if not _expect(repair.try_repair(player.item_container).succeeded, "TALK 测试应该能修复巢庭。"):
		return false
	var travel := nest_root.get_node("TravelComp") as TravelComp
	if not _expect(travel.request_travel(player).succeeded, "TALK 测试应该能进入巢庭内部。"):
		return false
	await get_tree().create_timer(0.45).timeout

	var nest_region := region_host.get_registered_region(&"twigling_nest")
	var steward := nest_region.get_node("Actors/TwigSteward") as TwigStewardCtrl
	var source := steward.get_node("NpcInteractionSource") as NpcInteractionSourceComp
	var interactable := steward.get_node("MainInteractable") as InteractableComp
	if not _expect(source.get_interaction_object_kind() == GlobalConfig.ObjectKind.NPC, "枝管家必须使用 NPC 身份。"):
		return false
	if not _expect(source.get_interaction_object_id() == 20000, "枝管家应该返回当前配置中的 NPC ID。"):
		return false
	if not _expect(source.get_interaction_instance_id() == steward.actor_instance_id, "NPC 实例 ID 必须委托给区域角色。"):
		return false
	if not _open_talk(interactable, player):
		return false

	var talk_panel := main.get_node("UiRoot/TalkPanel") as TalkPanelCtrl
	var player_panel := main.get_node("UiRoot/PlayerPanel") as PlayerPanelCtrl
	var progress := main.get_node("ServicesRoot/NpcTalkProgressCtrl") as NpcTalkProgressCtrl
	var speaker_label := talk_panel.find_child("SpeakerLabel", true, false) as Label
	var message_label := talk_panel.find_child("MessageLabel", true, false) as Label
	var talk_view := talk_panel.find_child("TwigStewardView", true, false) as TwigStewardView
	if not _expect(
		speaker_label.text == ConfigDb.npc.get_display_name(20000)
		and message_label.text == ConfigDb.npc.get_dialog_info(20000, 0, 1).text
		and progress.get_talk_count(20000) == 1,
		"TALK 打开必须从 catalog 显示名称并结算默认链第一句。"
	):
		return false
	var chat_button := talk_view.find_child("ChatButton", true, false) as Button
	var chat_back_button := talk_view.find_child("ChatBackButton", true, false) as Button
	chat_button.pressed.emit()
	if not _expect(
		message_label.text == ConfigDb.npc.get_dialog_info(20000, 0, 2).text
		and progress.get_talk_count(20000) == 2,
		"聊聊必须显示并结算默认链下一句。"
	):
		return false
	var message_before_back := message_label.text
	chat_back_button.pressed.emit()
	if not _expect(
		message_label.text == message_before_back and progress.get_talk_count(20000) == 2,
		"聊天返回只能切页，不能显示新句或推进进度。"
	):
		return false
	if not _expect(not player.is_movement_enabled(), "TALK 打开后必须冻结玩家移动。"):
		return false
	await _send_action(&"interact")
	if not _expect(talk_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.TALK, "TALK 中 E 只能消费。"):
		return false
	await _send_action(&"player_panel_toggle")
	if not _expect(talk_panel.visible and not player_panel.visible, "TALK 中 B 不能打开玩家面板。"):
		return false
	await _send_action(&"ui_cancel")
	if not _expect(not talk_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE, "Esc 应关闭 TALK。"):
		return false
	if not _expect(player.is_movement_enabled(), "Esc 关闭 TALK 后必须恢复玩家移动。"):
		return false

	if not _open_talk(interactable, player):
		return false
	var input_ctrl := main.get_node("GameInputCtrl") as GameInputCtrl
	Input.action_press(&"interact")
	if not _expect(talk_panel.try_close_panel().succeeded, "TALK 应该能够在 E 按住时安全关闭。"):
		return false
	if not _expect(not input_ctrl.is_world_interact_held(), "TALK 关闭后必须屏蔽尚未松开的 E。"):
		return false
	Input.action_release(&"interact")
	await get_tree().process_frame

	if not _open_talk(interactable, player):
		return false
	steward.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var npc_closed := not talk_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE
	if not _expect(npc_closed and player.is_movement_enabled(), "NPC 失效时 TALK 必须关闭并恢复玩家。"):
		return false
	main.queue_free()
	await get_tree().process_frame
	return true


# 验证专属 View 依赖的巢庭领域目标退出树时会请求公共外壳关闭。
# 形参：无。
func _test_nest_lifecycle() -> bool:
	var main := _create_main(380041)
	var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var nest_region := region_host.get_registered_region(&"twigling_nest")
	var steward := nest_region.get_node("Actors/TwigSteward") as TwigStewardCtrl
	var interactable := steward.get_node("MainInteractable") as InteractableComp
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	if not _open_talk(interactable, player):
		return false
	var talk_panel := main.get_node("UiRoot/TalkPanel") as TalkPanelCtrl
	var talk_view := talk_panel.find_child("TwigStewardView", true, false) as TwigStewardView
	var management_button := talk_view.find_child("ManagementButton", true, false) as Button
	management_button.pressed.emit()
	var management_panel := main.get_node("UiRoot/TwiglingManagementPanel") as TwiglingManagementPanelCtrl
	if not _expect(
		not talk_panel.visible
		and management_panel.visible
		and UiStateService.active_modal == UiStateService.ModalUi.TWIGLING_MANAGEMENT
		and not player.is_movement_enabled(),
		"管理交接必须同步关闭 TALK、打开唯一管理模态并持续冻结玩家。"
	):
		return false
	if not _expect(management_panel.try_close_panel().succeeded, "管理交接测试无法关闭管理面板。"):
		return false
	if not _open_talk(interactable, player):
		return false
	var nest := steward.get_twig_nest_ctrl()
	nest.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var nest_closed := not talk_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE
	if not _expect(nest_closed and player.is_movement_enabled(), "巢庭失效时 TALK 必须关闭并恢复玩家。"):
		return false
	main.queue_free()
	await get_tree().process_frame
	return true


# 创建并初始化一份正式 Main 会话。
# world_seed：当前测试会话使用的稳定世界种子。
func _create_main(world_seed: int) -> Node:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	assert(region_host.initialize_new_session(world_seed).succeeded, "TwigNestTalkTest：区域会话初始化失败。")
	return main


# 通过正式 InteractableComp 和 InteractionService 打开 TALK。
# interactable：枝管家的正式交互区域组件。
# player：当前正式玩家。
func _open_talk(interactable: InteractableComp, player: PlayerCtrl) -> bool:
	var result := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	var opened := result.succeeded and UiStateService.active_modal == UiStateService.ModalUi.TALK
	return _expect(opened, "枝管家 TALK 请求应该成功打开公共面板。")


# 发送一组按下和松开的正式 InputMap 动作。
# action：准备发送的 InputMap action。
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


# 清理两个正式 Main 测试之间的单局 Autoload 状态。
# 形参：无。
func _reset_session_state() -> void:
	Input.action_release(&"interact")
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()


# 验证测试条件，失败时输出说明并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
