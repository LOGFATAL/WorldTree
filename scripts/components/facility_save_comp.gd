extends Node
class_name FacilitySaveComp

# 普通设施存档聚合组件：显式保存设施等级、存储容器和可选加工状态。
# 世界树使用专属 WorldTreeCtrl，不得挂载本组件。

# 当前普通设施的身份组件。
@export var facility_comp: FacilityComp = null

# 当前设施需要持久化的全部存储组装配器。
@export var storage_binders: Array[FacilityStorageBinder] = []

# 当前设施可选的加工组件。
@export var processing_comp: ProcessingComp = null

# 当前设施可选的修复派生状态组件。
@export var facility_repair_comp: FacilityRepairComp = null


# 节点就绪时验证设施身份、存储键和可选组件归属。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(facility_comp), "FacilitySaveComp：缺少 FacilityComp。")
	assert(facility_comp.facility_id != WorldTreeCtrl.WORLD_TREE_FACILITY_ID, "FacilitySaveComp：世界树必须使用专属存档。")
	assert(not facility_comp.instance_id.is_empty(), "FacilitySaveComp：设施缺少稳定 instance_id。")

	var storage_keys: Dictionary[StringName, bool] = {}
	for binder: FacilityStorageBinder in storage_binders:
		assert(is_instance_valid(binder), "FacilitySaveComp：storage_binders 包含空引用。")
		assert(binder.facility_comp == facility_comp, "FacilitySaveComp：Binder 必须属于同一设施。")
		assert(not storage_keys.has(binder.storage_key), "FacilitySaveComp：同一设施存在重复 storage_key。")
		storage_keys[binder.storage_key] = true

	if processing_comp != null:
		assert(processing_comp.facility_comp == facility_comp, "FacilitySaveComp：ProcessingComp 必须属于同一设施。")
	if facility_repair_comp != null:
		assert(facility_repair_comp.facility_comp == facility_comp, "FacilitySaveComp：FacilityRepairComp 必须属于同一设施。")


# 返回当前设施的稳定实例 ID。
# 形参：无。
func get_facility_instance_id() -> StringName:
	return facility_comp.instance_id if is_instance_valid(facility_comp) else &""


# 导出当前设施等级、全部容器和可选加工状态。
# 形参：无。
func get_save_data() -> Dictionary:
	var containers := {}
	for binder: FacilityStorageBinder in _get_sorted_binders():
		containers[String(binder.storage_key)] = binder.container.get_slot_save_data()

	var data := {
		"facility_id": facility_comp.facility_id,
		"level": facility_comp.level,
		"containers": containers,
	}
	if is_instance_valid(processing_comp):
		data["processing"] = processing_comp.get_save_data()
	return data


# 无副作用地验证设施身份、保存等级、存储结构和可选加工状态。
# data：RegionSaveCtrl 按当前 instance_id 找到的设施快照。
func can_load_save_data(data: Dictionary) -> SystemResult:
	if not is_instance_valid(facility_comp) or not facility_comp.is_valid_facility():
		return SystemResult.failure("设施存档组件缺少有效身份。")
	if not _has_exact_keys(data, ["facility_id", "level", "containers"], ["processing"]):
		return SystemResult.failure("设施存档字段无效。")
	if not _is_saved_nonnegative_integer(data["level"]) or not _is_saved_positive_integer(data["facility_id"]):
		return SystemResult.failure("设施存档身份或等级无效。")
	if int(data["facility_id"]) != facility_comp.facility_id:
		return SystemResult.failure("设施存档 facility_id 与场景实例不一致。")
	if not data["containers"] is Dictionary:
		return SystemResult.failure("设施存档 containers 必须是 Dictionary。")

	var containers := data["containers"] as Dictionary
	var binder_by_key := _get_binder_by_key()
	if containers.size() != binder_by_key.size():
		return SystemResult.failure("设施存档 storage_key 集合与当前场景不一致。")

	var saved_level := int(data["level"])
	if saved_level == 0 and not is_instance_valid(facility_repair_comp):
		return SystemResult.failure("不可修复设施不能恢复为 Level 0。")

	for raw_key: Variant in containers:
		if not raw_key is String or String(raw_key).is_empty():
			return SystemResult.failure("设施存档包含非法 storage_key。")
		var storage_key := StringName(String(raw_key))
		var binder := binder_by_key.get(storage_key) as FacilityStorageBinder
		if not is_instance_valid(binder) or not containers[raw_key] is Array:
			return SystemResult.failure("设施存档包含当前场景不存在的 storage_key。")
		var slots := containers[raw_key] as Array
		if saved_level > 0 and not binder.can_restore_level(saved_level, slots):
			return SystemResult.failure("设施容器与保存等级配置不兼容。")
		if saved_level == 0 and not binder.container.can_restore_slot_save_data(slots):
			return SystemResult.failure("Level 0 设施容器内容与场景默认槽位不兼容。")

	if data.has("processing"):
		if not is_instance_valid(processing_comp) or not data["processing"] is Dictionary:
			return SystemResult.failure("设施存档包含当前场景不支持的加工状态。")
		var processing_validation := processing_comp.can_load_save_data(data["processing"], saved_level)
		if not processing_validation.succeeded:
			return processing_validation
	return SystemResult.success("设施存档有效。")


# 静默恢复设施结构、容器、等级、加工状态和修复派生状态。
# data：已经通过 can_load_save_data() 预检的设施快照。
func load_save_data(data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation

	var saved_level := int(data["level"])
	var containers := data["containers"] as Dictionary
	if saved_level > 0:
		for binder: FacilityStorageBinder in _get_sorted_binders():
			if not binder.apply_level(saved_level, false):
				return SystemResult.failure("设施存储结构恢复失败。")

	for binder: FacilityStorageBinder in _get_sorted_binders():
		var slots := containers[String(binder.storage_key)] as Array
		if not binder.container.restore_slot_save_data(slots, false):
			return SystemResult.failure("设施容器内容恢复失败。")

	if not facility_comp.restore_level(saved_level):
		return SystemResult.failure("设施等级恢复失败。")
	if data.has("processing"):
		var processing_result := processing_comp.load_save_data(data["processing"])
		if not processing_result.succeeded:
			return processing_result
	if is_instance_valid(facility_repair_comp):
		facility_repair_comp.sync_from_level()
	return SystemResult.success("设施状态已经恢复。")


# 按 storage_key 文本升序返回稳定的 Binder 列表。
# 形参：无。
func _get_sorted_binders() -> Array[FacilityStorageBinder]:
	var result := storage_binders.duplicate()
	result.sort_custom(func(left: FacilityStorageBinder, right: FacilityStorageBinder) -> bool:
		return String(left.storage_key) < String(right.storage_key)
	)
	return result


# 按 storage_key 建立当前设施 Binder 索引。
# 形参：无。
func _get_binder_by_key() -> Dictionary[StringName, FacilityStorageBinder]:
	var result: Dictionary[StringName, FacilityStorageBinder] = {}
	for binder: FacilityStorageBinder in storage_binders:
		if is_instance_valid(binder):
			result[binder.storage_key] = binder
	return result


# 判断字典是否只包含全部必填键和允许的可选键。
# data：准备检查的设施存档。
# required_keys：必须存在的键。
# optional_keys：允许存在但不强制的键。
func _has_exact_keys(data: Dictionary, required_keys: Array, optional_keys: Array = []) -> bool:
	for key: String in required_keys:
		if not data.has(key):
			return false
	for key: Variant in data:
		if not key is String or (not required_keys.has(key) and not optional_keys.has(key)):
			return false
	return true


# 判断存档值是否为大于零的有限整数。
# value：准备检查的 JSON 数字。
func _is_saved_positive_integer(value: Variant) -> bool:
	return _is_saved_nonnegative_integer(value) and float(value) > 0.0


# 判断存档值是否为大于等于零的有限整数。
# value：准备检查的 JSON 数字。
func _is_saved_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number >= 0.0
