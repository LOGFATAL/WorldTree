extends Node
class_name InteractionActionExecutor

# 交互动作执行器基类：定义“系统如何执行 action_id”的统一接口。
# 子类负责判断自己支持哪些 action，并执行对应玩法；路由器只负责把 interaction_id 翻译成 action_id。


# 返回本执行器支持的 action_id 列表。
# 形参：无。
func get_supported_interaction_actions() -> Array[StringName]:
	return []


# 判断本执行器是否支持指定 action。
# 形参 action_id：由 InteractionRouter 解析出的动作 ID。
func can_execute_interaction_action(action_id: StringName) -> bool:
	return get_supported_interaction_actions().has(action_id)


# 按交互上下文执行 action；基类会转成旧式参数入口，方便子类逐步迁移。
# 形参 context：本次交互上下文，包含 interaction_id、runtime_instance_id、interactor 和 target_node。
func execute_interaction_context(context: InteractionContext) -> ActionResult:
	if context == null:
		return ActionResult.make_failure("交互上下文为空。")
	return execute_interaction_action(context.action_id, context.interaction_id, context.interactor)


# 执行指定 action；基类不执行任何玩法，只返回失败结果。
# 形参 action_id：由 InteractionRouter 解析出的动作 ID；interaction_id：原始交互类型 ID；interactor：触发交互的主体节点。
func execute_interaction_action(action_id: StringName, interaction_id: StringName, interactor: Node) -> ActionResult:
	return ActionResult.make_failure("执行器未实现 action。", action_id, interaction_id)
