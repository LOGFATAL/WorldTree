extends OpenTargetComp
class_name FacilityUiComp

# 聚合后的设施状态摘要可能变化时发出。
signal facility_status_changed()

# 当前设施的身份组件，用于查询名称和设施配置。
@export var facility_comp: FacilityComp = null

# 当前设施打开时需要加载到 DetailHost 的具体视图场景。
@export var detail_scene: PackedScene = null

# 具体视图需要绑定的运行时目标，例如 ProcessingComp 或 WorldTreeCtrl。
@export var detail_target: Node = null

# 世界空间中设施顶部状态条的显式锚点。
@export var status_ui_anchor: Marker2D = null

# 参与公共摘要选择的显式领域来源，不扫描设施子树。
@export var status_sources: Array[Node] = []


# 节点就绪时验证设施界面装配引用。
# 形参：无。
func _ready() -> void:
	assert(facility_comp != null, "FacilityUiComp：缺少 FacilityComp。")
	assert(detail_scene != null, "FacilityUiComp：缺少 detail_scene。")
	assert(detail_target != null, "FacilityUiComp：缺少 detail_target。")
	assert(status_ui_anchor != null, "FacilityUiComp：缺少 status_ui_anchor。")
	assert(_belongs_to_facility_root(status_ui_anchor), "FacilityUiComp：status_ui_anchor 必须属于同一设施。")

	for source: Node in status_sources:
		assert(_is_valid_status_source(source), "FacilityUiComp：状态来源装配无效。")
		source.facility_status_changed.connect(_on_status_source_changed)
		source.tree_exiting.connect(_on_status_dependency_tree_exiting, CONNECT_ONE_SHOT)
	facility_comp.level_changed.connect(_on_facility_level_changed)
	status_ui_anchor.tree_exiting.connect(_on_status_dependency_tree_exiting, CONNECT_ONE_SHOT)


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


# 每次从显式领域来源重建并返回最高优先级的独立摘要。
func get_facility_status_summary() -> FacilityStatusSummary:
	if not is_instance_valid(facility_comp) or facility_comp.level <= 0:
		return null

	var candidates: Array[FacilityStatusSummary] = []
	for source: Node in status_sources:
		if not _is_valid_status_source(source):
			GameLog.error(GameLog.UI, "设施状态来源在运行时失效。", {"facility_ui": get_path()})
			return FacilityStatusSummary.new()
		var candidate := source.call("get_facility_status_summary") as FacilityStatusSummary
		if candidate == null:
			continue
		if not candidate.is_valid():
			GameLog.error(GameLog.UI, "设施状态来源返回无效摘要。", {
				"facility_ui": get_path(),
				"source": source.get_path(),
			})
			return FacilityStatusSummary.new()
		candidates.append(candidate.duplicate_summary())

	candidates.append(FacilityStatusSummary.new(
		FacilityStatusSummary.AVAILABLE,
		0,
		FacilityStatusSummary.Severity.NORMAL
	))
	candidates.sort_custom(_is_higher_status)
	return candidates[0].duplicate_summary()


# 请求 UiStateService 打开公共设施详情面板。
# ctx：已经解析为 OPEN 的设施交互上下文。
func request_open(ctx: InteractionCtx) -> SystemResult:
	var validation := can_open(ctx)
	if not validation.succeeded:
		return validation
	return UiStateService.open_facility_panel(ctx)


# 判断节点是否位于当前设施组合根下。
func _belongs_to_facility_root(node: Node) -> bool:
	var facility_root := get_parent()
	return is_instance_valid(facility_root) and is_instance_valid(node) and facility_root.is_ancestor_of(node)


# 验证状态来源的节点归属、查询方法和通知信号。
func _is_valid_status_source(source: Node) -> bool:
	return (
		_belongs_to_facility_root(source)
		and source.has_method("get_facility_status_summary")
		and source.has_signal("facility_status_changed")
	)


# 状态候选按 priority 降序、code 升序稳定排列。
func _is_higher_status(left: FacilityStatusSummary, right: FacilityStatusSummary) -> bool:
	if left.priority != right.priority:
		return left.priority > right.priority
	return String(left.code) < String(right.code)


# 领域来源通知后转发设施级摘要变化。
func _on_status_source_changed() -> void:
	facility_status_changed.emit()


# 设施等级成为最终值后转发身份与摘要变化。
func _on_facility_level_changed(_previous_level: int, _current_level: int) -> void:
	facility_status_changed.emit()


# anchor 或来源退出树时让当前 UI 立即重新查询并安全解绑。
func _on_status_dependency_tree_exiting() -> void:
	facility_status_changed.emit()
