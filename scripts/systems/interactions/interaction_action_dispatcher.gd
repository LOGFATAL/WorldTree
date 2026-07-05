extends Node
class_name InteractionActionDispatcher

# 交互动作分发器：把已经路由好的 action_id 分发给支持它的执行器。
# 它不做 interaction_id -> action_id 的翻译，也不直接写玩法规则。

# 可选执行器路径列表；场景里也可以让执行器在 _ready() 时主动 register_executor(self)。
@export var executor_paths: Array[NodePath] = []

# 运行时注册到分发器的执行器列表。
var _executors: Array[InteractionActionExecutor] = []


# 场景就绪后解析导出的执行器路径。
# 形参：无。
func _ready() -> void:
	_resolve_exported_executors()


# 注册一个交互动作执行器。
# 形参 executor：实现 InteractionActionExecutor 接口的节点。
func register_executor(executor: InteractionActionExecutor) -> void:
	if executor == null:
		return
	if _executors.has(executor):
		return
	_executors.append(executor)


# 取消注册一个交互动作执行器。
# 形参 executor：要从分发器移除的执行器。
func unregister_executor(executor: InteractionActionExecutor) -> void:
	if executor == null:
		return
	_executors.erase(executor)


# 分发一个交互上下文；找到第一个支持 action_id 的执行器后立即执行。
# 形参 context：本次交互上下文，必须包含 action_id。
func dispatch_context(context: InteractionContext) -> ActionResult:
	if context == null:
		return ActionResult.make_failure("交互上下文为空。")
	if String(context.action_id) == "":
		return ActionResult.make_failure("交互缺少 action_id。", context.action_id, context.interaction_id, {}, context)

	for executor in _executors:
		if executor == null:
			continue
		if not executor.can_execute_interaction_action(context.action_id):
			continue
		return executor.execute_interaction_context(context)

	return ActionResult.make_failure("没有系统能处理交互：%s" % context.action_id, context.action_id, context.interaction_id, {}, context)


# 分发基础 action 参数；会先打包成 InteractionContext。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；interactor：触发主体；runtime_instance_id：运行时实例 ID；target_node：交互目标节点。
func dispatch_action(action_id: StringName, interaction_id: StringName, interactor: Node, runtime_instance_id: StringName = &"", target_node: Node = null) -> ActionResult:
	var context: InteractionContext = InteractionContext.from_values(interaction_id, runtime_instance_id, interactor, target_node, action_id)
	return dispatch_context(context)


# 返回当前已注册执行器数量，供调试面板或测试检查。
# 形参：无。
func get_executor_count() -> int:
	return _executors.size()


# 解析场景中导出的执行器路径。
# 形参：无。
func _resolve_exported_executors() -> void:
	for executor_path in executor_paths:
		var executor: InteractionActionExecutor = get_node_or_null(executor_path) as InteractionActionExecutor
		if executor == null:
			push_warning("InteractionActionDispatcher: executor path not found: %s" % executor_path)
			continue
		register_executor(executor)