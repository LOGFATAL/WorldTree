extends SystemResult
class_name ActionResult

# 交互动作结果：在 SystemResult 基础上补充 action_id 和 interaction_id。
# 采集、净化、供水、修复等交互动作可以用它统一返回成功/失败与反馈信息。

# 被执行的动作 ID。
var action_id: StringName = &""

# 原始交互 ID。
var interaction_id: StringName = &""

# 本次交互上下文；可为空，避免结果对象强制依赖具体场景节点。
var context: InteractionContext = null


# 配置交互动作结果并返回自身。
# 形参 success_value：是否成功；message_value：反馈文本；action_value：动作 ID；interaction_value：交互 ID；changes_value：变化数据；context_value：交互上下文。
func setup_action(success_value: bool, message_value: String, action_value: StringName, interaction_value: StringName, changes_value: Dictionary = {}, context_value: InteractionContext = null) -> ActionResult:
	setup(success_value, message_value, changes_value)
	action_id = action_value
	interaction_id = interaction_value
	context = context_value
	return self


# 创建成功结果。
# 形参 message_value：反馈文本；action_value：动作 ID；interaction_value：交互 ID；changes_value：变化数据；context_value：交互上下文。
static func make_success(message_value: String = "", action_value: StringName = &"", interaction_value: StringName = &"", changes_value: Dictionary = {}, context_value: InteractionContext = null) -> ActionResult:
	var result: ActionResult = ActionResult.new()
	result.setup_action(true, message_value, action_value, interaction_value, changes_value, context_value)
	return result


# 创建失败结果。
# 形参 message_value：反馈文本；action_value：动作 ID；interaction_value：交互 ID；changes_value：变化数据；context_value：交互上下文。
static func make_failure(message_value: String = "", action_value: StringName = &"", interaction_value: StringName = &"", changes_value: Dictionary = {}, context_value: InteractionContext = null) -> ActionResult:
	var result: ActionResult = ActionResult.new()
	result.setup_action(false, message_value, action_value, interaction_value, changes_value, context_value)
	return result


# 返回可调试或未来存档查看的字典快照。
# 形参：无。
func to_dictionary() -> Dictionary:
	var snapshot: Dictionary = super.to_dictionary()
	snapshot["action_id"] = String(action_id)
	snapshot["interaction_id"] = String(interaction_id)
	if context != null:
		snapshot["context"] = context.to_dictionary()
	return snapshot