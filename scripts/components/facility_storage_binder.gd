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

	var slot_infos := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, level_value, storage_key)
	if slot_infos.is_empty():
		return false
	if container.get_total_amount() == 0:
		return true
	return container.can_reconfigure_slots(slot_infos)


# 把已经通过预检的指定等级存储配置应用到目标容器。
# level_value：准备应用的设施等级。
func apply_level(level_value: int) -> void:
	assert(can_apply_level(level_value), "FacilityStorageBinder：指定等级存储配置不能应用。")

	var slot_infos := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, level_value, storage_key)

	if container.get_total_amount() == 0:
		container.setup_configured_slots(slot_infos)
	else:
		container.reconfigure_slots(slot_infos)
