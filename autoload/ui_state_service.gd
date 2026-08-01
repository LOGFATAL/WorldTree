extends Node

# 全局模态 UI 状态服务：独占当前面板类型、玩家和交互上下文，并发布打开请求。

# 同一时刻最多存在一个的正式模态界面类型。
enum ModalUi {
	# 当前没有模态界面。
	NONE,

	# 玩家背包面板。
	PLAYER_PANEL,

	# 设施操作面板。
	FACILITY,

	# NPC 交谈面板。
	TALK,

	# 任务布告栏面板。
	TWIGLING_MANAGEMENT,

	# 小人详情面板。
	TWIGLING_DETAIL,
}

# 当前模态界面发生变化时发出。
signal active_modal_changed(previous: ModalUi, current: ModalUi)

# 请求打开玩家面板时发出。
signal player_panel_open_requested(player: PlayerCtrl, reuse_item_session: bool)

# 请求打开设施面板时发出。
signal facility_panel_open_requested(ctx: InteractionCtx)

# 请求打开公共交谈面板时发出。
signal talk_panel_open_requested(ctx: InteractionCtx)

# 请求打开任务布告栏面板时发出。
signal twigling_management_open_requested(player: PlayerCtrl, source: Node, initial_tab: StringName)

# 请求打开小人详情面板时发出。
signal twigling_detail_open_requested(ctx: InteractionCtx)

# 当前打开的模态界面。
var active_modal: ModalUi = ModalUi.NONE

# 当前模态界面绑定的玩家。
var active_player: PlayerCtrl = null

# 当前设施面板使用的交互上下文。
var active_context: InteractionCtx = null


# 请求打开玩家面板。
# player：需要显示背包并被冻结的玩家。
func open_player_panel(player: PlayerCtrl) -> SystemResult:
	if not is_instance_valid(player) or not is_instance_valid(player.item_container):
		return SystemResult.failure("玩家面板缺少有效玩家背包。")
	if active_modal != ModalUi.NONE:
		return SystemResult.failure("当前已有模态界面打开。")

	var previous := active_modal
	active_modal = ModalUi.PLAYER_PANEL
	active_player = player
	active_context = null
	active_modal_changed.emit(previous, active_modal)
	player_panel_open_requested.emit(player, false)
	return SystemResult.success("打开玩家面板。")


# 请求打开设施面板。
# ctx：包含玩家和设施界面目标的交互上下文。
func open_facility_panel(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not is_instance_valid(ctx.actor) or not is_instance_valid(ctx.action_target):
		return SystemResult.failure("设施界面缺少有效上下文。")

	var player := ctx.actor as PlayerCtrl
	if player == null or not is_instance_valid(player.item_container):
		return SystemResult.failure("设施界面缺少有效玩家背包。")
	if active_modal != ModalUi.NONE:
		return SystemResult.failure("当前已有模态界面打开。")

	var previous := active_modal
	active_modal = ModalUi.FACILITY
	active_player = player
	active_context = ctx
	active_modal_changed.emit(previous, active_modal)
	facility_panel_open_requested.emit(ctx)
	return SystemResult.success("打开设施界面。")


# 请求打开 TALK 模态面板。
# ctx：包含 Player、TalkComp 和说话者身份的交互上下文。
func open_talk_panel(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not ctx.actor is PlayerCtrl or not ctx.action_target is TalkComp:
		return SystemResult.failure("交谈界面缺少有效上下文。")
	if active_modal != ModalUi.NONE:
		return SystemResult.failure("当前已有模态界面打开。")

	var npc_source := ctx.source_comp as NpcInteractionSourceComp
	var actor := npc_source.actor_ctrl as NpcActorCtrl if is_instance_valid(npc_source) else null
	var schedule := actor.get_schedule_ctrl() if is_instance_valid(actor) else null
	if is_instance_valid(actor):
		if not is_instance_valid(schedule):
			return SystemResult.failure("动态 NPC 尚未绑定日程服务。")
		var service_validation := schedule.call("can_acquire_service", npc_source.npc_id, &"TALK") as SystemResult
		if not service_validation.succeeded:
			return service_validation
	var previous := active_modal
	active_modal = ModalUi.TALK
	active_player = ctx.actor as PlayerCtrl
	active_context = ctx
	if is_instance_valid(schedule):
		var acquire := schedule.call("try_acquire_service", npc_source.npc_id, &"TALK") as SystemResult
		if not acquire.succeeded:
			active_modal = previous
			active_player = null
			active_context = null
			return acquire
	active_modal_changed.emit(previous, active_modal)
	talk_panel_open_requested.emit(ctx)
	return SystemResult.success("打开交谈界面。")


# 请求打开小人统一管理模态面板。
# ctx：包含 Player 和 TaskBoardComp 的交互上下文。
func open_twigling_management(player: PlayerCtrl, source: Node, initial_tab: StringName) -> SystemResult:
	if not is_instance_valid(player) or not is_instance_valid(source):
		return SystemResult.failure("小人管理缺少有效玩家或入口。")
	if initial_tab not in [&"tasks", &"twiglings"]:
		return SystemResult.failure("小人管理初始页签无效。")
	if active_modal != ModalUi.NONE:
		return SystemResult.failure("当前已有模态界面打开。")

	var previous := active_modal
	active_modal = ModalUi.TWIGLING_MANAGEMENT
	active_player = player
	active_context = null
	active_modal_changed.emit(previous, active_modal)
	twigling_management_open_requested.emit(player, source, initial_tab)
	return SystemResult.success("打开小人管理。")


# 请求打开 TWIGLING_DETAIL 模态面板。
# ctx：包含 Player 和 TwiglingDetailComp 的交互上下文。
func open_twigling_detail(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not ctx.actor is PlayerCtrl or not ctx.action_target is TwiglingDetailComp:
		return SystemResult.failure("小人详情缺少有效上下文。")
	if active_modal != ModalUi.NONE:
		return SystemResult.failure("当前已有模态界面打开。")

	var previous := active_modal
	active_modal = ModalUi.TWIGLING_DETAIL
	active_player = ctx.actor as PlayerCtrl
	active_context = ctx
	active_modal_changed.emit(previous, active_modal)
	twigling_detail_open_requested.emit(ctx)
	return SystemResult.success("打开小人详情。")


# 在面板完成安全清理后提交关闭状态。
# expected：发起关闭的面板类型。
func commit_close(expected: ModalUi) -> SystemResult:
	if expected == ModalUi.NONE:
		return SystemResult.failure("关闭请求不能使用 NONE。")
	if active_modal != expected:
		return SystemResult.failure("关闭请求与当前模态界面不匹配。")

	var previous := active_modal
	var previous_context := active_context
	active_modal = ModalUi.NONE
	active_player = null
	active_context = null
	if expected == ModalUi.TALK:
		var release := _release_talk_service(previous_context)
		if not release.succeeded:
			GameLog.error(GameLog.UI, "TALK 关闭时 NPC 服务 owner 清理失败。", {
				"reason": release.message,
			})
	active_modal_changed.emit(previous, active_modal)
	return SystemResult.success("模态界面已关闭。")


# 把失效设施面板转换为玩家面板恢复模式。
func recover_facility_to_player_panel() -> SystemResult:
	if active_modal != ModalUi.FACILITY:
		return SystemResult.failure("只有设施面板可以进入玩家面板恢复模式。")
	if not is_instance_valid(active_player):
		return SystemResult.failure("恢复模式缺少有效玩家。")

	var previous := active_modal
	active_modal = ModalUi.PLAYER_PANEL
	active_context = null
	active_modal_changed.emit(previous, active_modal)
	player_panel_open_requested.emit(active_player, true)
	return SystemResult.success("已进入玩家面板恢复模式。")


# 判断当前是否存在模态界面。
func is_modal_open() -> bool:
	return active_modal != ModalUi.NONE


# 静默清理单局模态状态和运行时节点引用。
# 形参：无。
func reset_session_state() -> void:
	var previous_context := active_context
	active_modal = ModalUi.NONE
	active_player = null
	active_context = null
	var actor := _get_dynamic_npc_actor(previous_context)
	if is_instance_valid(actor):
		var schedule := actor.get_schedule_ctrl()
		if is_instance_valid(schedule):
			schedule.call("reset_service_owners", false)


func _release_talk_service(ctx: InteractionCtx) -> SystemResult:
	var actor := _get_dynamic_npc_actor(ctx)
	if not is_instance_valid(actor):
		return SystemResult.success("固定 NPC 没有动态服务 owner。")
	var schedule := actor.get_schedule_ctrl()
	if not is_instance_valid(schedule):
		return SystemResult.failure("动态 NPC 日程服务已经失效。")
	var npc_source := ctx.source_comp as NpcInteractionSourceComp
	if not bool(schedule.call("is_service_owned_by", npc_source.npc_id, &"TALK")):
		return SystemResult.success("动态 NPC TALK owner 已经清理。")
	return schedule.call("release_service", npc_source.npc_id, &"TALK") as SystemResult


func _get_dynamic_npc_actor(ctx: InteractionCtx) -> NpcActorCtrl:
	if ctx == null:
		return null
	var npc_source := ctx.source_comp as NpcInteractionSourceComp
	if not is_instance_valid(npc_source):
		return null
	return npc_source.actor_ctrl as NpcActorCtrl
