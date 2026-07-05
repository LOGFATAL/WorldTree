extends Resource
class_name BuildingDef

# 建筑定义：描述建筑的稳定 ID、修复消耗和修复后解锁效果，不保存运行时状态。

# 建筑稳定 ID；用于交互、存档和运行时状态表。
@export var building_id: StringName = &"building"

# 建筑显示名；用于 HUD、提示文本和调试输出。
@export var display_name: String = "建筑"

# 修复所需资源数组；每个元素应当是 ResourceStackDef。
@export var repair_costs: Array[Resource] = []

# 修复后解锁的净化器等级；1 表示不提升，2 表示解锁二级净化器。
@export var unlocks_purifier_level: int = 1


# 返回有效修复消耗数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_repair_cost_stacks() -> Array[ResourceStackDef]:
	var valid_stacks: Array[ResourceStackDef] = []
	for raw_stack in repair_costs:
		var stack_def: ResourceStackDef = raw_stack as ResourceStackDef
		if stack_def == null:
			continue
		if not stack_def.is_valid_stack():
			continue
		valid_stacks.append(stack_def)
	return valid_stacks