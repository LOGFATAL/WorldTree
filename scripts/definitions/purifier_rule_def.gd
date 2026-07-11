extends Resource
class_name PurifierRuleDef

# 净化规则定义：描述净化器的一次基础资源转换，不保存运行时状态。
# 规则稳定 ID；用于调试、平衡表和未来多净化器规则区分。
@export var rule_id: StringName = &"simple_purifier_rule"

# 输入资源 ID；当前基础规则为 polluted_water。
@export var input_resource_id: StringName = &"polluted_water"

# 每次净化消耗的输入数量。
@export var input_amount: int = 1

# 输出资源 ID；当前基础规则为 clean_water。
@export var output_resource_id: StringName = &"clean_water"

# 每次净化的基础输出数量；建筑修复加成由建筑定义提供。
@export var output_amount: int = 1


# 返回安全的输入数量，避免配置为负数导致资源反向变化。
# 形参：无。
func get_safe_input_amount() -> int:
	if input_amount < 0:
		return 0
	return input_amount


# 返回安全的输出数量，避免配置为负数导致资源反向变化。
# 形参：无。
func get_safe_output_amount() -> int:
	if output_amount < 0:
		return 0
	return output_amount
