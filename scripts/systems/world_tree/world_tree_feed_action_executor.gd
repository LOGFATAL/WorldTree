extends InteractionActionExecutor
class_name WorldTreeFeedActionExecutor

# 世界树供水动作执行器：处理把淡水交给世界树的 action。
# 当前只负责资源转移，夜晚吸收和复苏结算仍由 WaterLoopState 处理。

# 交互动作分发器路径；就绪后会把自己注册进去。
@export var interaction_action_dispatcher_path: NodePath = NodePath("../InteractionActionDispatcher")

# 是否优先使用全局资源服务。
@export var use_global_resource_bank: bool = true

# 局部资源银行路径；仅在全局资源服务不可用时回退使用。
@export var resource_bank_path: NodePath = NodePath("../ResourceBank")

# 世界树供水规则 ID。
@export var world_tree_feed_id: StringName = GameIds.WORLD_TREE_FEED_ROOT_SURFACE_BASIC

# 已解析到的资源银行。
var _resource_bank: ResourceBank = null

# 已解析到的世界树供水定义。
var _world_tree_feed_def: WorldTreeFeedDef = null


# 场景就绪后解析依赖和规则，并注册为交互动作执行器。
# 形参：无。
func _ready() -> void:
	_resolve_resource_bank()
	_resolve_definition_exports()
	_register_action_executor()


# 返回本执行器支持的 action_id 列表。
# 形参：无。
func get_supported_interaction_actions() -> Array[StringName]:
	return [InteractionRouter.ACTION_FEED_WORLD_TREE]


# 执行世界树供水 action。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；interactor：触发交互的主体节点。
func execute_interaction_action(action_id: StringName, interaction_id: StringName, interactor: Node) -> ActionResult:
	if action_id != InteractionRouter.ACTION_FEED_WORLD_TREE:
		return ActionResult.make_failure("世界树供水执行器不支持该动作。", action_id, interaction_id)
	return _feed_world_tree(action_id, interaction_id, interactor)


# 把供水输入资源转换为世界树储水资源。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；_interactor：触发供水的主体节点。
func _feed_world_tree(action_id: StringName, interaction_id: StringName, _interactor: Node) -> ActionResult:
	if _resource_bank == null:
		return _fail("资源系统尚未就绪，暂时无法供水。", action_id, interaction_id)

	var input_stacks: Array[ResourceStackDef] = _get_input_stacks()
	var output_stacks: Array[ResourceStackDef] = _get_output_stacks()
	if input_stacks.size() == 0:
		return _fail("%s 缺少输入资源配置，暂时无法供水。" % _get_display_name(), action_id, interaction_id)
	if output_stacks.size() == 0:
		return _fail("%s 缺少输出资源配置，暂时无法供水。" % _get_display_name(), action_id, interaction_id)

	var missing_stack: ResourceStackDef = ResourceTransactionHelper.find_missing_resource_stack(_resource_bank, input_stacks)
	if missing_stack != null:
		return _fail("世界树需要 %s。先准备资源。" % ResourceTransactionHelper.resource_stack_to_label(missing_stack, _resource_bank, _get_definition_db()), action_id, interaction_id)

	ResourceTransactionHelper.spend_resource_stacks(_resource_bank, input_stacks)
	ResourceTransactionHelper.add_resource_stacks(_resource_bank, output_stacks)
	var message: String = "世界树收下 %s，转为 %s。储水：%d。回树屋睡觉结算。" % [
		ResourceTransactionHelper.format_resource_stacks(input_stacks, _resource_bank, _get_definition_db()),
		ResourceTransactionHelper.format_resource_stacks(output_stacks, _resource_bank, _get_definition_db()),
		_resource_bank.get_amount(GameIds.RESOURCE_TREE_WATER),
	]
	_set_feedback_message(message)
	return ActionResult.make_success(message, action_id, interaction_id)


# 解析资源银行。
# 形参：无。
func _resolve_resource_bank() -> void:
	_resource_bank = null
	if use_global_resource_bank:
		_resource_bank = get_node_or_null("/root/ResourceBankService") as ResourceBank
	if _resource_bank == null:
		_resource_bank = get_node_or_null(resource_bank_path) as ResourceBank


# 解析世界树供水定义。
# 形参：无。
func _resolve_definition_exports() -> void:
	_world_tree_feed_def = null
	var definition_db: Node = _get_definition_db()
	if definition_db == null or not definition_db.has_method("get_world_tree_feed_def"):
		return
	var raw_feed_def: Variant = definition_db.call("get_world_tree_feed_def", _get_world_tree_feed_id())
	_world_tree_feed_def = raw_feed_def as WorldTreeFeedDef


# 把自己注册到交互动作分发器。
# 形参：无。
func _register_action_executor() -> void:
	var dispatcher: InteractionActionDispatcher = get_node_or_null(interaction_action_dispatcher_path) as InteractionActionDispatcher
	if dispatcher != null:
		dispatcher.register_executor(self)


# 返回供水规则 ID。
# 形参：无。
func _get_world_tree_feed_id() -> StringName:
	if _world_tree_feed_def != null:
		return _world_tree_feed_def.feed_id
	if String(world_tree_feed_id) == "":
		return GameIds.WORLD_TREE_FEED_ROOT_SURFACE_BASIC
	return world_tree_feed_id


# 返回供水显示名。
# 形参：无。
func _get_display_name() -> String:
	if _world_tree_feed_def == null:
		return "世界树供水"
	return _world_tree_feed_def.display_name


# 返回供水输入数组。
# 形参：无。
func _get_input_stacks() -> Array[ResourceStackDef]:
	if _world_tree_feed_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	var stacks: Array[ResourceStackDef] = _world_tree_feed_def.get_input_stacks()
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	return stacks


# 返回供水输出数组。
# 形参：无。
func _get_output_stacks() -> Array[ResourceStackDef]:
	if _world_tree_feed_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_TREE_WATER, 1)
	var stacks: Array[ResourceStackDef] = _world_tree_feed_def.get_output_stacks()
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_TREE_WATER, 1)
	return stacks


# 返回 DefinitionDb Autoload 节点。
# 形参：无。
func _get_definition_db() -> Node:
	return get_node_or_null("/root/DefinitionDb")


# 写入反馈文本并返回失败结果。
# 形参 message：反馈文本；action_id：动作 ID；interaction_id：交互 ID。
func _fail(message: String, action_id: StringName, interaction_id: StringName) -> ActionResult:
	_set_feedback_message(message)
	return ActionResult.make_failure(message, action_id, interaction_id)


# 设置反馈文本。
# 形参 message：本次供水产生的中文反馈。
func _set_feedback_message(message: String) -> void:
	print("[世界树供水] %s" % message)
	var feedback_service: Node = get_node_or_null("/root/FeedbackService")
	if feedback_service != null and feedback_service.has_method("set_message"):
		feedback_service.call("set_message", message)
		return
	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_feedback_message_changed"):
		event_bus.call("emit_feedback_message_changed", message)