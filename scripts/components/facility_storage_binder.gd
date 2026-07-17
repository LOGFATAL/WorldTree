extends Node
class_name FacilityStorageBinder

# 当前存储组所属设施的身份组件。
@export var facility_comp: FacilityComp = null

# 对应 Luban storage 配置中的存储组键，例如 input、output 或 main。
@export var storage_key: StringName = &""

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
	if level_value <= 0:
		return false
	if not is_instance_valid(facility_comp) or not is_instance_valid(container):
		return false
	if storage_key.is_empty() or not ConfigDb.is_loaded() or ConfigDb.facility == null:
		return false

	var slot_infos := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, level_value, storage_key)
	if slot_infos.is_empty():
		return false
	return container.can_reconfigure_slots(slot_infos)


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
	if not can_apply_level(level_value):
		GameLog.error(GameLog.FACILITY, "指定等级存储配置不能应用。", {
			"facility_id": facility_comp.facility_id if is_instance_valid(facility_comp) else 0,
			"storage_key": storage_key,
			"level": level_value,
		})
		assert(false, "FacilityStorageBinder：指定等级存储配置不能应用。")
		return false

	var slot_infos := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, level_value, storage_key)
	if container.get_total_amount() == 0:
		container.setup_configured_slots(slot_infos, emit_signals)
	else:
		container.reconfigure_slots(slot_infos, emit_signals)

	return true
