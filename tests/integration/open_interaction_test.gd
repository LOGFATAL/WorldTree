extends Node

# 净水器主交互到设施面板状态服务的集成测试。

# 净水器与玩家测试场景。
@onready var _purifier: Node2D = $SimplePurifier
@onready var _player: PlayerController = $Player

# 测试期间收到的设施面板打开上下文。
var _opened_context: InteractionCtx = null

# 测试期间收到的设施面板关闭次数。
var _close_request_count: int = 0


# 执行净水器 OPEN 动作、上下文传递和关闭清理验收。
# 形参：无。
func _ready() -> void:
	UiStateService.close_facility_panel()
	UiStateService.facility_panel_open_requested.connect(_on_facility_panel_open_requested)
	UiStateService.facility_panel_close_requested.connect(_on_facility_panel_close_requested)

	var interactable := _purifier.get_node("MainInteractable") as InteractableComp
	var processing := _purifier.get_node("ProcessingComp") as ProcessingComp
	if not _expect(interactable != null and processing != null, "净水器测试场景缺少正式交互组件或加工组件。"):
		return

	var result := interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)
	if not _expect(result.succeeded, "净水器 PRIMARY 交互应该成功解析并执行 OPEN 动作。"):
		return
	if not _expect(UiStateService.is_facility_panel_open(), "OPEN 动作执行后设施面板状态应该为已打开。"):
		return
	if not _expect(_opened_context != null and _opened_context == UiStateService.active_context, "打开信号和状态服务应该持有同一个交互上下文。"):
		return
	if not _expect(_opened_context.facility_id == 1001 and _opened_context.act == GlobalConfig.InteractAct.OPEN, "打开上下文应该包含净水器 ID 和 OPEN 动作。"):
		return
	if not _expect(_opened_context.actor == _player and _opened_context.action_target == processing, "打开上下文应该保留玩家和净水器加工组件引用。"):
		return

	UiStateService.close_facility_panel()
	if not _expect(not UiStateService.is_facility_panel_open() and UiStateService.active_context == null, "关闭设施面板后应该清理活动上下文。"):
		return
	if not _expect(_close_request_count == 1, "关闭设施面板应该发出一次关闭请求。"):
		return

	print("[WorldTreeTest] open interaction passed")
	get_tree().quit(0)


# 记录设施面板打开请求携带的上下文。
# ctx：UiStateService 发出的活动交互上下文。
func _on_facility_panel_open_requested(ctx: InteractionCtx) -> void:
	_opened_context = ctx


# 记录设施面板关闭请求次数。
# 形参：无。
func _on_facility_panel_close_requested() -> void:
	_close_request_count += 1


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
