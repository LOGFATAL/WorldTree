extends OpenTargetComp
class_name FacilityUiComp

# 当前设施的身份组件，用于查询名称和设施配置。
@export var facility_comp: FacilityComp = null

# 当前设施打开时需要加载到 DetailHost 的具体视图场景。
@export var detail_scene: PackedScene = null

# 具体视图需要绑定的运行时目标，例如 ProcessingComp 或 WorldTreeCtrl。
@export var detail_target: Node = null


# 节点就绪时验证设施界面装配引用。
# 形参：无。
func _ready() -> void:
	assert(facility_comp != null, "FacilityUiComp：缺少 FacilityComp。")
	assert(detail_scene != null, "FacilityUiComp：缺少 detail_scene。")
	assert(detail_target != null, "FacilityUiComp：缺少 detail_target。")


# 无副作用检查设施详情面板所需玩家、装配和模态状态。
# ctx：已经解析为 OPEN 的设施交互上下文。
func can_open(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not ctx.actor is PlayerCtrl or ctx.action_target != self:
		return SystemResult.failure("设施界面缺少有效打开上下文。")
	if not is_instance_valid(facility_comp) or not facility_comp.is_valid_facility() or facility_comp.level <= 0:
		return SystemResult.failure("设施当前不可用。")
	if detail_scene == null or not is_instance_valid(detail_target):
		return SystemResult.failure("设施界面装配不完整。")
	var player := ctx.actor as PlayerCtrl
	if not is_instance_valid(player.item_container):
		return SystemResult.failure("设施界面缺少有效玩家背包。")
	if UiStateService.active_modal != UiStateService.ModalUi.NONE:
		return SystemResult.failure("当前已有模态界面打开。")
	return SystemResult.success("可以打开设施界面。")


# 请求 UiStateService 打开公共设施详情面板。
# ctx：已经解析为 OPEN 的设施交互上下文。
func request_open(ctx: InteractionCtx) -> SystemResult:
	var validation := can_open(ctx)
	if not validation.succeeded:
		return validation
	return UiStateService.open_facility_panel(ctx)
