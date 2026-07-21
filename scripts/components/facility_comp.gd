extends InteractionSourceComp
class_name FacilityComp

# 设施实例身份组件：保存设施配置 ID 和当前等级。
# 采集、存储、生产等系统通过这个组件定位 Luban 配置。

# 设施等级正式变化后发出。
# previous_level：变化前的设施等级。
# current_level：变化后的设施等级。
signal level_changed(previous_level: int, current_level: int)

# 对应 facility.catalog 中的设施 ID。
@export var facility_id: int = 0

# 当前设施等级，用于查询 collection、storage 等表中的等级配置。
@export_range(0, 999, 1) var level: int = 1

# 节点进入场景树后检查设施配置，并准备实例 ID。
# 形参：无。
func _ready() -> void:
	if facility_id <= 0 or level < 0:
		GameLog.error(GameLog.FACILITY, "设施身份配置无效。", {
			"node": get_parent().name,
			"facility_id": facility_id,
			"level": level,
		})
		return
	if get_interaction_object_kind() != GlobalConfig.ObjectKind.FACILITY:
		GameLog.error(GameLog.FACILITY, "设施 ID 没有映射到 FACILITY。", {"facility_id": facility_id})
		assert(false, "FacilityComp：设施 ID 必须映射到 FACILITY。")
		return

	_prepare_interaction_instance_id(StringName("facility_%d" % facility_id))

	if instance_id.is_empty():
		GameLog.error(GameLog.FACILITY, "设施没有有效的实例 ID。", {
			"node": get_parent().name,
			"facility_id": facility_id,
		})


# 判断当前设施身份是否完整有效。
# 形参：无。
func is_valid_facility() -> bool:
	return (
		facility_id > 0
		and level >= 0
		and not instance_id.is_empty()
		and get_interaction_object_kind() == GlobalConfig.ObjectKind.FACILITY
	)


# 返回当前设施配置 ID。
# 形参：无。
func get_interaction_object_id() -> int:
	return facility_id


# 判断设施身份是否满足公共交互合同。
# 形参：无。
func is_interaction_source_valid() -> bool:
	return is_valid_facility()


# 把设施提升到指定等级，并在状态写入后发送等级变化信号。
# new_level：准备设置的新设施等级；必须大于等于当前等级。
func set_level(new_level: int) -> void:
	if new_level < level:
		GameLog.error(GameLog.FACILITY, "普通设施等级变更不能回退。", {
			"instance_id": instance_id,
			"current_level": level,
			"requested_level": new_level,
		})
		assert(false, "FacilityComp：设施等级不能降低。")
		return
	if new_level == level:
		return

	var previous_level := level
	level = new_level
	level_changed.emit(previous_level, level)
	interaction_state_changed.emit()


# 静默恢复存档等级，允许从场景默认等级恢复到更低等级。
# saved_level：存档中已经通过上层预检的设施等级。
func restore_level(saved_level: int) -> bool:
	if saved_level < 0:
		return false

	var changed := level != saved_level
	level = saved_level
	if changed:
		interaction_state_changed.emit()
	return true
