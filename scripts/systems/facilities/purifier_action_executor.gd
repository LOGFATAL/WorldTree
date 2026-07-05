extends InteractionActionExecutor
class_name PurifierActionExecutor

# 净化器动作执行器：根据 PurifierDef 和 PurifierRuntimeState 执行资源净化。
# 它只负责净化行为，不负责建筑修复或净化器升级来源。

# 交互动作分发器路径；就绪后会把自己注册进去。
@export var interaction_action_dispatcher_path: NodePath = NodePath("../InteractionActionDispatcher")

# 是否优先使用全局资源服务。
@export var use_global_resource_bank: bool = true

# 局部资源银行路径；仅在全局资源服务不可用时回退使用。
@export var resource_bank_path: NodePath = NodePath("../ResourceBank")

# 净化器运行时状态节点路径。
@export var purifier_runtime_state_path: NodePath = NodePath("../PurifierRuntimeState")

# 当前净化器类型 ID。
@export var purifier_id: StringName = GameIds.PURIFIER_SIMPLE

# 已解析到的资源银行。
var _resource_bank: ResourceBank = null

# 已解析到的净化器运行时状态。
var _purifier_runtime_state: PurifierRuntimeState = null

# 已解析到的净化器静态定义。
var _purifier_def: PurifierDef = null


# 场景就绪后解析依赖和定义，并注册为交互动作执行器。
# 形参：无。
func _ready() -> void:
	_resolve_resource_bank()
	_resolve_purifier_runtime_state()
	_resolve_definition_exports()
	_register_action_executor()


# 返回本执行器支持的 action_id 列表。
# 形参：无。
func get_supported_interaction_actions() -> Array[StringName]:
	return [InteractionRouter.ACTION_USE_SIMPLE_PURIFIER]


# 执行净化器 action。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；interactor：触发交互的主体节点。
func execute_interaction_action(action_id: StringName, interaction_id: StringName, interactor: Node) -> ActionResult:
	if action_id != InteractionRouter.ACTION_USE_SIMPLE_PURIFIER:
		return ActionResult.make_failure("净化器执行器不支持该动作。", action_id, interaction_id)
	return _use_purifier(action_id, interaction_id, interactor)


# 使用当前等级的净化器把输入资源转换为输出资源。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；_interactor：触发净化的主体节点。
func _use_purifier(action_id: StringName, interaction_id: StringName, _interactor: Node) -> ActionResult:
	if _resource_bank == null:
		return _fail("资源系统尚未就绪，暂时无法净化。", action_id, interaction_id)

	var input_stacks: Array[ResourceStackDef] = _get_input_stacks()
	var output_stacks: Array[ResourceStackDef] = _get_output_stacks()
	if input_stacks.size() == 0:
		return _fail("%s 缺少输入资源配置，暂时无法净化。" % _get_display_name(), action_id, interaction_id)
	if output_stacks.size() == 0:
		return _fail("%s 缺少输出资源配置，暂时无法净化。" % _get_display_name(), action_id, interaction_id)

	var missing_stack: ResourceStackDef = ResourceTransactionHelper.find_missing_resource_stack(_resource_bank, input_stacks)
	if missing_stack != null:
		return _fail("%s 需要 %s。先去收集资源。" % [
			_get_display_name(),
			ResourceTransactionHelper.resource_stack_to_label(missing_stack, _resource_bank, _get_definition_db()),
		], action_id, interaction_id)

	ResourceTransactionHelper.spend_resource_stacks(_resource_bank, input_stacks)
	ResourceTransactionHelper.add_resource_stacks(_resource_bank, output_stacks)

	var effect_count: int = _get_effect_defs().size()
	var effect_note: String = ""
	if effect_count > 0:
		effect_note = "；读取特殊效果 %d 个（当前暂未执行）" % effect_count

	var message: String = "%s %d 级：消耗 %s，获得 %s%s。污水：%d，淡水：%d。" % [
		_get_display_name(),
		_get_current_level(),
		ResourceTransactionHelper.format_resource_stacks(input_stacks, _resource_bank, _get_definition_db()),
		ResourceTransactionHelper.format_resource_stacks(output_stacks, _resource_bank, _get_definition_db()),
		effect_note,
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


# 解析净化器运行时状态。
# 形参：无。
func _resolve_purifier_runtime_state() -> void:
	_purifier_runtime_state = get_node_or_null(purifier_runtime_state_path) as PurifierRuntimeState
	if _purifier_runtime_state != null:
		_purifier_runtime_state.purifier_id = _get_purifier_id()


# 解析净化器静态定义。
# 形参：无。
func _resolve_definition_exports() -> void:
	_purifier_def = null
	var definition_db: Node = _get_definition_db()
	if definition_db == null or not definition_db.has_method("get_purifier_def"):
		return
	var raw_purifier_def: Variant = definition_db.call("get_purifier_def", _get_purifier_id())
	_purifier_def = raw_purifier_def as PurifierDef


# 把自己注册到交互动作分发器。
# 形参：无。
func _register_action_executor() -> void:
	var dispatcher: InteractionActionDispatcher = get_node_or_null(interaction_action_dispatcher_path) as InteractionActionDispatcher
	if dispatcher != null:
		dispatcher.register_executor(self)


# 返回净化器类型 ID。
# 形参：无。
func _get_purifier_id() -> StringName:
	if _purifier_def != null:
		return _purifier_def.purifier_id
	if String(purifier_id) == "":
		return GameIds.PURIFIER_SIMPLE
	return purifier_id


# 返回净化器显示名。
# 形参：无。
func _get_display_name() -> String:
	if _purifier_def == null:
		return "简易净化器"
	return _purifier_def.display_name


# 返回当前净化器等级。
# 形参：无。
func _get_current_level() -> int:
	var level: int = 1
	if _purifier_runtime_state != null:
		level = _purifier_runtime_state.get_current_level()
	return _clamp_level(level)


# 把等级限制在净化器定义范围内。
# 形参 requested_level：请求使用的等级。
func _clamp_level(requested_level: int) -> int:
	var safe_level: int = requested_level
	if safe_level < 1:
		safe_level = 1
	if _purifier_def == null:
		return safe_level
	var highest_level: int = _purifier_def.get_highest_level()
	if safe_level > highest_level:
		safe_level = highest_level
	if _purifier_def.has_level(safe_level):
		return safe_level
	return 1


# 返回当前等级输入资源数组。
# 形参：无。
func _get_input_stacks() -> Array[ResourceStackDef]:
	if _purifier_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_POLLUTED_WATER, 1)
	var stacks: Array[ResourceStackDef] = _purifier_def.get_input_stacks(_get_current_level())
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_POLLUTED_WATER, 1)
	return stacks


# 返回当前等级输出资源数组。
# 形参：无。
func _get_output_stacks() -> Array[ResourceStackDef]:
	if _purifier_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	var stacks: Array[ResourceStackDef] = _purifier_def.get_output_stacks(_get_current_level())
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	return stacks


# 返回当前等级特殊效果数组。
# 形参：无。
func _get_effect_defs() -> Array[PurifierEffectDef]:
	if _purifier_def == null:
		return []
	return _purifier_def.get_effect_defs(_get_current_level())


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
# 形参 message：本次净化产生的中文反馈。
func _set_feedback_message(message: String) -> void:
	print("[净化器] %s" % message)
	var feedback_service: Node = get_node_or_null("/root/FeedbackService")
	if feedback_service != null and feedback_service.has_method("set_message"):
		feedback_service.call("set_message", message)
		return
	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_feedback_message_changed"):
		event_bus.call("emit_feedback_message_changed", message)