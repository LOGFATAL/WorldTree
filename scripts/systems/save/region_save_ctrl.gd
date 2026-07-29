extends Node
class_name RegionSaveCtrl

# 区域存档聚合控制器：显式保存当前区域的普通设施和地面掉落。

# 当前控制器所属的正式区域。
@export var region_ctrl: RegionCtrl = null

# 当前区域需要持久化的普通设施清单。
@export var facilities: Array[FacilitySaveComp] = []


# 节点就绪时验证区域归属和设施稳定 ID 唯一性。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_ctrl), "RegionSaveCtrl：缺少 RegionCtrl。")
	assert(region_ctrl.region_save_ctrl == self, "RegionSaveCtrl：RegionCtrl 没有反向关联当前控制器。")
	assert(is_instance_valid(region_ctrl.region_drop_ctrl), "RegionSaveCtrl：区域缺少 RegionDropCtrl。")
	assert(is_instance_valid(region_ctrl.region_resource_ctrl), "RegionSaveCtrl：区域缺少 RegionResourceCtrl。")

	var instance_ids: Dictionary[StringName, bool] = {}
	for facility: FacilitySaveComp in facilities:
		assert(is_instance_valid(facility), "RegionSaveCtrl：facilities 包含空引用。")
		var instance_id := facility.get_facility_instance_id()
		assert(not instance_id.is_empty(), "RegionSaveCtrl：设施缺少稳定 instance_id。")
		assert(not instance_ids.has(instance_id), "RegionSaveCtrl：区域内存在重复设施 instance_id。")
		instance_ids[instance_id] = true


# 构建当前区域设施、地面掉落和动态资源的完整快照。
# 形参：无。
func build_save_data(allowed_reservation_counts: Dictionary = {}) -> SystemResult:
	var resource_result := region_ctrl.region_resource_ctrl.build_save_data(allowed_reservation_counts)
	if not resource_result.succeeded:
		return resource_result

	var facility_data := {}
	for facility: FacilitySaveComp in _get_sorted_facilities():
		facility_data[String(facility.get_facility_instance_id())] = facility.get_save_data()
	var drop_data := region_ctrl.region_drop_ctrl.get_save_data()
	return SystemResult.success("区域快照已经构建。", {"region": {
		"facilities": facility_data,
		"drops": drop_data["drops"],
		"next_drop_index": drop_data["next_drop_index"],
		"resources": resource_result.changes["resources"],
	}})

# 无副作用地验证区域设施字典、掉落基础字段和每个已保存实例。
# data：当前 region_id 对应的区域快照。
func can_load_save_data(data: Dictionary, saved_day: int = GameClockService.get_day()) -> SystemResult:
	if data.size() != 4 or not data.has_all(["facilities", "drops", "next_drop_index", "resources"]):
		return SystemResult.failure("区域存档字段无效。")
	if not data["facilities"] is Dictionary or not data["drops"] is Array:
		return SystemResult.failure("区域 facilities 或 drops 字段类型无效。")
	if not _is_saved_positive_integer(data["next_drop_index"]):
		return SystemResult.failure("区域 next_drop_index 无效。")
	if not data["resources"] is Dictionary:
		return SystemResult.failure("区域 resources 字段类型无效。")
	var resource_validation := region_ctrl.region_resource_ctrl.can_load_save_data(data["resources"], saved_day)
	if not resource_validation.succeeded:
		return resource_validation

	var saved_facilities := data["facilities"] as Dictionary
	var current_facilities := _get_facility_by_instance_id()
	for raw_instance_id: Variant in saved_facilities:
		if not raw_instance_id is String or String(raw_instance_id).is_empty():
			return SystemResult.failure("区域存档包含非法设施 instance_id。")
		var instance_id := StringName(String(raw_instance_id))
		var facility := current_facilities.get(instance_id) as FacilitySaveComp
		if not is_instance_valid(facility):
			return SystemResult.failure("存档记录的设施在当前区域中不存在。")
		if not saved_facilities[raw_instance_id] is Dictionary:
			return SystemResult.failure("设施快照必须是 Dictionary。")
		var validation := facility.can_load_save_data(saved_facilities[raw_instance_id])
		if not validation.succeeded:
			return SystemResult.failure("设施 %s 无法恢复：%s" % [instance_id, validation.message])
	return SystemResult.success("区域存档有效。")


# 静默恢复存档中存在的设施；当前新增设施保留场景默认状态。
# data：已经通过 can_load_save_data() 预检的区域快照。
func load_save_data(data: Dictionary, saved_day: int = GameClockService.get_day()) -> SystemResult:
	var validation := can_load_save_data(data, saved_day)
	if not validation.succeeded:
		return validation
	var facility_result := load_facility_save_data(data, saved_day)
	if not facility_result.succeeded:
		return facility_result
	return load_resource_save_data(data)


# 静默恢复设施状态，不提前生成动态资源。
# data：已经通过 can_load_save_data() 预检的区域快照。
func load_facility_save_data(data: Dictionary, saved_day: int = GameClockService.get_day()) -> SystemResult:
	var validation := can_load_save_data(data, saved_day)
	if not validation.succeeded:
		return validation

	var saved_facilities := data["facilities"] as Dictionary
	var current_facilities := _get_facility_by_instance_id()
	var instance_ids: Array[String] = []
	for raw_instance_id: Variant in saved_facilities:
		instance_ids.append(String(raw_instance_id))
	instance_ids.sort()

	for instance_id: String in instance_ids:
		var facility := current_facilities[StringName(instance_id)] as FacilitySaveComp
		var restore_result := facility.load_save_data(saved_facilities[instance_id])
		if not restore_result.succeeded:
			return SystemResult.failure("设施 %s 恢复失败：%s" % [instance_id, restore_result.message])
	return SystemResult.success("区域设施状态已经恢复。")


# 在最终导航建立后恢复动态资源及其导航阻挡。
# data：已经通过 can_load_save_data() 预检的区域快照。
func load_resource_save_data(data: Dictionary) -> SystemResult:
	var resource_result := region_ctrl.region_resource_ctrl.load_save_data(data["resources"])
	if not resource_result.succeeded:
		return resource_result
	return SystemResult.success("区域动态资源已经恢复。")


# 按设施 instance_id 文本升序返回稳定列表。
# 形参：无。
func _get_sorted_facilities() -> Array[FacilitySaveComp]:
	var result := facilities.duplicate()
	result.sort_custom(func(left: FacilitySaveComp, right: FacilitySaveComp) -> bool:
		return String(left.get_facility_instance_id()) < String(right.get_facility_instance_id())
	)
	return result


# 按稳定 instance_id 建立当前区域设施索引。
# 形参：无。
func _get_facility_by_instance_id() -> Dictionary[StringName, FacilitySaveComp]:
	var result: Dictionary[StringName, FacilitySaveComp] = {}
	for facility: FacilitySaveComp in facilities:
		if is_instance_valid(facility):
			result[facility.get_facility_instance_id()] = facility
	return result


# 判断存档值是否为大于零的有限整数。
# value：准备验证的 next_drop_index。
func _is_saved_positive_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number > 0.0
