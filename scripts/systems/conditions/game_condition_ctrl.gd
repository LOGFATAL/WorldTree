extends Node
class_name GameConditionCtrl

# 共享只读条件查询入口：只解析正式状态所有者并执行无副作用数值比较。

@export var facility_registry_ctrl: FacilityRegistryCtrl = null


func _ready() -> void:
	assert(is_instance_valid(facility_registry_ctrl), "GameConditionCtrl：缺少 FacilityRegistryCtrl。")


# 求值一条首版只读条件；overrides 使用 (type, target_id) 到预期整数值的映射。
func evaluate(condition: GlobalConfig.Condition, overrides: Dictionary = {}) -> SystemResult:
	if condition == null:
		return SystemResult.failure("条件不能为空。")
	if condition.type != GlobalConfig.CondType.BUILDING_LEVEL:
		return SystemResult.failure("当前只支持 BUILDING_LEVEL 条件。")
	if condition.opt not in [
		GlobalConfig.CondOpt.GTE,
		GlobalConfig.CondOpt.GT,
		GlobalConfig.CondOpt.EQ,
		GlobalConfig.CondOpt.LTE,
		GlobalConfig.CondOpt.LT,
	]:
		return SystemResult.failure("条件使用了未支持的判断方式。")
	if condition.target_id <= 0 or condition.target_value <= 0:
		return SystemResult.failure("条件目标无效。")

	var key := Vector2i(condition.type, condition.target_id)
	var current_value := 0
	if overrides.has(key):
		var override_value: Variant = overrides[key]
		if not override_value is int or int(override_value) < 0:
			return SystemResult.failure("条件预期值必须是非负整数。")
		current_value = int(override_value)
	else:
		if not is_instance_valid(facility_registry_ctrl):
			return SystemResult.failure("条件查询缺少设施注册表。")
		var facility_result := facility_registry_ctrl.get_unique_facility_by_type(condition.target_id)
		if not facility_result.succeeded:
			return SystemResult.failure("BUILDING_LEVEL 条件不可判断：%s" % facility_result.message)
		var facility := facility_result.changes.get("facility") as FacilityComp
		if not is_instance_valid(facility):
			return SystemResult.failure("BUILDING_LEVEL 条件返回了无效设施。")
		current_value = facility.level

	var satisfied := _compare(current_value, condition.target_value, condition.opt)
	return SystemResult.success("条件求值完成。", {"satisfied": satisfied, "current_value": current_value})


# 按 AND 语义求值一组条件；正常不满足仍返回成功。
func evaluate_all(conditions: Array, overrides: Dictionary = {}) -> SystemResult:
	for raw_condition: Variant in conditions:
		var condition := raw_condition as GlobalConfig.Condition
		if condition == null:
			return SystemResult.failure("条件列表包含无效记录。")
		var result := evaluate(condition, overrides)
		if not result.succeeded:
			return result
		if not bool(result.changes.get("satisfied", false)):
			return SystemResult.success("条件未全部满足。", {"satisfied": false})
	return SystemResult.success("条件全部满足。", {"satisfied": true})


func _compare(current_value: int, target_value: int, opt: int) -> bool:
	match opt:
		GlobalConfig.CondOpt.GTE:
			return current_value >= target_value
		GlobalConfig.CondOpt.GT:
			return current_value > target_value
		GlobalConfig.CondOpt.EQ:
			return current_value == target_value
		GlobalConfig.CondOpt.LTE:
			return current_value <= target_value
		GlobalConfig.CondOpt.LT:
			return current_value < target_value
	return false
