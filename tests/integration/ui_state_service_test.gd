extends Node

# 模态 UI 状态、打开冲突、类型安全关闭和恢复转换集成测试。

# 测试使用的真实玩家。
@onready var _player: PlayerCtrl = $Player

# 测试使用的交互目标。
@onready var _target: Node = $Target

# 测试使用的动作目标。
@onready var _action_target: Node = $ActionTarget

# 收到的模态状态变化次数。
var _modal_change_count: int = 0

# 最近收到的玩家面板恢复标记。
var _last_reuse_item_session: bool = false

# 最近收到的设施面板上下文。
var _opened_context: InteractionCtx = null

# 最近收到的小人管理打开参数。
var _opened_management_player: PlayerCtrl = null
var _opened_management_source: Node = null
var _opened_management_tab: StringName = &""


# 验证全部模态状态转换和失败原子性。
func _ready() -> void:
	_reset_state()
	UiStateService.active_modal_changed.connect(_on_active_modal_changed)
	UiStateService.player_panel_open_requested.connect(_on_player_panel_open_requested)
	UiStateService.facility_panel_open_requested.connect(_on_facility_panel_open_requested)
	UiStateService.twigling_management_open_requested.connect(_on_twigling_management_open_requested)

	var source := FacilityComp.new()
	source.facility_id = 11000
	source.instance_id = &"test_0001"
	var ctx := InteractionCtx.new(
		_player,
		_target,
		_action_target,
		source,
		source.get_interaction_object_id(),
		source.get_interaction_instance_id(),
		&"main",
		GlobalConfig.InteractCmd.PRIMARY
	)
	var player_opened := UiStateService.open_player_panel(_player)
	if not _expect(
		player_opened.succeeded and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL,
		"NONE 应该能够打开玩家面板。"
	):
		return
	if not _expect(UiStateService.active_player == _player and UiStateService.active_context == null, "玩家面板状态引用错误。"):
		return

	var blocked_facility := UiStateService.open_facility_panel(ctx)
	if not _expect(
		not blocked_facility.succeeded and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL,
		"玩家面板打开时必须拒绝设施面板。"
	):
		return
	var wrong_close := UiStateService.commit_close(UiStateService.ModalUi.FACILITY)
	if not _expect(not wrong_close.succeeded and UiStateService.active_player == _player, "错误类型关闭不能修改当前状态。"):
		return
	if not _expect(UiStateService.commit_close(UiStateService.ModalUi.PLAYER_PANEL).succeeded, "玩家面板应该能够提交关闭。"):
		return

	var facility_opened := UiStateService.open_facility_panel(ctx)
	if not _expect(
		facility_opened.succeeded and UiStateService.active_modal == UiStateService.ModalUi.FACILITY,
		"NONE 应该能够打开设施面板。"
	):
		return
	if not _expect(
		UiStateService.active_player == _player and UiStateService.active_context == ctx and _opened_context == ctx,
		"设施面板状态引用错误。"
	):
		return
	var blocked_player := UiStateService.open_player_panel(_player)
	if not _expect(not blocked_player.succeeded and UiStateService.active_context == ctx, "设施面板打开时普通玩家面板请求必须失败。"):
		return

	var recovered := UiStateService.recover_facility_to_player_panel()
	if not _expect(
		recovered.succeeded and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL,
		"设施面板应该能够进入玩家面板恢复模式。"
	):
		return
	if not _expect(
		UiStateService.active_player == _player
		and UiStateService.active_context == null
		and _last_reuse_item_session,
		"恢复模式必须保留玩家并清理设施上下文。"
	):
		return
	if not _expect(UiStateService.commit_close(UiStateService.ModalUi.PLAYER_PANEL).succeeded, "恢复模式玩家面板应该能够关闭。"):
		return
	if not _expect(not UiStateService.recover_facility_to_player_panel().succeeded, "NONE 状态不能进入恢复模式。"):
		return
	if not _expect(not UiStateService.commit_close(UiStateService.ModalUi.NONE).succeeded, "关闭请求不能使用 NONE。"):
		return

	var board := TaskBoardComp.new()
	var board_opened := UiStateService.open_twigling_management(_player, board, &"tasks")
	if not _expect(
		board_opened.succeeded and UiStateService.active_modal == UiStateService.ModalUi.TWIGLING_MANAGEMENT,
		"NONE 应该能够打开任务布告栏。"
	):
		return
	var management_context_valid := _opened_management_player == _player and _opened_management_source == board
	management_context_valid = management_context_valid and _opened_management_tab == &"tasks"
	if not _expect(management_context_valid and UiStateService.active_context == null, "小人管理打开参数错误。"):
		return
	if not _expect(UiStateService.commit_close(UiStateService.ModalUi.TWIGLING_MANAGEMENT).succeeded, "任务布告栏应该能够提交关闭。"):
		return
	if not _expect(_modal_change_count == 7, "完整测试应该产生七次有效模态状态变化。"):
		return

	print("[WorldTreeTest] ui state service passed")
	get_tree().quit(0)


# 把测试开始前残留状态恢复为 NONE。
func _reset_state() -> void:
	if not UiStateService.is_modal_open():
		return
	var result := UiStateService.commit_close(UiStateService.active_modal)
	assert(result.succeeded, "UiStateServiceTest：测试初始化时清理状态失败。")


# 记录模态状态变化次数。
# _previous：变化前状态；_current：变化后状态。
func _on_active_modal_changed(_previous: UiStateService.ModalUi, _current: UiStateService.ModalUi) -> void:
	_modal_change_count += 1


# 记录玩家面板打开请求是否要求复用会话。
# _player_value：请求绑定的玩家；reuse_item_session：是否复用现有物品会话。
func _on_player_panel_open_requested(_player_value: PlayerCtrl, reuse_item_session: bool) -> void:
	_last_reuse_item_session = reuse_item_session


# 记录设施面板打开请求携带的上下文。
# ctx：当前设施交互上下文。
func _on_facility_panel_open_requested(ctx: InteractionCtx) -> void:
	_opened_context = ctx


# 记录小人管理打开请求携带的来源和初始页签。
func _on_twigling_management_open_requested(player: PlayerCtrl, source: Node, initial_tab: StringName) -> void:
	_opened_management_player = player
	_opened_management_source = source
	_opened_management_tab = initial_tab


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
