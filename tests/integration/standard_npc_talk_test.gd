extends Node

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")
const SEED_KEEPER_ID: int = 20001


func _ready() -> void:
	_reset_session_state()
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	if not _expect(main_save.initialize_new_session(46003).succeeded, "普通 NPC TALK 测试无法初始化 Main。"):
		return
	var roster := main.get_node("ServicesRoot/NpcRosterCtrl")
	if not _return_seed_keeper(main_save, roster):
		return
	var actor := roster.call("get_npc_actor", SEED_KEEPER_ID) as RegionActorCtrl
	var interactable := actor.get_node("MainInteractable") as InteractableComp
	var player := main_save.player
	var open_result := interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(open_result.succeeded, "种子守 TALK 应该通过现有交互链打开。"):
		return
	var talk_panel := main.get_node("UiRoot/TalkPanel") as TalkPanelCtrl
	var speaker_label := talk_panel.find_child("SpeakerLabel", true, false) as Label
	var message_label := talk_panel.find_child("MessageLabel", true, false) as Label
	var view := talk_panel.find_child("StandardNpcView", true, false) as Control
	if not _expect(
		talk_panel.visible
		and view != null
		and speaker_label.text == ConfigDb.npc.get_display_name(SEED_KEEPER_ID)
		and message_label.text == ConfigDb.npc.get_dialog_info(SEED_KEEPER_ID, 0, 1).text,
		"普通 NPC TALK 必须显示配置名称、对白和专属首页。"
	):
		return
	if not _expect(view.find_child("TradeButton", true, false) == null, "B1 不能显示空交易入口。"):
		return
	var progress := main.get_node("ServicesRoot/NpcTalkProgressCtrl") as NpcTalkProgressCtrl
	var chat_button := view.find_child("ChatButton", true, false) as Button
	chat_button.pressed.emit()
	if not _expect(progress.get_talk_count(SEED_KEEPER_ID) == 2, "聊聊必须复用公共对白进度提交。"):
		return
	var leave_button := view.find_child("LeaveButton", true, false) as Button
	leave_button.pressed.emit()
	if not _expect(not talk_panel.visible and player.is_movement_enabled(), "离开必须关闭公共面板并恢复玩家。"):
		return

	if not _expect(
		interactable.request_interaction(player, GlobalConfig.InteractCmd.PRIMARY).succeeded,
		"目标失效测试应该能够再次打开 TALK。"
	):
		return
	actor.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	if not _expect(not talk_panel.visible and player.is_movement_enabled(), "NPC 失效后 TALK 必须安全关闭。"):
		return

	main.queue_free()
	await get_tree().process_frame
	_reset_session_state()
	print("[WorldTreeTest] WT-046B1 standard npc talk passed")
	get_tree().quit(0)


func _return_seed_keeper(main_save: MainSaveCtrl, roster: Node) -> bool:
	var plan: SystemResult = roster.call(
		"build_condition_change_plan",
		GlobalConfig.CondType.BUILDING_LEVEL,
		WorldTreeCtrl.WORLD_TREE_FACILITY_ID,
		2,
		false
	)
	if not _expect(plan.succeeded, "普通 NPC TALK 测试无法建立回归计划。"):
		return false
	main_save.world_tree_ctrl.facility_comp.level = 2
	var commit: SystemResult = roster.call("commit_return_plan", plan.changes["plan"] as Dictionary)
	return _expect(commit.succeeded, "普通 NPC TALK 测试无法提交回归计划。")


func _reset_session_state() -> void:
	NightService.reset_session_state()
	GameClockService.reset_session_state()
	FeedbackService.reset_session_state()
	UiStateService.reset_session_state()
	RuntimeInstanceIdService.reset_allocator()
	SaveService.clear_active_slot()


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
