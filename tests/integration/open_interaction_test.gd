extends Node

# 净水器主交互到设施面板状态服务的集成测试。

# 净水器与玩家测试场景。
@onready var _purifier: Node2D = $SimplePurifier
@onready var _player: PlayerCtrl = $Player
@onready var _task_board: Node2D = $TaskBoard

# 测试期间收到的设施面板打开上下文。
var _opened_context: InteractionCtx = null

# 测试期间收到的模态状态变化次数。
var _modal_change_count: int = 0

# 测试期间收到的小人管理来源和初始页签。
var _management_source: Node = null
var _management_tab: StringName = &""


# 执行净水器 OPEN 动作、上下文传递和关闭清理验收。
# 形参：无。
func _ready() -> void:
	if UiStateService.is_modal_open():
		var reset_result := UiStateService.commit_close(UiStateService.active_modal)
		assert(reset_result.succeeded, "OpenInteractionTest：测试初始化时清理模态状态失败。")
	UiStateService.facility_panel_open_requested.connect(_on_facility_panel_open_requested)
	UiStateService.active_modal_changed.connect(_on_active_modal_changed)
	UiStateService.twigling_management_open_requested.connect(_on_twigling_management_open_requested)

	var interactable := _purifier.get_node("MainInteractable") as InteractableComp
	var processing := _purifier.get_node("ProcessingComp") as ProcessingComp
	var facility_ui := _purifier.get_node("FacilityUiComp") as FacilityUiComp
	if not _expect(interactable != null and processing != null and facility_ui != null, "净水器测试场景缺少交互、加工或界面装配组件。"):
		return

	var result := interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(result.succeeded, "净水器 PRIMARY 交互应该成功解析并执行 OPEN 动作。"):
		return
	if not _expect(UiStateService.active_modal == UiStateService.ModalUi.FACILITY, "OPEN 动作执行后应该进入设施模态状态。"):
		return
	if not _expect(_opened_context != null and _opened_context == UiStateService.active_context, "打开信号和状态服务应该持有同一个交互上下文。"):
		return
	var is_purifier_open := (
		_opened_context.get_object_kind() == GlobalConfig.ObjectKind.FACILITY
		and _opened_context.object_id == 11000
		and _opened_context.act == GlobalConfig.InteractAct.OPEN
	)
	if not _expect(is_purifier_open, "打开上下文应该包含设施领域、净水器 ID 和 OPEN 动作。"):
		return
	var keeps_targets := _opened_context.actor == _player and _opened_context.action_target == facility_ui
	if not _expect(keeps_targets, "打开上下文应该保留玩家和设施界面装配组件引用。"):
		return
	var routes_processing := facility_ui.detail_target == processing and facility_ui.detail_scene != null
	if not _expect(routes_processing, "FacilityUiComp 应该把 ProcessingView 路由到净水器加工组件。"):
		return

	var closed := UiStateService.commit_close(UiStateService.ModalUi.FACILITY)
	var closed_cleanly := closed.succeeded and UiStateService.active_modal == UiStateService.ModalUi.NONE
	closed_cleanly = closed_cleanly and UiStateService.active_context == null
	if not _expect(closed_cleanly, "关闭设施面板后应该清理活动上下文。"):
		return
	if not _expect(_modal_change_count == 2, "打开和关闭设施面板应该各发出一次模态状态变化。"):
		return

	var board_interactable := _task_board.get_node("MainInteractable") as InteractableComp
	var board_comp := _task_board.get_node("TaskBoardComp") as TaskBoardComp
	var board_result := board_interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(board_result.succeeded, "任务布告栏应该通过同一个 OPEN Handler 打开。"):
		return
	if not _expect(UiStateService.active_modal == UiStateService.ModalUi.TWIGLING_MANAGEMENT, "布告栏 OPEN 应进入小人管理模态。"):
		return
	if not _expect(_management_source == board_comp and _management_tab == &"tasks", "布告栏管理入口参数错误。"):
		return
	if not _expect(UiStateService.commit_close(UiStateService.ModalUi.TWIGLING_MANAGEMENT).succeeded, "任务布告栏应该能够关闭。"):
		return
	if not _expect(_modal_change_count == 4, "两种 OPEN 目标各自打开和关闭应该产生四次状态变化。"):
		return
	var invalid_ctx := InteractionCtx.new(
		_player,
		board_interactable,
		Node.new(),
		_task_board.get_node("FacilityComp") as FacilityComp,
		11003,
		&"facility_11003_0001",
		&"main",
		GlobalConfig.InteractCmd.PRIMARY
	)
	if not _expect(not OpenHandler.new().can_execute(invalid_ctx).succeeded, "非 OpenTargetComp 必须被统一 OPEN Handler 拒绝。"):
		return

	print("[WorldTreeTest] open interaction passed")
	get_tree().quit(0)


# 记录设施面板打开请求携带的上下文。
# ctx：UiStateService 发出的活动交互上下文。
func _on_facility_panel_open_requested(ctx: InteractionCtx) -> void:
	_opened_context = ctx


# 记录任务布告栏发起的小人管理打开请求。
func _on_twigling_management_open_requested(_player: PlayerCtrl, source: Node, initial_tab: StringName) -> void:
	_management_source = source
	_management_tab = initial_tab


# 记录模态状态变化次数。
# _previous：变化前的模态状态；_current：变化后的模态状态。
func _on_active_modal_changed(_previous: UiStateService.ModalUi, _current: UiStateService.ModalUi) -> void:
	_modal_change_count += 1


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
