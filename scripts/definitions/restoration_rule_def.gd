extends Resource
class_name RestorationRuleDef

# 复苏规则定义：描述一次夜晚吸收后如何触发复苏、解锁标记、奖励资源和反馈文本。
# 它只保存静态配置，不保存运行时状态；是否已经复苏由 RestorationState 保存。

# 复苏规则稳定 ID；用于场景引用、调试和后续多区域复苏区分。
@export var rule_id: StringName = &"root_surface_first_revival"

# 复苏规则显示名；用于调试、HUD 或未来规则面板。
@export var display_name: String = "根部地表首次复苏"

# 触发本规则至少需要在夜晚吸收的世界树储水数量。
@export var required_absorbed_tree_water: int = 1

# 触发后是否把首片土地标记为已复苏。
@export var revive_first_patch: bool = true

# 触发后是否显现根下遗迹入口。
@export var reveal_root_cellar: bool = true

# 首次触发时发放的资源奖励；每个元素应当是 ResourceStackDef。
@export var rewards: Array[Resource] = []

# 首次触发成功时的反馈文本；支持 {day}、{absorbed_tree_water}、{rewards} 占位符。
@export_multiline var first_success_feedback: String = "第 {day} 天清晨：根须亮起，第一片土地复苏，并结出 {rewards}。"

# 已经复苏后再次吸收淡水时的反馈文本；支持 {day}、{absorbed_tree_water}、{rewards} 占位符。
@export_multiline var repeat_success_feedback: String = "第 {day} 天清晨：世界树继续吸收淡水，复苏气息在根间流动。"

# 夜晚没有足够储水时的反馈文本；支持 {day}、{absorbed_tree_water}、{rewards} 占位符。
@export_multiline var insufficient_water_feedback: String = "第 {day} 天清晨：昨夜没有淡水被吸收，土地依旧干涸。"


# 返回安全触发水量，避免配置成 0 或负数后无条件触发。
# 形参：无。
func get_required_absorbed_tree_water() -> int:
	if required_absorbed_tree_water < 1:
		return 1
	return required_absorbed_tree_water


# 判断给定吸收量是否满足本规则。
# 形参 absorbed_tree_water：夜晚实际吸收的世界树储水数量。
func can_apply(absorbed_tree_water: int) -> bool:
	return absorbed_tree_water >= get_required_absorbed_tree_water()


# 返回有效奖励资源数组，会过滤空资源 ID 或非正数量。
# 形参：无。
func get_reward_stacks() -> Array[ResourceStackDef]:
	var valid_stacks: Array[ResourceStackDef] = []
	for raw_stack in rewards:
		var stack_def: ResourceStackDef = raw_stack as ResourceStackDef
		if stack_def == null:
			continue
		if not stack_def.is_valid_stack():
			continue
		valid_stacks.append(stack_def)
	return valid_stacks


# 格式化反馈文本。
# 形参 template：包含占位符的原始文本；day：当前天数；absorbed_tree_water：夜晚吸收量；rewards_text：已经格式化好的奖励文本。
func format_feedback(template: String, day: int, absorbed_tree_water: int, rewards_text: String) -> String:
	var message: String = template
	message = message.replace("{day}", str(day))
	message = message.replace("{absorbed_tree_water}", str(absorbed_tree_water))
	message = message.replace("{rewards}", rewards_text)
	return message
