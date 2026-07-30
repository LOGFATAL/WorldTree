extends Control
class_name TalkPanelCtrl

# Main 中唯一的 TALK 模态外壳：负责编排对白、玩家冻结、专属 View 生命周期和安全关闭。

# 当前 Main 的无状态条件查询入口。
@export var game_condition_ctrl: GameConditionCtrl = null

# 当前 Main 的唯一 NPC 对话进度所有者。
@export var talk_progress_ctrl: NpcTalkProgressCtrl = null

# 显示当前说话者名称。
@onready var _speaker_label: Label = %SpeakerLabel

# 显示公共交谈状态和错误反馈。
@onready var _message_label: Label = %MessageLabel

# 关闭当前交谈面板的按钮。
@onready var _close_button: Button = %CloseButton

# 动态承载 TalkComp 指定的专属内容。
@onready var _content_host: MarginContainer = %ContentHost

# 当前绑定的玩家。
var _player: PlayerCtrl = null

# 当前提供专属视图的 TALK 组件。
var _talk_comp: TalkComp = null

# 当前动态创建的业务内容视图。
var _talk_view: TalkView = null

# 打开前玩家是否允许移动，供关闭时精确恢复。
var _previous_movement_enabled: bool = true


# 节点就绪时验证场景节点并监听 TALK 打开请求。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(game_condition_ctrl), "TalkPanelCtrl：缺少 GameConditionCtrl。")
	assert(is_instance_valid(talk_progress_ctrl), "TalkPanelCtrl：缺少 NpcTalkProgressCtrl。")
	assert(is_instance_valid(_speaker_label), "TalkPanelCtrl：缺少 SpeakerLabel。")
	assert(is_instance_valid(_message_label), "TalkPanelCtrl：缺少 MessageLabel。")
	assert(is_instance_valid(_close_button), "TalkPanelCtrl：缺少 CloseButton。")
	assert(is_instance_valid(_content_host), "TalkPanelCtrl：缺少 ContentHost。")
	_close_button.pressed.connect(_on_close_button_pressed)
	UiStateService.talk_panel_open_requested.connect(_on_talk_panel_open_requested)
	hide()

# 节点意外退出时清理 View、恢复玩家并重置仍属于 TALK 的模态状态。
# 形参：无。
func _exit_tree() -> void:
	if visible:
		_cleanup_panel()
	if UiStateService.active_modal == UiStateService.ModalUi.TALK:
		UiStateService.commit_close(UiStateService.ModalUi.TALK)


# 响应包含 Player 和 TalkComp 的正式打开请求。
# ctx：TALK 交互上下文。
func _on_talk_panel_open_requested(ctx: InteractionCtx) -> void:
	var player := ctx.actor as PlayerCtrl
	var talk_comp := ctx.action_target as TalkComp
	assert(is_instance_valid(player), "TalkPanelCtrl：TALK 缺少 PlayerCtrl。")
	assert(is_instance_valid(talk_comp), "TalkPanelCtrl：TALK 缺少 TalkComp。")
	assert(_talk_view == null, "TalkPanelCtrl：打开前旧 TalkView 没有清理。")

	var npc_id := talk_comp.get_npc_id()
	var display_plan := _select_dialogue_plan(npc_id)
	if not display_plan.succeeded:
		_reject_open(npc_id, display_plan.message)
		return
	var instance := talk_comp.talk_view_scene.instantiate()
	var talk_view := instance as TalkView
	assert(talk_view != null, "TalkPanelCtrl：talk_view_scene 根节点必须继承 TalkView。")
	_player = player
	_talk_comp = talk_comp
	_talk_view = talk_view
	_previous_movement_enabled = player.is_movement_enabled()
	player.set_movement_enabled(false)
	_speaker_label.text = ConfigDb.npc.get_display_name(npc_id)
	_message_label.text = String(display_plan.changes["text"])
	_content_host.add_child(talk_view)
	talk_view.close_requested.connect(_on_view_close_requested)
	talk_view.next_dialog_requested.connect(_on_next_dialog_requested)
	talk_view.twigling_management_requested.connect(_on_twigling_management_requested)
	talk_view.setup(talk_comp.talk_target, player)
	player.tree_exiting.connect(_on_talk_target_exiting, CONNECT_ONE_SHOT)
	talk_comp.tree_exiting.connect(_on_talk_target_exiting, CONNECT_ONE_SHOT)
	talk_comp.npc_source.tree_exiting.connect(_on_talk_target_exiting, CONNECT_ONE_SHOT)
	talk_comp.talk_target.tree_exiting.connect(_on_talk_target_exiting, CONNECT_ONE_SHOT)
	show()

	if not _is_talk_session_valid(npc_id):
		_handle_dialogue_failure(npc_id, display_plan.changes, "TALK 会话在首次对白提交前失效。")
		return
	var commit_result := talk_progress_ctrl.commit_display_plan(display_plan.changes)
	if not commit_result.succeeded:
		_handle_dialogue_failure(npc_id, display_plan.changes, commit_result.message)

# 关闭 TALK，清理专属 View 并恢复玩家移动状态。
# 形参：无。
func try_close_panel() -> SystemResult:
	if not visible:
		return SystemResult.success("交谈面板已经关闭。")
	if UiStateService.active_modal != UiStateService.ModalUi.TALK:
		return SystemResult.failure("当前模态状态不是交谈面板。")
	_cleanup_panel()
	var result := UiStateService.commit_close(UiStateService.ModalUi.TALK)
	assert(result.succeeded, "TalkPanelCtrl：清理后提交关闭失败。")
	return SystemResult.success("交谈面板已关闭。")


# 清理 View、生命周期监听、显示文本和玩家冻结。
# 形参：无。
func _cleanup_panel() -> void:
	_disconnect_targets()
	if is_instance_valid(_talk_view):
		_talk_view.teardown()
		if _talk_view.close_requested.is_connected(_on_view_close_requested):
			_talk_view.close_requested.disconnect(_on_view_close_requested)
		if _talk_view.next_dialog_requested.is_connected(_on_next_dialog_requested):
			_talk_view.next_dialog_requested.disconnect(_on_next_dialog_requested)
		if _talk_view.twigling_management_requested.is_connected(_on_twigling_management_requested):
			_talk_view.twigling_management_requested.disconnect(_on_twigling_management_requested)
		_talk_view.queue_free()
	_talk_view = null
	hide()
	_speaker_label.text = ""
	_message_label.text = ""
	if is_instance_valid(_player):
		_player.set_movement_enabled(_previous_movement_enabled)
	_player = null
	_talk_comp = null

# 断开对 TalkComp 和业务目标退出树的监听。
# 形参：无。
func _disconnect_targets() -> void:
	if is_instance_valid(_player) and _player.tree_exiting.is_connected(_on_talk_target_exiting):
		_player.tree_exiting.disconnect(_on_talk_target_exiting)
	if is_instance_valid(_talk_comp) and _talk_comp.tree_exiting.is_connected(_on_talk_target_exiting):
		_talk_comp.tree_exiting.disconnect(_on_talk_target_exiting)
	if is_instance_valid(_talk_comp) and is_instance_valid(_talk_comp.npc_source):
		if _talk_comp.npc_source.tree_exiting.is_connected(_on_talk_target_exiting):
			_talk_comp.npc_source.tree_exiting.disconnect(_on_talk_target_exiting)
	if is_instance_valid(_talk_comp) and is_instance_valid(_talk_comp.talk_target):
		if _talk_comp.talk_target.tree_exiting.is_connected(_on_talk_target_exiting):
			_talk_comp.talk_target.tree_exiting.disconnect(_on_talk_target_exiting)

# 公共关闭按钮请求关闭 TALK。
# 形参：无。
func _on_close_button_pressed() -> void:
	try_close_panel()


# 专属 TalkView 请求离开时关闭 TALK。
# 形参：无。
func _on_view_close_requested() -> void:
	try_close_panel()


# TalkComp 或业务目标失效时安全关闭并恢复玩家。
# 形参：无。
func _on_talk_target_exiting() -> void:
	if visible:
		try_close_panel()


# 响应专属 View 的下一句请求。
func _on_next_dialog_requested() -> void:
	if not is_instance_valid(_talk_comp):
		return
	var npc_id := _talk_comp.get_npc_id()
	var result := _show_next_dialogue(npc_id)
	if not result.succeeded:
		_message_label.text = result.message
		GameLog.error(GameLog.UI, "TALK 无法显示下一句对白。", {"npc_id": npc_id, "reason": result.message})


# 响应枝管家 View 的管理窗口交接请求。
func _on_twigling_management_requested(source: Node) -> void:
	var preflight := _can_handoff_to_twigling_management(source)
	if not preflight.succeeded:
		_message_label.text = preflight.message
		return

	var player := _player
	_cleanup_panel()
	var close_result := UiStateService.commit_close(UiStateService.ModalUi.TALK)
	if not close_result.succeeded:
		GameLog.error(GameLog.UI, "TALK 管理交接无法提交关闭。", {"reason": close_result.message})
		return
	var open_result := UiStateService.open_twigling_management(player, source, &"twiglings")
	if not open_result.succeeded:
		GameLog.error(GameLog.UI, "TALK 管理交接无法打开小人管理。", {"reason": open_result.message})


# 选择当前最后一条可用链并建立下一句显示计划。
func _select_dialogue_plan(npc_id: int) -> SystemResult:
	if not ConfigDb.is_loaded() or ConfigDb.npc == null:
		return SystemResult.failure("NPC 配置尚未完成加载。")
	var info := ConfigDb.npc.get_dialog(npc_id)
	if info == null:
		return SystemResult.failure("NPC %d 缺少 dialog。" % npc_id)

	var selected_chain: GlobalConfig.ChainInfo = null
	for chain: GlobalConfig.ChainInfo in info.chains:
		if talk_progress_ctrl.is_chain_completed(npc_id, chain.id):
			continue
		var condition_result := game_condition_ctrl.evaluate_all(chain.conds)
		if not condition_result.succeeded:
			return SystemResult.failure(
				"NPC %d 的 chain %d 条件不可判断：%s" % [npc_id, chain.id, condition_result.message]
			)
		if bool(condition_result.changes.get("satisfied", false)):
			selected_chain = chain
	if selected_chain == null:
		return SystemResult.failure("NPC %d 当前没有可用对话链。" % npc_id)
	return talk_progress_ctrl.build_display_plan(npc_id, selected_chain.id)


# 同步设置公共文本并提交同一显示计划。
func _show_next_dialogue(npc_id: int) -> SystemResult:
	if not _is_talk_session_valid(npc_id):
		return SystemResult.failure("TALK 会话已经失效。")
	var display_plan := _select_dialogue_plan(npc_id)
	if not display_plan.succeeded:
		return display_plan
	_message_label.text = String(display_plan.changes["text"])
	if not _is_talk_session_valid(npc_id):
		return SystemResult.failure("TALK 会话在对白提交前失效。")
	return talk_progress_ctrl.commit_display_plan(display_plan.changes)


func _is_talk_session_valid(npc_id: int) -> bool:
	return (
		visible
		and UiStateService.active_modal == UiStateService.ModalUi.TALK
		and is_instance_valid(_player)
		and is_instance_valid(_talk_comp)
		and is_instance_valid(_talk_comp.npc_source)
		and is_instance_valid(_talk_comp.talk_target)
		and _talk_comp.get_npc_id() == npc_id
	)


func _can_handoff_to_twigling_management(source: Node) -> SystemResult:
	if UiStateService.active_modal != UiStateService.ModalUi.TALK or not visible:
		return SystemResult.failure("当前 TALK 会话已经失效。")
	if not is_instance_valid(_player) or not is_instance_valid(_talk_comp):
		return SystemResult.failure("小人管理交接缺少有效玩家或 TALK 目标。")
	if not is_instance_valid(source) or source != _talk_comp.talk_target:
		return SystemResult.failure("小人管理交接来源无效。")
	if not source is TwigStewardCtrl:
		return SystemResult.failure("只有枝管家可以打开小人管理。")
	return SystemResult.success("可以交接到小人管理。")


func _reject_open(npc_id: int, reason: String) -> void:
	GameLog.error(GameLog.UI, "TALK 首次对白准备失败。", {"npc_id": npc_id, "reason": reason})
	if UiStateService.active_modal == UiStateService.ModalUi.TALK:
		var close_result := UiStateService.commit_close(UiStateService.ModalUi.TALK)
		assert(close_result.succeeded, "TalkPanelCtrl：首次对白失败后无法关闭 TALK。")


func _handle_dialogue_failure(npc_id: int, plan: Dictionary, reason: String) -> void:
	GameLog.error(GameLog.UI, "TALK 对白提交失败。", {
		"npc_id": npc_id,
		"chain_id": plan.get("chain_id", -1),
		"dialog_id": plan.get("dialog_id", -1),
		"reason": reason,
	})
	if visible and UiStateService.active_modal == UiStateService.ModalUi.TALK:
		try_close_panel()
