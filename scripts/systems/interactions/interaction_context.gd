extends RefCounted
class_name InteractionContext

# 交互上下文：把一次交互发生时的关键信息打包，避免函数签名越来越长。
# 它适合传给交互分发器、执行器、日志和未来存档/回放工具。

# 原始交互类型 ID，例如 simple_purifier。
var interaction_id: StringName = &""

# 运行时实例 ID，例如 purifier_0007；静态场景中可使用节点名兜底。
var runtime_instance_id: StringName = &""

# 路由后的动作 ID，例如 use_simple_purifier。
var action_id: StringName = &""

# 触发交互的主体节点，通常是 Player。
var interactor: Node = null

# 被交互的目标节点，通常是 InteractionArea。
var target_node: Node = null


# 写入上下文基础信息并返回自身。
# 形参 interaction_value：交互类型 ID；instance_value：运行时实例 ID；interactor_value：触发主体；target_value：目标节点；action_value：动作 ID。
func setup(interaction_value: StringName, instance_value: StringName, interactor_value: Node, target_value: Node = null, action_value: StringName = &"") -> InteractionContext:
	interaction_id = interaction_value
	runtime_instance_id = instance_value
	interactor = interactor_value
	target_node = target_value
	action_id = action_value
	return self


# 创建一个上下文对象。
# 形参 interaction_value：交互类型 ID；instance_value：运行时实例 ID；interactor_value：触发主体；target_value：目标节点；action_value：动作 ID。
static func from_values(interaction_value: StringName, instance_value: StringName, interactor_value: Node, target_value: Node = null, action_value: StringName = &"") -> InteractionContext:
	var context: InteractionContext = InteractionContext.new()
	context.setup(interaction_value, instance_value, interactor_value, target_value, action_value)
	return context


# 判断上下文是否有可用交互 ID。
# 形参：无。
func is_valid() -> bool:
	return String(interaction_id) != ""


# 返回可调试查看的字典快照，不直接保存节点引用。
# 形参：无。
func to_dictionary() -> Dictionary:
	var interactor_name: String = ""
	if interactor != null:
		interactor_name = interactor.name

	var target_name: String = ""
	if target_node != null:
		target_name = target_node.name

	return {
		"interaction_id": String(interaction_id),
		"runtime_instance_id": String(runtime_instance_id),
		"action_id": String(action_id),
		"interactor": interactor_name,
		"target_node": target_name,
	}