extends Node
class_name WorldTreeController

# 世界树对应的设施配置 ID。
const WORLD_TREE_FACILITY_ID: int = 1000

# 世界树中央水槽允许保存的淡水物品 ID。
const WATER_ITEM_ID: int = 1001

# 当前世界树存档结构版本。
const SAVE_VERSION: int = 1

# 提交升级并进入等待状态时发出。
# target_level：已经提交的目标等级。
signal upgrade_submitted(target_level: int)

# 夜晚完成升级时发出。
# previous_level：升级前等级。
# current_level：升级后等级。
signal upgrade_completed(previous_level: int, current_level: int)

# 保存世界树当前等级的设施身份组件。
@export var facility_comp: FacilityComp = null

# 保存世界树中央淡水的物品容器。
@export var water_container: ItemContainerComp = null

# 将世界树 water 配置应用到中央水槽的装配组件。
@export var water_storage_binder: FacilityStorageBinder = null

# 已经提交、等待夜晚完成的目标等级；零表示没有待升级。
var pending_upgrade_level: int = 0


# 节点就绪时验证世界树控制器的装配关系。形参：无。
func _ready() -> void:
	assert(facility_comp != null, "WorldTreeController：缺少 FacilityComp。")
	assert(water_container != null, "WorldTreeController：缺少 WaterContainer。")
	assert(water_storage_binder != null, "WorldTreeController：缺少 WaterStorageBinder。")
	assert(facility_comp.facility_id == WORLD_TREE_FACILITY_ID, "WorldTreeController：设施 ID 必须是世界树 1000。")
	assert(water_storage_binder.facility_comp == facility_comp, "WorldTreeController：Binder 关联了错误的设施。")
	assert(water_storage_binder.container == water_container, "WorldTreeController：Binder 关联了错误的水槽。")
	assert(water_storage_binder.storage_key == &"water", "WorldTreeController：世界树存储组必须是 water。")

	var registered := NightService.register_world_tree(self)
	assert(registered, "WorldTreeController：注册到 NightService 失败。")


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


# 无副作用地检查当前待升级是否能在夜晚安全完成。形参：无。
func can_complete_pending_upgrade() -> SystemResult:
	if not has_pending_upgrade():
		return SystemResult.success("世界树当前没有待完成的升级。")

	if pending_upgrade_level != get_next_level():
		return SystemResult.failure("待升级等级与世界树当前等级不连续。")

	var slot_infos := ConfigDb.facility.get_storage_slots(
		facility_comp.facility_id,
		pending_upgrade_level,
		water_storage_binder.storage_key
	)
	if slot_infos.is_empty():
		return SystemResult.failure("目标等级缺少世界树水槽配置。")

	if not water_container.can_reconfigure_slots(slot_infos):
		return SystemResult.failure("当前淡水无法适配目标等级的水槽配置。")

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
	var validation := can_submit_upgrade(player_items)
	if not validation.succeeded:
		return validation

	var costs := _build_upgrade_costs(get_next_upgrade_info())
	var player_costs := _build_player_costs(costs)
	var water_cost: int = costs.get(WATER_ITEM_ID, 0)

	if not player_costs.is_empty():
		var removed_player_costs := player_items.try_remove_items(player_costs)
		assert(removed_player_costs, "WorldTreeController：玩家材料预检通过后扣除失败。")

	if water_cost > 0:
		var removed_water := water_container.try_remove_item(WATER_ITEM_ID, water_cost)
		assert(removed_water, "WorldTreeController：淡水预检通过后扣除失败。")

	pending_upgrade_level = get_next_level()
	upgrade_submitted.emit(pending_upgrade_level)
	return SystemResult.success("世界树升级已经提交，将在夜晚完成。")


# 完成等待中的升级，并保留已有淡水应用新槽位配置。形参：无。
func complete_pending_upgrade() -> SystemResult:
	var validation := can_complete_pending_upgrade()
	if not validation.succeeded:
		return validation

	if not has_pending_upgrade():
		return SystemResult.success("世界树当前没有待完成的升级。")

	var target_level := pending_upgrade_level
	var slot_infos := ConfigDb.facility.get_storage_slots(
		facility_comp.facility_id,
		target_level,
		water_storage_binder.storage_key
	)
	var previous_level := facility_comp.level

	water_container.reconfigure_slots(slot_infos)
	facility_comp.level = target_level
	pending_upgrade_level = 0
	upgrade_completed.emit(previous_level, facility_comp.level)
	return SystemResult.success("世界树升级已经完成。")


# 导出世界树等级、待升级状态和中央水槽内容。形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"level": facility_comp.level,
		"pending_upgrade_level": pending_upgrade_level,
		"water_slots": water_container.get_slot_save_data(),
	}


# 从存档恢复世界树等级、水槽内容和待升级状态。
# data：世界树控制器之前导出的存档字典。
func load_save_data(data: Dictionary) -> void:
	assert(int(data.get("save_version", 0)) == SAVE_VERSION, "WorldTreeController：不支持该世界树存档版本。")

	var saved_level := int(data.get("level", 0))
	var saved_pending_level := int(data.get("pending_upgrade_level", 0))
	var water_slots: Array = data.get("water_slots", [])

	assert(saved_level > 0, "WorldTreeController：存档中的世界树等级无效。")
	assert(saved_pending_level == 0 or saved_pending_level == saved_level + 1, "WorldTreeController：存档中的待升级等级无效。")
	assert(water_container.get_total_amount() == 0, "WorldTreeController：世界树读档必须在运行时写入淡水前完成。")

	var slot_infos := ConfigDb.facility.get_storage_slots(
		facility_comp.facility_id,
		saved_level,
		water_storage_binder.storage_key
	)
	assert(not slot_infos.is_empty(), "WorldTreeController：存档等级缺少水槽配置。")
	assert(water_container.can_reconfigure_slots(slot_infos), "WorldTreeController：无法应用存档等级的水槽配置。")

	water_container.reconfigure_slots(slot_infos)
	assert(water_container.can_restore_slot_save_data(water_slots), "WorldTreeController：存档中的水槽内容无效。")
	water_container.restore_slot_save_data(water_slots)

	if saved_pending_level > 0:
		assert(ConfigDb.facility.get_upgrade_info(facility_comp.facility_id, saved_pending_level) != null, "WorldTreeController：待升级目标缺少升级配置。")

	facility_comp.level = saved_level
	pending_upgrade_level = saved_pending_level


# 汇总升级配置中的重复物品消耗。
# info：下一目标等级对应的升级配置。
func _build_upgrade_costs(info: GlobalConfig.UpgradeInfo) -> Dictionary[int, int]:
	assert(info != null, "WorldTreeController：升级配置不能为空。")

	var costs: Dictionary[int, int] = {}
	for condition: GlobalConfig.Condition in info.conds:
		assert(condition.type == GlobalConfig.CondType.ITEM, "WorldTreeController：首版升级只支持 ITEM 条件。")
		assert(condition.opt == GlobalConfig.CondOpt.CONSUME, "WorldTreeController：首版升级只支持 CONSUME 操作。")
		assert(condition.target_id > 0 and condition.target_value > 0, "WorldTreeController：升级物品消耗配置无效。")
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
