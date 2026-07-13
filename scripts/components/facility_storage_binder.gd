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

	var slot_infos := ConfigDb.facility.get_storage_slots(
		facility_comp.facility_id,
		facility_comp.level,
		storage_key
	)
	assert(not slot_infos.is_empty(), "FacilityStorageBinder：找不到对应的设施存储配置。")

	container.setup_configured_slots(slot_infos)