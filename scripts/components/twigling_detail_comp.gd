extends OpenTargetComp
class_name TwiglingDetailComp

# 小人详情 OPEN 目标；知识和跟学状态仍由领域控制器持有。

@export var twigling_ctrl: TwiglingCtrl = null


# 节点就绪时验证详情目标。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(twigling_ctrl), "TwiglingDetailComp：缺少 TwiglingCtrl。")


# 无副作用检查玩家、小人和模态状态。
# ctx：已经解析为 OPEN 的小人交互上下文。
func can_open(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not ctx.actor is PlayerCtrl or ctx.action_target != self:
		return SystemResult.failure("小人详情缺少有效打开上下文。")
	if not is_instance_valid(twigling_ctrl) or not twigling_ctrl.is_high_fidelity_active():
		return SystemResult.failure("小人当前不可查看。")
	if UiStateService.active_modal != UiStateService.ModalUi.NONE:
		return SystemResult.failure("当前已有模态界面打开。")
	return SystemResult.success("可以打开小人详情。")


# 请求 UiStateService 打开独立小人详情面板。
# ctx：已经通过预检的小人 OPEN 上下文。
func request_open(ctx: InteractionCtx) -> SystemResult:
	var validation := can_open(ctx)
	if not validation.succeeded:
		return validation
	return UiStateService.open_twigling_detail(ctx)
