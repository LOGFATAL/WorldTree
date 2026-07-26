extends OpenTargetComp
class_name TaskBoardComp

# 任务布告栏的设施身份；任务数据仍由 Main 中唯一 TwiglingTaskCtrl 持有。
@export var facility_comp: FacilityComp = null


# 节点就绪时验证布告栏设施身份装配。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(facility_comp), "TaskBoardComp：缺少 FacilityComp。")
	assert(facility_comp.is_valid_facility(), "TaskBoardComp：设施身份无效。")


# 无副作用检查玩家、动作目标、设施身份和模态状态。
# ctx：已经解析为 OPEN 的布告栏交互上下文。
func can_open(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not ctx.actor is PlayerCtrl or ctx.action_target != self:
		return SystemResult.failure("任务布告栏缺少有效打开上下文。")
	if not is_instance_valid(facility_comp) or not facility_comp.is_valid_facility() or facility_comp.level <= 0:
		return SystemResult.failure("任务布告栏当前不可用。")
	if UiStateService.active_modal != UiStateService.ModalUi.NONE:
		return SystemResult.failure("当前已有模态界面打开。")
	return SystemResult.success("可以打开任务布告栏。")


# 请求 UiStateService 打开独立任务布告栏面板。
# ctx：已经解析为 OPEN 的布告栏交互上下文。
func request_open(ctx: InteractionCtx) -> SystemResult:
	var validation := can_open(ctx)
	if not validation.succeeded:
		return validation
	return UiStateService.open_twigling_management(ctx.actor as PlayerCtrl, self, &"tasks")
