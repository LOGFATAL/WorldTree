extends Node
class_name FacilityRepairComp

# 设施修复组件：协调 Lv0 到 Lv1 的材料事务、存储装配、视觉和交互切换。
# 它不执行设施修复后的加工、传送或界面功能。

# 修复状态完成提交后发出。
# previous_level：修复前等级，当前固定为 0。
# current_level：修复后等级，当前固定为 1。
signal repair_completed(previous_level: int, current_level: int)

# 第一版修复的固定目标等级。
const REPAIR_TARGET_LEVEL: int = 1

# 当前破损设施的身份组件。
@export var facility_comp: FacilityComp = null

# 修复前后复用的交互区域。
@export var interactable_comp: InteractableComp = null

# 设施处于 Lv0 时显示的视觉节点。
@export var broken_visual: CanvasItem = null

# 设施处于 Lv1 及以上时显示的视觉节点。
@export var active_visual: CanvasItem = null

# RepairOverlay 跟随的世界坐标锚点。
@export var repair_ui_anchor: Marker2D = null

# 修复完成后交互区域使用的位置键。
@export var main_slot: StringName = &"main"

# 修复完成后交互区域交给正式动作使用的目标组件。
@export var main_action_target: Node = null

# 修复提交前需要一起预检并应用的设施存储装配器。
@export var storage_binders: Array[FacilityStorageBinder] = []


# 节点就绪时验证场景装配并根据当前等级同步派生状态。
# 形参：无。
func _ready() -> void:
	assert(facility_comp != null, "FacilityRepairComp：缺少 FacilityComp。")
	assert(interactable_comp != null, "FacilityRepairComp：缺少 InteractableComp。")
	assert(broken_visual != null, "FacilityRepairComp：缺少 broken_visual。")
	assert(active_visual != null, "FacilityRepairComp：缺少 active_visual。")
	assert(repair_ui_anchor != null, "FacilityRepairComp：缺少 repair_ui_anchor。")
	assert(not main_slot.is_empty(), "FacilityRepairComp：main_slot 不能为空。")
	assert(main_action_target != null, "FacilityRepairComp：缺少 main_action_target。")

	for binder: FacilityStorageBinder in storage_binders:
		assert(binder != null, "FacilityRepairComp：storage_binders 包含空引用。")
		assert(binder.facility_comp == facility_comp, "FacilityRepairComp：Binder 必须属于同一设施。")

	sync_from_level()


# 根据 FacilityComp.level 同步视觉、交互位置和动作目标，不执行材料事务。
# 形参：无。
func sync_from_level() -> void:
	if facility_comp.level == 0:
		broken_visual.visible = true
		active_visual.visible = false
		interactable_comp.slot = &"repair"
		interactable_comp.action_target = self
		return

	_apply_active_state()


# 返回当前 Lv0 到 Lv1 的修复材料快照；配置不可用时返回空数组。
# 形参：无。
func get_repair_costs() -> Array[ItemStack]:
	var info := ConfigDb.facility.get_upgrade_info(facility_comp.facility_id, REPAIR_TARGET_LEVEL)
	if info == null or info.conds.is_empty():
		return []

	var totals: Dictionary[int, int] = {}
	for condition: GlobalConfig.Condition in info.conds:
		if (
			condition.type != GlobalConfig.CondType.ITEM
			or condition.opt != GlobalConfig.CondOpt.CONSUME
			or condition.target_id <= 0
			or condition.target_value <= 0
		):
			return []
		totals[condition.target_id] = totals.get(condition.target_id, 0) + condition.target_value

	var item_ids: Array[int] = []
	for item_id: int in totals:
		item_ids.append(item_id)
	item_ids.sort()

	var costs: Array[ItemStack] = []
	for item_id: int in item_ids:
		costs.append(ItemStack.new(item_id, totals[item_id]))
	return costs


# 无副作用检查当前玩家背包能否完整完成 Lv0 到 Lv1 修复。
# player_items：准备支付全部修复材料的玩家背包。
func can_repair(player_items: ItemContainerComp) -> SystemResult:
	if not is_instance_valid(player_items):
		return SystemResult.failure("找不到玩家背包。")
	if facility_comp.level != 0:
		return SystemResult.failure("当前设施不需要修复。")

	var costs := get_repair_costs()
	if costs.is_empty():
		return SystemResult.failure("当前设施缺少有效修复配置。")
	if not player_items.can_remove_items(costs):
		return SystemResult.failure("修复材料不足。")

	for binder: FacilityStorageBinder in storage_binders:
		if not binder.can_apply_level(REPAIR_TARGET_LEVEL):
			return SystemResult.failure("当前设施的启用配置不可用。")

	return SystemResult.success("可以修复当前设施。")


# 重新预检并同步提交扣料、存储、视觉、交互和等级变化。
# player_items：支付全部修复材料的玩家背包。
func try_repair(player_items: ItemContainerComp) -> SystemResult:
	var validation := can_repair(player_items)
	if not validation.succeeded:
		return validation

	var costs := get_repair_costs()
	var removed := player_items.try_remove_items(costs)
	assert(removed, "FacilityRepairComp：预检通过后修复材料扣除失败。")

	for binder: FacilityStorageBinder in storage_binders:
		binder.apply_level(REPAIR_TARGET_LEVEL)

	var previous_level := facility_comp.level
	_apply_active_state()
	facility_comp.set_level(REPAIR_TARGET_LEVEL)
	repair_completed.emit(previous_level, facility_comp.level)

	var consumed: Dictionary[int, int] = {}
	for cost: ItemStack in costs:
		consumed[cost.item_id] = cost.amount
	return SystemResult.success("设施修复完成。", {
		"facility_id": facility_comp.facility_id,
		"level": facility_comp.level,
		"consumed_items": consumed,
	})


# 把视觉和交互切换到正式启用状态；调用方负责最后提交等级。
# 形参：无。
func _apply_active_state() -> void:
	broken_visual.visible = false
	active_visual.visible = true
	interactable_comp.slot = main_slot
	interactable_comp.action_target = main_action_target
