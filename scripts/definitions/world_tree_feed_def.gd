extends Resource
class_name WorldTreeFeedDef

# 世界树供水定义：描述一次向世界树供水需要消耗什么、产出什么，不保存运行时状态。

# 供水规则稳定 ID；用于调试、存档迁移和后续多阶段供水规则区分。
@export var feed_id: StringName = &"root_surface_basic_feed"

# 供水规则显示名；用于 HUD、交互反馈和调试输出。
@export var display_name: String = "世界树供水"

# 供水消耗资源数组；每个元素应当是 ResourceStackDef。
@export var inputs: Array[Resource] = []

# 供水产出资源数组；每个元素应当是 ResourceStackDef。
@export var outputs: Array[Resource] = []


# 返回有效输入资源数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_input_stacks() -> Array[ResourceStackDef]:
	return _collect_resource_stacks(inputs)


# 返回有效输出资源数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_output_stacks() -> Array[ResourceStackDef]:
	return _collect_resource_stacks(outputs)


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