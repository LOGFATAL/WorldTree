extends InteractionActionExecutor
class_name GatheringActionExecutor

# 采集动作执行器：处理污水池等采集类 action，不保存长期状态。
# 当前只支持 MVP 污水池采集，未来可以扩展为多采集点规则。

# 交互动作分发器路径；就绪后会把自己注册进去。
@export var interaction_action_dispatcher_path: NodePath = NodePath("../InteractionActionDispatcher")

# 是否优先使用全局资源服务。
@export var use_global_resource_bank: bool = true

# 局部资源银行路径；仅在全局资源服务不可用时回退使用。
@export var resource_bank_path: NodePath = NodePath("../ResourceBank")

# 污水池采集规则 ID。
@export var gathering_rule_id: StringName = GameIds.GATHERING_POLLUTED_POOL_BASIC

# 已解析到的资源银行。
var _resource_bank: ResourceBank = null

# 已解析到的采集规则。
var _gathering_rule: GatheringRuleDef = null


# 场景就绪后解析依赖和规则，并注册为交互动作执行器。
# 形参：无。
func _ready() -> void:
	_resolve_resource_bank()
	_resolve_definition_exports()
	_register_action_executor()


# 返回本执行器支持的 action_id 列表。
# 形参：无。
func get_supported_interaction_actions() -> Array[StringName]:
	return [InteractionRouter.ACTION_COLLECT_POLLUTED_POOL]


# 执行采集类 action。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；interactor：触发交互的主体节点。
func execute_interaction_action(action_id: StringName, interaction_id: StringName, interactor: Node) -> ActionResult:
	if action_id != InteractionRouter.ACTION_COLLECT_POLLUTED_POOL:
		return ActionResult.make_failure("采集执行器不支持该动作。", action_id, interaction_id)
	return _collect_polluted_water(action_id, interaction_id, interactor)


# 采集污水并写入资源银行。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；_interactor：触发采集的主体节点。
func _collect_polluted_water(action_id: StringName, interaction_id: StringName, _interactor: Node) -> ActionResult:
	if _resource_bank == null:
		return _fail("资源系统尚未就绪，暂时无法采集污水。", action_id, interaction_id)

	var output_stacks: Array[ResourceStackDef] = _get_output_stacks()
	if output_stacks.size() == 0:
		return _fail("%s 缺少产出配置，暂时无法采集。" % _get_display_name(), action_id, interaction_id)

	ResourceTransactionHelper.add_resource_stacks(_resource_bank, output_stacks)
	var message: String = "%s：获得 %s。污水：%d，淡水：%d。" % [
		_get_display_name(),
		ResourceTransactionHelper.format_resource_stacks(output_stacks, _resource_bank, _get_definition_db()),
		_resource_bank.get_amount(GameIds.RESOURCE_POLLUTED_WATER),
		_resource_bank.get_amount(GameIds.RESOURCE_CLEAN_WATER),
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


# 解析采集规则定义。
# 形参：无。
func _resolve_definition_exports() -> void:
	_gathering_rule = null
	var definition_db: Node = _get_definition_db()
	if definition_db == null or not definition_db.has_method("get_gathering_rule_def"):
		return
	var raw_rule: Variant = definition_db.call("get_gathering_rule_def", _get_gathering_rule_id())
	_gathering_rule = raw_rule as GatheringRuleDef


# 把自己注册到交互动作分发器。
# 形参：无。
func _register_action_executor() -> void:
	var dispatcher: InteractionActionDispatcher = get_node_or_null(interaction_action_dispatcher_path) as InteractionActionDispatcher
	if dispatcher != null:
		dispatcher.register_executor(self)


# 返回采集规则 ID。
# 形参：无。
func _get_gathering_rule_id() -> StringName:
	if _gathering_rule != null:
		return _gathering_rule.gather_id
	if String(gathering_rule_id) == "":
		return GameIds.GATHERING_POLLUTED_POOL_BASIC
	return gathering_rule_id


# 返回采集显示名。
# 形参：无。
func _get_display_name() -> String:
	if _gathering_rule == null:
		return "污水池采集"
	return _gathering_rule.display_name


# 返回采集产出数组。
# 形参：无。
func _get_output_stacks() -> Array[ResourceStackDef]:
	if _gathering_rule == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_POLLUTED_WATER, 1)
	var stacks: Array[ResourceStackDef] = _gathering_rule.get_output_stacks()
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_POLLUTED_WATER, 1)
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
# 形参 message：本次采集产生的中文反馈。
func _set_feedback_message(message: String) -> void:
	print("[采集] %s" % message)
	var feedback_service: Node = get_node_or_null("/root/FeedbackService")
	if feedback_service != null and feedback_service.has_method("set_message"):
		feedback_service.call("set_message", message)
		return
	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_feedback_message_changed"):
		event_bus.call("emit_feedback_message_changed", message)