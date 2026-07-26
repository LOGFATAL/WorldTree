extends Node
class_name WorldTreeCtrl

# 世界树对应的设施配置 ID。
const WORLD_TREE_FACILITY_ID: int = 10000

# 世界树中央水槽允许保存的淡水物品 ID。
const WATER_ITEM_ID: int = 1001

# 提交升级并进入等待状态时发出。
# target_level：已经提交的目标等级。
signal upgrade_submitted(target_level: int)

# 夜晚完成升级时发出。
# previous_level：升级前等级。
# current_level：升级后等级。
signal upgrade_completed(previous_level: int, current_level: int)

# 世界树公共设施状态摘要可能变化时发出。
signal facility_status_changed()

# 保存世界树当前等级的设施身份组件。
@export var facility_comp: FacilityComp = null

# 保存世界树中央淡水的物品容器。
@export var water_container: ItemContainerComp = null

# 保存世界树净水所需污水的输入容器。
@export var input_container: ItemContainerComp = null

# 将世界树 water 配置应用到中央水槽的装配组件。
@export var water_storage_binder: FacilityStorageBinder = null

# 将世界树 input 配置应用到污水输入槽的装配组件。
@export var input_storage_binder: FacilityStorageBinder = null

# 执行世界树正式净水配方的通用加工组件。
@export var processing_comp: ProcessingComp = null

# 已经提交、等待夜晚完成的目标等级；零表示没有待升级。
var pending_upgrade_level: int = 0

# 世界树升级提交或完成事务正在执行。
var _transaction_locked: bool = false

# 世界树事务发生不可恢复的回滚或发布错误后保持故障状态。
var _transaction_faulted: bool = false


# 节点就绪时验证世界树控制器的装配关系。形参：无。
func _ready() -> void:
	assert(facility_comp != null, "WorldTreeCtrl：缺少 FacilityComp。")
	assert(water_container != null, "WorldTreeCtrl：缺少 WaterContainer。")
	assert(input_container != null, "WorldTreeCtrl：缺少 InputContainer。")
	assert(water_storage_binder != null, "WorldTreeCtrl：缺少 WaterStorageBinder。")
	assert(input_storage_binder != null, "WorldTreeCtrl：缺少 InputStorageBinder。")
	assert(processing_comp != null, "WorldTreeCtrl：缺少 ProcessingComp。")
	assert(facility_comp.facility_id == WORLD_TREE_FACILITY_ID, "WorldTreeCtrl：设施 ID 必须是世界树 10000。")
	assert(water_storage_binder.facility_comp == facility_comp, "WorldTreeCtrl：Binder 关联了错误的设施。")
	assert(water_storage_binder.container == water_container, "WorldTreeCtrl：Binder 关联了错误的水槽。")
	assert(water_storage_binder.storage_key == &"water", "WorldTreeCtrl：世界树存储组必须是 water。")
	assert(input_storage_binder.facility_comp == facility_comp, "WorldTreeCtrl：Input Binder 关联了错误的设施。")
	assert(input_storage_binder.container == input_container, "WorldTreeCtrl：Input Binder 关联了错误的容器。")
	assert(input_storage_binder.storage_key == &"input", "WorldTreeCtrl：世界树输入存储组必须是 input。")
	assert(processing_comp.facility_comp == facility_comp, "WorldTreeCtrl：ProcessingComp 关联了错误的设施。")
	assert(processing_comp.input_container == input_container, "WorldTreeCtrl：ProcessingComp 关联了错误的 input。")
	assert(processing_comp.catalyst_container == null, "WorldTreeCtrl：当前净水配方不得装配触媒容器。")
	assert(processing_comp.output_container == water_container, "WorldTreeCtrl：ProcessingComp output 必须是中央水槽。")

	var registered := NightService.register_world_tree(self)
	assert(registered, "WorldTreeCtrl：注册到 NightService 失败。")


# 离开场景树时注销当前世界树控制器。形参：无。
func _exit_tree() -> void:
	NightService.unregister_world_tree(self)


# 返回世界树当前等级。形参：无。
func get_current_level() -> int:
	return facility_comp.level


# 返回世界树准备升级到的下一等级。形参：无。
func get_next_level() -> int:
	return get_current_level() + 1


# 查询下一目标等级的升级配置；返回 null 表示已经满级。形参：无。
func get_next_upgrade_info() -> GlobalConfig.UpgradeInfo:
	return ConfigDb.facility.get_upgrade_info(facility_comp.facility_id, get_next_level())


# 返回下一等级按物品 ID 汇总后的升级消耗。形参：无。
func get_next_upgrade_costs() -> Dictionary[int, int]:
	var info := get_next_upgrade_info()
	return _build_upgrade_costs(info) if info != null else {}


# 判断世界树是否已有等待夜晚完成的升级。形参：无。
func has_pending_upgrade() -> bool:
	return pending_upgrade_level > 0


# 返回等待夜晚升级摘要；没有待升级时不提供候选。
func get_facility_status_summary() -> FacilityStatusSummary:
	if not has_pending_upgrade():
		return null
	return FacilityStatusSummary.new(
		FacilityStatusSummary.PENDING_UPGRADE,
		100,
		FacilityStatusSummary.Severity.NORMAL
	)


# 无副作用地检查当前待升级是否能在夜晚安全完成。形参：无。
func can_complete_pending_upgrade() -> SystemResult:
	if not has_pending_upgrade():
		return SystemResult.success("世界树当前没有待完成的升级。")

	if pending_upgrade_level != get_next_level():
		return SystemResult.failure("待升级等级与世界树当前等级不连续。")

	for binder: FacilityStorageBinder in [input_storage_binder, water_storage_binder]:
		var plan_result := binder.build_apply_level_plan(pending_upgrade_level)
		if not plan_result.succeeded:
			return SystemResult.failure("目标等级世界树存储配置无法应用：%s" % plan_result.message)

	return SystemResult.success("世界树待升级状态可以完成。")


# 无副作用地检查玩家材料和世界树淡水是否足够。
# player_items：当前玩家的背包容器。
func can_submit_upgrade(player_items: ItemContainerComp) -> SystemResult:
	if not is_instance_valid(player_items):
		return SystemResult.failure("找不到玩家背包。")
	if has_pending_upgrade():
		return SystemResult.failure("世界树已有等待完成的升级。")

	var info := get_next_upgrade_info()
	if info == null:
		return SystemResult.failure("世界树已达到当前最高等级。")

	var costs := _build_upgrade_costs(info)
	var player_costs := _build_player_costs(costs)
	if not player_costs.is_empty() and not player_items.can_remove_items(player_costs):
		return SystemResult.failure("玩家升级材料不足。")

	var water_cost: int = costs.get(WATER_ITEM_ID, 0)
	if water_cost > 0 and not water_container.can_remove_item(WATER_ITEM_ID, water_cost):
		return SystemResult.failure("世界树中央淡水不足。")

	return SystemResult.success("可以提交世界树升级。")


# 同步扣除全部资源并记录待升级等级。
# player_items：需要扣除普通升级材料的玩家背包。
func try_submit_upgrade(player_items: ItemContainerComp) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	_transaction_locked = true

	var validation := can_submit_upgrade(player_items)
	if not validation.succeeded:
		_transaction_locked = false
		return validation

	var costs := _build_upgrade_costs(get_next_upgrade_info())
	var player_costs := _build_player_costs(costs)
	var water_cost: int = costs.get(WATER_ITEM_ID, 0)
	var plans: Array[Dictionary] = []

	if not player_costs.is_empty():
		var player_plan_result := player_items.build_remove_plan(player_costs)
		if not player_plan_result.succeeded:
			_transaction_locked = false
			return player_plan_result
		plans.append({"container": player_items, "plan": player_plan_result.changes})

	if water_cost > 0:
		var water_items: Array[ItemStack] = [ItemStack.new(WATER_ITEM_ID, water_cost)]
		var water_plan_result := water_container.build_remove_plan(water_items)
		if not water_plan_result.succeeded:
			_transaction_locked = false
			return water_plan_result
		plans.append({"container": water_container, "plan": water_plan_result.changes})

	if not _commit_slot_plans(plans):
		_transaction_locked = false
		return SystemResult.failure("世界树升级资源提交失败。")

	pending_upgrade_level = get_next_level()
	if not _publish_slot_plans(plans):
		_transaction_locked = false
		return SystemResult.failure("世界树升级资源通知失败。")
	upgrade_submitted.emit(pending_upgrade_level)
	facility_status_changed.emit()
	_transaction_locked = false
	return SystemResult.success("世界树升级已经提交，将在夜晚完成。")


# 完成等待中的升级，并保留已有淡水应用新槽位配置。形参：无。
func complete_pending_upgrade() -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	_transaction_locked = true

	var validation := can_complete_pending_upgrade()
	if not validation.succeeded:
		_transaction_locked = false
		return validation

	if not has_pending_upgrade():
		_transaction_locked = false
		return SystemResult.success("世界树当前没有待完成的升级。")

	var target_level := pending_upgrade_level
	var plans: Array[Dictionary] = []
	for binder: FacilityStorageBinder in [input_storage_binder, water_storage_binder]:
		var storage_plan_result := binder.build_apply_level_plan(target_level)
		if not storage_plan_result.succeeded:
			_transaction_locked = false
			return storage_plan_result
		plans.append({"container": binder.container, "plan": storage_plan_result.changes})
	if not _commit_slot_plans(plans):
		_transaction_locked = false
		return SystemResult.failure("世界树水槽升级提交失败。")

	var previous_level := facility_comp.level
	pending_upgrade_level = 0
	facility_comp.set_level(target_level)
	if not _publish_slot_plans(plans):
		_transaction_locked = false
		return SystemResult.failure("世界树水槽升级通知失败。")
	upgrade_completed.emit(previous_level, facility_comp.level)
	facility_status_changed.emit()
	_transaction_locked = false
	return SystemResult.success("世界树升级已经完成。")


# 导出世界树等级、待升级状态、净水输入、水槽和加工状态。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"level": facility_comp.level,
		"pending_upgrade_level": pending_upgrade_level,
		"input_slots": input_container.get_slot_save_data(),
		"water_slots": water_container.get_slot_save_data(),
		"processing": processing_comp.get_save_data(),
	}


# 无副作用地验证世界树存档和目标等级水槽配置。
# data：准备恢复的 world_tree 分区。
func can_load_save_data(data: Dictionary) -> SystemResult:
	var required_keys := ["level", "pending_upgrade_level", "input_slots", "water_slots", "processing"]
	if data.size() != 5 or not data.has_all(required_keys):
		return SystemResult.failure("世界树存档字段无效。")
	if not _is_saved_integer(data["level"], 1) or not _is_saved_integer(data["pending_upgrade_level"], 0):
		return SystemResult.failure("世界树存档等级无效。")
	if not data["input_slots"] is Array or not data["water_slots"] is Array or not data["processing"] is Dictionary:
		return SystemResult.failure("世界树容器或加工存档类型无效。")

	var saved_level := int(data["level"])
	var saved_pending_level := int(data["pending_upgrade_level"])
	if saved_pending_level != 0 and saved_pending_level != saved_level + 1:
		return SystemResult.failure("世界树待升级等级无效。")
	if not water_storage_binder.can_restore_level(saved_level, data["water_slots"]):
		return SystemResult.failure("世界树水槽内容与保存等级不兼容。")
	if not input_storage_binder.can_restore_level(saved_level, data["input_slots"]):
		return SystemResult.failure("世界树输入内容与保存等级不兼容。")
	var processing_validation := processing_comp.can_load_save_data(data["processing"], saved_level)
	if not processing_validation.succeeded:
		return processing_validation
	if saved_pending_level > 0:
		var upgrade_info := ConfigDb.facility.get_upgrade_info(facility_comp.facility_id, saved_pending_level)
		if upgrade_info == null:
			return SystemResult.failure("世界树待升级目标缺少配置。")

	return SystemResult.success("世界树存档有效。")


# 静默恢复世界树等级、中央水槽和待升级状态。
# data：已经通过预检的 world_tree 分区。
func load_save_data(data: Dictionary) -> SystemResult:
	var availability := _validate_transaction_available()
	if not availability.succeeded:
		return availability
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation

	var saved_level := int(data["level"])
	if not input_storage_binder.apply_level(saved_level, false):
		return SystemResult.failure("世界树输入结构恢复失败。")
	if not water_storage_binder.apply_level(saved_level, false):
		return SystemResult.failure("世界树水槽结构恢复失败。")
	if not input_container.restore_slot_save_data(data["input_slots"], false):
		GameLog.error(GameLog.WORLD_TREE, "预检通过后世界树输入内容恢复失败。")
		assert(false, "WorldTreeCtrl：输入存档提交违反预检不变量。")
		return SystemResult.failure("世界树输入内容恢复失败。")
	if not water_container.restore_slot_save_data(data["water_slots"], false):
		GameLog.error(GameLog.WORLD_TREE, "预检通过后世界树水槽内容恢复失败。")
		assert(false, "WorldTreeCtrl：水槽存档提交违反预检不变量。")
		return SystemResult.failure("世界树水槽内容恢复失败。")
	if not facility_comp.restore_level(saved_level):
		return SystemResult.failure("世界树等级恢复失败。")
	var processing_result := processing_comp.load_save_data(data["processing"])
	if not processing_result.succeeded:
		return processing_result

	pending_upgrade_level = int(data["pending_upgrade_level"])
	facility_status_changed.emit()
	return SystemResult.success("世界树状态已经恢复。")


# 验证当前世界树是否允许开始新的修改事务。
# 形参：无。
func _validate_transaction_available() -> SystemResult:
	if _transaction_faulted:
		return SystemResult.failure("世界树事务已经进入故障状态。")
	if _transaction_locked:
		return SystemResult.failure("世界树事务正在执行。")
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
		GameLog.error(GameLog.WORLD_TREE, "预检通过后世界树槽位计划提交失败。", {"rollback_succeeded": rollback_succeeded})
		assert(false, "WorldTreeCtrl：槽位计划提交违反预检不变量。")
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
		GameLog.error(GameLog.WORLD_TREE, "世界树槽位计划回滚失败，控制器进入故障状态。")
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
		GameLog.error(GameLog.WORLD_TREE, "世界树槽位计划发布失败，控制器进入故障状态。")
		assert(false, "WorldTreeCtrl：槽位计划发布违反预检不变量。")
		return false
	return true


# 判断存档数字是否为不小于下限的有限整数。
# value：准备检查的 JSON 数字。
# minimum：允许的最小整数。
func _is_saved_integer(value: Variant, minimum: int) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= minimum


# 汇总升级配置中的重复物品消耗。
# info：下一目标等级对应的升级配置。
func _build_upgrade_costs(info: GlobalConfig.UpgradeInfo) -> Dictionary[int, int]:
	assert(info != null, "WorldTreeCtrl：升级配置不能为空。")

	var costs: Dictionary[int, int] = {}
	for condition: GlobalConfig.Condition in info.conds:
		assert(condition.type == GlobalConfig.CondType.ITEM, "WorldTreeCtrl：首版升级只支持 ITEM 条件。")
		assert(condition.opt == GlobalConfig.CondOpt.CONSUME, "WorldTreeCtrl：首版升级只支持 CONSUME 操作。")
		assert(condition.target_id > 0 and condition.target_value > 0, "WorldTreeCtrl：升级物品消耗配置无效。")
		costs[condition.target_id] = costs.get(condition.target_id, 0) + condition.target_value

	return costs


# 把普通升级材料转换成玩家背包可批量扣除的物品堆。
# costs：按物品 ID 汇总后的全部升级消耗。
func _build_player_costs(costs: Dictionary[int, int]) -> Array[ItemStack]:
	var player_costs: Array[ItemStack] = []
	for item_id: int in costs:
		if item_id == WATER_ITEM_ID:
			continue
		player_costs.append(ItemStack.new(item_id, costs[item_id]))

	return player_costs
