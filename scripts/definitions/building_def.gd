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

# 复苏前尝试修复时显示的反馈模板。
@export_multiline var not_ready_feedback: String = "废墟周围还没有复苏。先给世界树供水并睡一觉。"

# 资源不足时显示的反馈模板；可使用 {building_name} 和 {missing_cost}。
@export_multiline var missing_cost_feedback: String = "修复 {building_name} 需要 {missing_cost}。先完成第一次复苏。"

# 修复成功时显示的反馈模板；可使用 {building_name}、{costs}、{purifier_name}、{purifier_level}、{purifier_inputs}、{purifier_outputs}。
@export_multiline var repair_success_feedback: String = "{building_name} 已修复，消耗 {costs}。{purifier_name} 升级到 {purifier_level} 级：{purifier_inputs} -> {purifier_outputs}。"

# 已经修复后再次交互时显示的反馈模板。
@export_multiline var already_repaired_feedback: String = "{building_name} 已经修复。{purifier_name} 当前为 {purifier_level} 级：{purifier_inputs} -> {purifier_outputs}。"

# 修复状态写入失败时显示的反馈模板；可使用 {building_name}。
@export_multiline var repair_failed_feedback: String = "{building_name} 修复失败，资源已返还。"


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


# 根据传入字段格式化建筑反馈模板。
# 形参 template：反馈模板；values：模板字段字典。
func format_feedback(template: String, values: Dictionary) -> String:
	var message: String = template
	for key in values.keys():
		message = message.replace("{%s}" % str(key), str(values[key]))
	return message
