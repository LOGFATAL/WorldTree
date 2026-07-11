extends Resource
class_name ResourceStackDef

# 资源堆叠定义：描述一种资源和对应数量，常用于消耗、产出、升级费用等数组配置。

# 资源稳定 ID；必须对应 data/definitions/resources/ 中的 ResourceDef.resource_id。
@export var resource_id: StringName = &""

# 资源数量；小于 0 的配置会被 get_safe_amount() 视为 0。
@export var amount: int = 0


# 返回安全数量，避免负数配置造成资源反向变化。
# 形参：无。
func get_safe_amount() -> int:
	if amount < 0:
		return 0
	return amount


# 判断这条资源堆叠是否有效。
# 形参：无。
func is_valid_stack() -> bool:
	if String(resource_id) == "":
		return false
	return get_safe_amount() > 0


# 返回可存档或调试显示的字典快照。
# 形参：无。
func to_dictionary() -> Dictionary:
	return {
		"resource_id": String(resource_id),
		"amount": get_safe_amount(),
	}
