extends Resource
class_name GatheringRuleDef

# 采集规则定义：描述一次采集会产出什么资源，以及未来可能使用的冷却时间。

# 采集规则稳定 ID；用于调试、数据查询和未来不同采集点区分。
@export var gather_id: StringName = &"gathering_rule"

# 采集规则显示名；用于 HUD、反馈文本和调试输出。
@export var display_name: String = "采集"

# 采集产出资源数组；每个元素应当是 ResourceStackDef。
@export var outputs: Array[Resource] = []

# 采集冷却时间；当前 MVP 暂不使用，0 表示可以连续采集。
@export var cooldown_seconds: float = 0.0


# 返回有效产出资源数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_output_stacks() -> Array[ResourceStackDef]:
	var valid_stacks: Array[ResourceStackDef] = []
	for raw_stack in outputs:
		var stack_def: ResourceStackDef = raw_stack as ResourceStackDef
		if stack_def == null:
			continue
		if not stack_def.is_valid_stack():
			continue
		valid_stacks.append(stack_def)
	return valid_stacks


# 返回安全冷却时间，避免负数进入未来采集计时逻辑。
# 形参：无。
func get_safe_cooldown_seconds() -> float:
	if cooldown_seconds < 0.0:
		return 0.0
	return cooldown_seconds
