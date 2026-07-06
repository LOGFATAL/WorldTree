extends Resource
class_name WorldTreeStageDef

# 世界树阶段定义：描述一个世界树阶段的名称、描述、进入本阶段的消耗和解锁说明。
# 它只保存静态配置；当前处于哪个阶段由 WorldTreeStageState 保存。

# 阶段稳定 ID；用于场景、存档和后续数据表引用。
@export var stage_id: StringName = &"world_tree_stage"

# 阶段数字序号；用于 HUD 排序和显示，1 表示初始阶段。
@export var stage_index: int = 1

# 阶段显示名；用于 HUD、反馈和未来世界树面板。
@export var display_name: String = "世界树阶段"

# 阶段描述；用于当前目标、调试或未来详情面板。
@export_multiline var description: String = ""

# 下一阶段 ID；为空表示当前是本切片的最高阶段。
@export var next_stage_id: StringName = &""

# 从上一阶段进入本阶段需要消耗的资源；每个元素应当是 ResourceStackDef。
@export var advance_costs: Array[Resource] = []

# 进入本阶段前是否要求首片土地已经复苏。
@export var requires_first_revival: bool = false

# 进入本阶段后显示给玩家的解锁说明；当前只做文本展示，后续可接具体系统开关。
@export var unlock_labels: PackedStringArray = PackedStringArray()

# 成功进入本阶段时的反馈文本；支持 {stage_name}、{costs}、{unlocks} 占位符。
@export_multiline var advance_success_feedback: String = "世界树进入「{stage_name}」，消耗 {costs}。{unlocks}"

# 条件不足时的反馈文本；支持 {stage_name}、{costs}、{unlocks} 占位符。
@export_multiline var advance_blocked_feedback: String = "世界树还不能进入「{stage_name}」。需要 {costs}。"


# 返回安全阶段序号，避免配置成 0 或负数后影响显示。
# 形参：无。
func get_safe_stage_index() -> int:
	if stage_index < 1:
		return 1
	return stage_index


# 返回有效升级消耗数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_advance_cost_stacks() -> Array[ResourceStackDef]:
	var valid_stacks: Array[ResourceStackDef] = []
	for raw_stack in advance_costs:
		var stack_def: ResourceStackDef = raw_stack as ResourceStackDef
		if stack_def == null:
			continue
		if not stack_def.is_valid_stack():
			continue
		valid_stacks.append(stack_def)
	return valid_stacks


# 判断当前阶段是否还有下一阶段。
# 形参：无。
func has_next_stage() -> bool:
	return String(next_stage_id) != ""


# 返回解锁说明文本；没有解锁项时返回默认短句。
# 形参：无。
func get_unlock_text() -> String:
	if unlock_labels.is_empty():
		return "暂无新的解锁项。"
	return "解锁：" + "、".join(unlock_labels)


# 格式化阶段反馈文本。
# 形参 template：包含占位符的原始文本；costs_text：已格式化的消耗文本；unlocks_text：已格式化的解锁说明。
func format_feedback(template: String, costs_text: String, unlocks_text: String) -> String:
	var message: String = template
	message = message.replace("{stage_name}", display_name)
	message = message.replace("{costs}", costs_text)
	message = message.replace("{unlocks}", unlocks_text)
	return message
