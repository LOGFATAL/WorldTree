extends Node
class_name FacilityStorageBinder

# 当前存储组所属设施的身份组件。
@export var facility_comp: FacilityComp = null

# 对应 Luban storage 配置中的存储组键，例如 input、output 或 main。
@export var storage_key: StringName = &""

# 是否允许小人从该存储组取出物品。
@export var allow_transfer_pickup: bool = true

# 是否允许小人向该存储组交付物品。
@export var allow_transfer_delivery: bool = true

# 该存储组用于 AI 搬运时的显式空间操作点；为空时仍可供玩家和存档使用。
@export var work_point: WorkPointComp = null

# 接收并保存该存储组运行时物品的容器。
@export var container: ItemContainerComp = null


# 节点就绪时读取设施存储配置，并初始化目标物品容器。
# 形参：无。
func _ready() -> void:
	assert(facility_comp != null, "FacilityStorageBinder：缺少 FacilityComp。")
	assert(not storage_key.is_empty(), "FacilityStorageBinder：storage_key 不能为空。")
	assert(container != null, "FacilityStorageBinder：缺少目标 ItemContainerComp。")

	if facility_comp.level == 0:
		return

	apply_level(facility_comp.level)


# 判断目标容器能否在保留已有物品的情况下应用指定等级配置。
# level_value：准备应用的设施等级。
func can_apply_level(level_value: int) -> bool:
	return build_apply_level_plan(level_value).succeeded


# 返回当前设施等级是否正式启用了该存储组，且容器结构与配置一致。
# 形参：无。
func is_storage_available() -> bool:
	if not is_instance_valid(facility_comp) or not is_instance_valid(container) or facility_comp.level <= 0:
		return false
	var slot_infos := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, facility_comp.level, storage_key)
	return not slot_infos.is_empty() and container.get_slot_count() == slot_infos.size()


# 返回该存储组是否允许小人取出物品；不代替库存和设施可用性检查。
# 形参：无。
func can_transfer_pickup() -> bool:
	return allow_transfer_pickup


# 返回该存储组是否允许小人交付物品；不代替库存和设施可用性检查。
# 形参：无。
func can_transfer_delivery() -> bool:
	return allow_transfer_delivery


# 返回该 Binder 是否具备完整的 AI 搬运空间合同。
# 形参：无。
func can_serve_transfer() -> bool:
	return is_instance_valid(work_point)


# 无副作用地建立目标容器应用指定等级配置的槽位计划。
# level_value：准备应用的设施等级。
func build_apply_level_plan(level_value: int) -> SystemResult:
	if level_value <= 0:
		return SystemResult.failure("设施存储等级必须大于零。")
	if not is_instance_valid(facility_comp) or not is_instance_valid(container):
		return SystemResult.failure("设施存储装配缺少有效组件。")
	if storage_key.is_empty() or not ConfigDb.is_loaded() or ConfigDb.facility == null:
		return SystemResult.failure("设施存储装配配置不可用。")

	var slot_infos := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, level_value, storage_key)
	if slot_infos.is_empty():
		return SystemResult.failure("目标等级缺少设施存储配置。")
	return container.build_reconfigure_plan(slot_infos)


# 无副作用地验证指定等级的槽位配置能否完整接收存档内容。
# level_value：存档中的设施等级。
# slot_data：当前 storage_key 对应的槽位存档数组。
func can_restore_level(level_value: int, slot_data: Array) -> bool:
	if level_value <= 0:
		return false
	if not is_instance_valid(facility_comp) or not is_instance_valid(container) or storage_key.is_empty():
		return false

	var slot_infos := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, level_value, storage_key)
	return container.can_restore_configured_slot_save_data(slot_infos, slot_data)


# 应用指定等级的存储配置，并按需发送普通槽位数量信号。
# level_value：准备应用的设施等级。
# emit_signals：true 发送普通槽位数量信号；读档恢复时传 false。
func apply_level(level_value: int, emit_signals: bool = true) -> bool:
	var plan_result := build_apply_level_plan(level_value)
	if not plan_result.succeeded:
		GameLog.error(GameLog.FACILITY, "指定等级存储配置不能应用。", {
			"facility_id": facility_comp.facility_id if is_instance_valid(facility_comp) else 0,
			"storage_key": storage_key,
			"level": level_value,
		})
		assert(false, "FacilityStorageBinder：指定等级存储配置不能应用。")
		return false

	var committed := container.commit_slot_plan(plan_result.changes, emit_signals)
	if not committed:
		GameLog.error(GameLog.FACILITY, "预检通过后设施存储配置提交失败。", {
			"facility_id": facility_comp.facility_id,
			"storage_key": storage_key,
			"level": level_value,
		})
		assert(false, "FacilityStorageBinder：存储配置提交违反预检不变量。")
	return committed
