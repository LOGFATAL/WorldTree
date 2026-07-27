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

# 淡水正式物品 ID。
const WATER_ITEM_ID: int = 1001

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

# 可选的设施专属修复领域参与者；普通设施保持为空。
@export var repair_participant: Node = null

# 可选水网服务；未绑定时修复淡水全部来自玩家背包。
var water_network_ctrl: Node = null

# 当前是否正在提交一次设施修复事务。
var _transaction_locked: bool = false

# 修复事务发生不可恢复的回滚或发布错误后保持故障状态。
var _transaction_faulted: bool = false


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
	if repair_participant != null:
		assert(repair_participant.has_method("can_prepare_facility_repair"), "FacilityRepairComp：参与者缺少修复预检接口。")
		assert(repair_participant.has_method("begin_facility_repair"), "FacilityRepairComp：参与者缺少修复开始接口。")
		assert(repair_participant.has_method("commit_facility_repair"), "FacilityRepairComp：参与者缺少修复提交接口。")
		assert(repair_participant.has_method("rollback_facility_repair"), "FacilityRepairComp：参与者缺少修复回滚接口。")
		assert(repair_participant.has_method("publish_facility_repair"), "FacilityRepairComp：参与者缺少修复发布接口。")

	sync_from_level()


# 绑定唯一水网服务。
func bind_water_network(controller: Node) -> void:
	water_network_ctrl = controller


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
	var cost_plan_result := _build_repair_cost_plans(player_items, costs)
	if not cost_plan_result.succeeded:
		return SystemResult.failure("修复材料不足。", cost_plan_result.changes)

	for binder: FacilityStorageBinder in storage_binders:
		if not binder.can_apply_level(REPAIR_TARGET_LEVEL):
			return SystemResult.failure("当前设施的启用配置不可用。")
	if is_instance_valid(repair_participant):
		var participant_validation := repair_participant.call(
			"can_prepare_facility_repair",
			REPAIR_TARGET_LEVEL
		) as SystemResult
		if participant_validation == null or not participant_validation.succeeded:
			return participant_validation if participant_validation != null else SystemResult.failure("设施修复参与者预检失败。")

	return SystemResult.success("可以修复当前设施。")


# 重新预检并同步提交扣料、存储、视觉、交互和等级变化。
# player_items：支付全部修复材料的玩家背包。
func try_repair(player_items: ItemContainerComp) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	_transaction_locked = true

	var validation := can_repair(player_items)
	if not validation.succeeded:
		_transaction_locked = false
		return validation

	var costs := get_repair_costs()
	var cost_plan_result := _build_repair_cost_plans(player_items, costs)
	if not cost_plan_result.succeeded:
		_transaction_locked = false
		return cost_plan_result
	var plans: Array[Dictionary] = []
	plans.assign(cost_plan_result.changes["plans"])

	for binder: FacilityStorageBinder in storage_binders:
		var storage_plan_result := binder.build_apply_level_plan(REPAIR_TARGET_LEVEL)
		if not storage_plan_result.succeeded:
			_transaction_locked = false
			return storage_plan_result
		plans.append({"container": binder.container, "plan": storage_plan_result.changes})

	var participant_plan: Dictionary = {}
	if is_instance_valid(repair_participant):
		var participant_result := repair_participant.call("begin_facility_repair", REPAIR_TARGET_LEVEL) as SystemResult
		if participant_result == null or not participant_result.succeeded:
			_transaction_locked = false
			return participant_result if participant_result != null else SystemResult.failure("设施修复参与者准备失败。")
		participant_plan = participant_result.changes

	if not _commit_slot_plans(plans):
		_rollback_repair_participant(participant_plan)
		_transaction_locked = false
		return SystemResult.failure("设施修复状态提交失败。")
	if not participant_plan.is_empty() and not repair_participant.call("commit_facility_repair", participant_plan):
		var storage_rolled_back := _rollback_slot_plans(plans, plans.size())
		var participant_rolled_back := _rollback_repair_participant(participant_plan)
		if not storage_rolled_back or not participant_rolled_back:
			_transaction_faulted = true
		GameLog.error(GameLog.FACILITY, "设施修复参与者提交违反预检不变量。")
		assert(false, "FacilityRepairComp：修复参与者提交失败。")
		_transaction_locked = false
		return SystemResult.failure("设施修复参与者提交失败。")

	var previous_level := facility_comp.level
	_apply_active_state()
	facility_comp.set_level(REPAIR_TARGET_LEVEL)
	if not _publish_slot_plans(plans):
		_publish_repair_participant(participant_plan)
		_transaction_locked = false
		return SystemResult.failure("设施修复状态通知失败。")
	if not _publish_repair_participant(participant_plan):
		_transaction_faulted = true
		_transaction_locked = false
		return SystemResult.failure("设施修复参与者通知失败。")
	repair_completed.emit(previous_level, facility_comp.level)
	_transaction_locked = false

	var consumed: Dictionary[int, int] = {}
	for cost: ItemStack in costs:
		consumed[cost.item_id] = cost.amount
	return SystemResult.success("设施修复完成。", {
		"facility_id": facility_comp.facility_id,
		"level": facility_comp.level,
		"consumed_items": consumed,
	})


# 建立玩家普通材料、本地淡水与中央淡水的联合修复计划。
func _build_repair_cost_plans(player_items: ItemContainerComp, costs: Array[ItemStack]) -> SystemResult:
	if not is_instance_valid(water_network_ctrl):
		var player_result := player_items.build_remove_plan(costs)
		if not player_result.succeeded:
			return SystemResult.failure("玩家修复材料不足。")
		var local_plans: Array[Dictionary] = [{"container": player_items, "plan": player_result.changes}]
		return SystemResult.success("玩家修复材料计划已经建立。", {
			"plans": local_plans,
		})

	var player_costs: Array[ItemStack] = []
	var water_cost := 0
	for cost: ItemStack in costs:
		if cost.item_id == WATER_ITEM_ID:
			water_cost += cost.amount
		else:
			player_costs.append(cost.copy())
	var remote_plans: Array[Dictionary] = []
	if water_cost > 0:
		var supply_result: SystemResult = water_network_ctrl.build_supply_plan(water_cost, player_items, {
			"consumer": "FacilityRepairComp",
			"facility_instance_id": facility_comp.instance_id,
		})
		if not supply_result.succeeded:
			return supply_result
		var player_water := int(supply_result.changes.get("local_amount", 0))
		if player_water > 0:
			player_costs.append(ItemStack.new(WATER_ITEM_ID, player_water))
		for entry: Dictionary in supply_result.changes.get("plans", []):
			if entry.get("container") != player_items:
				remote_plans.append(entry)

	var plans: Array[Dictionary] = []
	if not player_costs.is_empty():
		var player_result := player_items.build_remove_plan(player_costs)
		if not player_result.succeeded:
			return SystemResult.failure("玩家修复材料计划建立失败。")
		plans.append({"container": player_items, "plan": player_result.changes})
	for entry: Dictionary in remote_plans:
		plans.append(entry)
	return SystemResult.success("设施修复材料计划已经建立。", {"plans": plans})


# 验证当前修复组件是否允许开始新的修改事务。
# 形参：无。
func _validate_transaction_available() -> SystemResult:
	if _transaction_faulted:
		return SystemResult.failure("设施修复事务已经进入故障状态。")
	if _transaction_locked:
		return SystemResult.failure("设施修复事务正在执行。")
	return SystemResult.success()


# 依次静默提交全部槽位计划；内部失败时逆序回滚已提交计划。
# plans：每项包含创建计划的 container 和 plan Dictionary。
func _commit_slot_plans(plans: Array[Dictionary]) -> bool:
	var committed_count := 0
	for entry: Dictionary in plans:
		var container := entry.get("container") as ItemContainerComp
		var plan := entry.get("plan", {}) as Dictionary
		if is_instance_valid(container) and container.commit_slot_plan(plan, false):
			committed_count += 1
			continue

		var rollback_succeeded := _rollback_slot_plans(plans, committed_count)
		GameLog.error(GameLog.FACILITY, "预检通过后设施修复槽位计划提交失败。", {"rollback_succeeded": rollback_succeeded})
		assert(false, "FacilityRepairComp：槽位计划提交违反预检不变量。")
		return false
	return true


# 按提交逆序静默回滚指定数量的槽位计划。
# plans：包含本次事务全部计划的数组。
# committed_count：已经成功提交、需要回滚的前缀数量。
func _rollback_slot_plans(plans: Array[Dictionary], committed_count: int) -> bool:
	var succeeded := true
	for index: int in range(committed_count - 1, -1, -1):
		var entry := plans[index]
		var container := entry.get("container") as ItemContainerComp
		var plan := entry.get("plan", {}) as Dictionary
		if not is_instance_valid(container) or not container.rollback_slot_plan(plan):
			succeeded = false
	if not succeeded:
		_transaction_faulted = true
		GameLog.error(GameLog.FACILITY, "设施修复槽位计划回滚失败，组件进入故障状态。")
	return succeeded


# 依次发布已经静默提交的槽位计划信号。
# plans：每项包含创建计划的 container 和 plan Dictionary。
func _publish_slot_plans(plans: Array[Dictionary]) -> bool:
	for entry: Dictionary in plans:
		var container := entry.get("container") as ItemContainerComp
		var plan := entry.get("plan", {}) as Dictionary
		if is_instance_valid(container) and container.publish_slot_plan(plan):
			continue
		_transaction_faulted = true
		GameLog.error(GameLog.FACILITY, "设施修复槽位计划发布失败，组件进入故障状态。")
		assert(false, "FacilityRepairComp：槽位计划发布违反预检不变量。")
		return false
	return true


# 回滚并解锁可选的设施专属修复参与者。
# participant_plan：参与者 begin_facility_repair() 返回的计划；空计划表示没有参与者。
func _rollback_repair_participant(participant_plan: Dictionary) -> bool:
	if participant_plan.is_empty():
		return true
	if not is_instance_valid(repair_participant):
		return false
	return bool(repair_participant.call("rollback_facility_repair", participant_plan))


# 发布可选设施专属修复参与者的最终领域信号。
# participant_plan：参与者已经静默提交的修复计划；空计划表示没有参与者。
func _publish_repair_participant(participant_plan: Dictionary) -> bool:
	if participant_plan.is_empty():
		return true
	if not is_instance_valid(repair_participant):
		return false
	return bool(repair_participant.call("publish_facility_repair", participant_plan))


# 把视觉和交互切换到正式启用状态；调用方负责最后提交等级。
# 形参：无。
func _apply_active_state() -> void:
	broken_visual.visible = false
	active_visual.visible = true
	interactable_comp.slot = main_slot
	interactable_comp.action_target = main_action_target
