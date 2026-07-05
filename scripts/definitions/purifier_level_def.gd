extends Resource
class_name PurifierLevelDef

# 净化器等级定义：描述某一级净化器的消耗、产出、升级费用和特殊效果，不保存运行时状态。

# 等级编号；1 表示基础等级，后续升级使用 2、3、4 等稳定数字。
@export var level: int = 1

# 等级显示名；用于调试、HUD 或未来建筑面板。
@export var display_name: String = "1级"

# 本级净化时消耗的资源数组；每个元素应当是 ResourceStackDef。
@export var inputs: Array[Resource] = []

# 本级净化时产出的资源数组；每个元素应当是 ResourceStackDef。
@export var outputs: Array[Resource] = []

# 升到本级需要的资源数组；当前 MVP 仍由建筑修复触发升级，后续直接升级系统会读取它。
@export var upgrade_costs: Array[Resource] = []

# 本级附带的特殊效果数组；每个元素应当是 PurifierEffectDef，当前只作为数据占位。
@export var effects: Array[Resource] = []

# 单次处理耗时；0 表示当前 MVP 的即时处理。
@export var process_time_seconds: float = 0.0

# 本级内部储存容量；0 表示当前 MVP 暂不启用机器内部库存。
@export var storage_capacity: int = 0


# 返回安全等级，避免配置成 0 或负数后影响等级查找。
# 形参：无。
func get_safe_level() -> int:
	if level < 1:
		return 1
	return level


# 返回有效输入资源数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_input_stacks() -> Array[ResourceStackDef]:
	return _collect_resource_stacks(inputs)


# 返回有效输出资源数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_output_stacks() -> Array[ResourceStackDef]:
	return _collect_resource_stacks(outputs)


# 返回有效升级消耗数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_upgrade_cost_stacks() -> Array[ResourceStackDef]:
	return _collect_resource_stacks(upgrade_costs)


# 返回有效特殊效果数组，会过滤缺少 effect_type 的配置。
# 形参：无。
func get_effect_defs() -> Array[PurifierEffectDef]:
	var valid_effects: Array[PurifierEffectDef] = []
	for raw_effect in effects:
		var effect_def: PurifierEffectDef = raw_effect as PurifierEffectDef
		if effect_def == null:
			continue
		if not effect_def.is_valid_effect():
			continue
		valid_effects.append(effect_def)
	return valid_effects


# 返回安全处理耗时，避免负数时间进入后续处理队列。
# 形参：无。
func get_safe_process_time_seconds() -> float:
	if process_time_seconds < 0.0:
		return 0.0
	return process_time_seconds


# 返回安全储存容量，避免负数容量影响后续机器库存。
# 形参：无。
func get_safe_storage_capacity() -> int:
	if storage_capacity < 0:
		return 0
	return storage_capacity


# 从 Resource 数组中收集有效 ResourceStackDef。
# 形参 raw_stacks：Inspector 或 .tres 中配置的原始 Resource 数组。
func _collect_resource_stacks(raw_stacks: Array[Resource]) -> Array[ResourceStackDef]:
	var valid_stacks: Array[ResourceStackDef] = []
	for raw_stack in raw_stacks:
		var stack_def: ResourceStackDef = raw_stack as ResourceStackDef
		if stack_def == null:
			continue
		if not stack_def.is_valid_stack():
			continue
		valid_stacks.append(stack_def)
	return valid_stacks