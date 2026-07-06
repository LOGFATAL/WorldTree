extends InteractionActionExecutor
class_name WorldTreeActionExecutor

# 世界树交互执行器：同一个世界树交互点先尝试推进世界树阶段，条件不足时执行供水。
# 这样当前切片不需要新增美术物件，也能把“供水”和“世界树成长”拆成清晰的规则读取。

# 交互动作分发器路径；就绪后会把自己注册进去。
@export var interaction_action_dispatcher_path: NodePath = NodePath("../InteractionActionDispatcher")

# 是否优先使用全局资源服务。
@export var use_global_resource_bank: bool = true

# 局部资源银行路径；仅在全局资源服务不可用时回退使用。
@export var resource_bank_path: NodePath = NodePath("../ResourceBank")

# 世界树阶段状态节点路径。
@export var world_tree_stage_state_path: NodePath = NodePath("../WorldTreeStageState")

# 复苏状态节点路径；阶段提升可以读取它作为前置条件。
@export var restoration_state_path: NodePath = NodePath("../RestorationState")

# 世界树供水规则 ID；阶段不能推进时仍按这个规则供水。
@export var world_tree_feed_id: StringName = GameIds.WORLD_TREE_FEED_ROOT_SURFACE_BASIC

# 已解析到的资源银行。
var _resource_bank: ResourceBank = null

# 已解析到的世界树阶段状态；使用 Node 弱类型，避免新 class_name 首次扫描前解析失败。
var _world_tree_stage_state: Node = null

# 已解析到的复苏状态。
var _restoration_state: RestorationState = null

# 已解析到的世界树供水定义。
var _world_tree_feed_def: WorldTreeFeedDef = null


# 场景就绪后解析依赖和规则，并注册为交互动作执行器。
# 形参：无。
func _ready() -> void:
	_resolve_resource_bank()
	_resolve_world_tree_stage_state()
	_resolve_restoration_state()
	_resolve_definition_exports()
	_register_action_executor()


# 返回本执行器支持的 action_id 列表。
# 形参：无。
func get_supported_interaction_actions() -> Array[StringName]:
	return [InteractionRouter.ACTION_INTERACT_WORLD_TREE]


# 执行世界树交互 action。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；interactor：触发交互的主体节点。
func execute_interaction_action(action_id: StringName, interaction_id: StringName, interactor: Node) -> ActionResult:
	if action_id != InteractionRouter.ACTION_INTERACT_WORLD_TREE:
		return ActionResult.make_failure("世界树交互执行器不支持该动作。", action_id, interaction_id)
	return _interact_world_tree(action_id, interaction_id, interactor)


# 处理世界树交互：可以升阶段时优先升阶段，否则执行供水。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；interactor：触发交互的主体节点。
func _interact_world_tree(action_id: StringName, interaction_id: StringName, interactor: Node) -> ActionResult:
	if _can_advance_world_tree_stage():
		return _advance_world_tree_stage(action_id, interaction_id, interactor)
	return _feed_world_tree(action_id, interaction_id, interactor)


# 判断当前是否满足世界树阶段提升条件。
# 形参：无。
func _can_advance_world_tree_stage() -> bool:
	if _resource_bank == null or _world_tree_stage_state == null:
		return false

	var next_stage_def: Resource = _get_next_stage_def_from_state()
	if next_stage_def == null:
		return false
	if _requires_first_revival(next_stage_def) and not _is_first_revival_done():
		return false

	var advance_costs: Array[ResourceStackDef] = _get_stage_advance_cost_stacks(next_stage_def)
	var missing_stack: ResourceStackDef = ResourceTransactionHelper.find_missing_resource_stack(_resource_bank, advance_costs)
	return missing_stack == null


# 消耗资源并推进到下一世界树阶段。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；_interactor：触发交互的主体节点。
func _advance_world_tree_stage(action_id: StringName, interaction_id: StringName, _interactor: Node) -> ActionResult:
	if _resource_bank == null:
		return _fail("资源系统尚未就绪，暂时无法推进世界树阶段。", action_id, interaction_id)
	if _world_tree_stage_state == null:
		return _fail("世界树阶段系统尚未就绪。", action_id, interaction_id)

	var next_stage_def: Resource = _get_next_stage_def_from_state()
	if next_stage_def == null:
		return _feed_world_tree(action_id, interaction_id, _interactor)
	if _requires_first_revival(next_stage_def) and not _is_first_revival_done():
		return _feed_world_tree(action_id, interaction_id, _interactor)

	var advance_costs: Array[ResourceStackDef] = _get_stage_advance_cost_stacks(next_stage_def)
	var missing_stack: ResourceStackDef = ResourceTransactionHelper.find_missing_resource_stack(_resource_bank, advance_costs)
	if missing_stack != null:
		return _feed_world_tree(action_id, interaction_id, _interactor)

	ResourceTransactionHelper.spend_resource_stacks(_resource_bank, advance_costs)
	if not _advance_stage_state_to_next():
		ResourceTransactionHelper.add_resource_stacks(_resource_bank, advance_costs)
		return _fail("世界树阶段推进失败，资源已返还。", action_id, interaction_id)

	var costs_text: String = ResourceTransactionHelper.format_resource_stacks(advance_costs, _resource_bank, _get_definition_db())
	var unlocks_text: String = _get_stage_unlock_text(next_stage_def)
	var message: String = _format_stage_feedback(next_stage_def, str(next_stage_def.get("advance_success_feedback")), costs_text, unlocks_text)
	_set_feedback_message(message)
	return ActionResult.make_success(message, action_id, interaction_id)



# 从阶段状态节点读取下一阶段定义。
# 形参：无。
func _get_next_stage_def_from_state() -> Resource:
	if _world_tree_stage_state == null or not _world_tree_stage_state.has_method("get_next_stage_def"):
		return null
	var raw_next_stage: Variant = _world_tree_stage_state.call("get_next_stage_def")
	return raw_next_stage as Resource


# 请求阶段状态节点推进到下一阶段。
# 形参：无。
func _advance_stage_state_to_next() -> bool:
	if _world_tree_stage_state == null or not _world_tree_stage_state.has_method("advance_to_next_stage"):
		return false
	var raw_result: Variant = _world_tree_stage_state.call("advance_to_next_stage")
	return bool(raw_result)

# 把供水输入资源转换为世界树储水资源。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；_interactor：触发供水的主体节点。
func _feed_world_tree(action_id: StringName, interaction_id: StringName, _interactor: Node) -> ActionResult:
	if _resource_bank == null:
		return _fail("资源系统尚未就绪，暂时无法供水。", action_id, interaction_id)

	var input_stacks: Array[ResourceStackDef] = _get_feed_input_stacks()
	var output_stacks: Array[ResourceStackDef] = _get_feed_output_stacks()
	if input_stacks.size() == 0:
		return _fail("%s 缺少输入资源配置，暂时无法供水。" % _get_feed_display_name(), action_id, interaction_id)
	if output_stacks.size() == 0:
		return _fail("%s 缺少输出资源配置，暂时无法供水。" % _get_feed_display_name(), action_id, interaction_id)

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


# 解析世界树阶段状态节点。
# 形参：无。
func _resolve_world_tree_stage_state() -> void:
	_world_tree_stage_state = get_node_or_null(world_tree_stage_state_path)


# 解析复苏状态节点。
# 形参：无。
func _resolve_restoration_state() -> void:
	_restoration_state = get_node_or_null(restoration_state_path) as RestorationState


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
func _get_feed_display_name() -> String:
	if _world_tree_feed_def == null:
		return "世界树供水"
	return _world_tree_feed_def.display_name


# 返回供水输入数组。
# 形参：无。
func _get_feed_input_stacks() -> Array[ResourceStackDef]:
	if _world_tree_feed_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	var stacks: Array[ResourceStackDef] = _world_tree_feed_def.get_input_stacks()
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	return stacks


# 返回供水输出数组。
# 形参：无。
func _get_feed_output_stacks() -> Array[ResourceStackDef]:
	if _world_tree_feed_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_TREE_WATER, 1)
	var stacks: Array[ResourceStackDef] = _world_tree_feed_def.get_output_stacks()
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_TREE_WATER, 1)
	return stacks


# 返回阶段升级消耗数组。
# 形参 stage_def：目标阶段定义。
func _get_stage_advance_cost_stacks(stage_def: Resource) -> Array[ResourceStackDef]:
	if stage_def == null:
		return []
	if stage_def.has_method("get_advance_cost_stacks"):
		var raw_costs: Variant = stage_def.call("get_advance_cost_stacks")
		return _collect_resource_stack_defs(raw_costs)
	return _collect_resource_stack_defs(stage_def.get("advance_costs"))


# 从 Variant 转成有效资源堆叠数组。
# 形参 raw_stacks：配置或方法返回的原始数组。
func _collect_resource_stack_defs(raw_stacks: Variant) -> Array[ResourceStackDef]:
	var valid_stacks: Array[ResourceStackDef] = []
	if not raw_stacks is Array:
		return valid_stacks
	for raw_stack in raw_stacks:
		var stack_def: ResourceStackDef = raw_stack as ResourceStackDef
		if stack_def == null:
			continue
		if not stack_def.is_valid_stack():
			continue
		valid_stacks.append(stack_def)
	return valid_stacks


# 判断目标阶段是否要求首片土地已复苏。
# 形参 stage_def：目标阶段定义。
func _requires_first_revival(stage_def: Resource) -> bool:
	if stage_def == null:
		return false
	return bool(stage_def.get("requires_first_revival"))


# 返回首片土地是否已复苏。
# 形参：无。
func _is_first_revival_done() -> bool:
	if _restoration_state == null:
		return false
	var state: Dictionary = _restoration_state.get_revival_state()
	return bool(state.get("revived", false))


# 返回阶段解锁说明文本。
# 形参 stage_def：目标阶段定义。
func _get_stage_unlock_text(stage_def: Resource) -> String:
	if stage_def == null:
		return "暂无新的解锁项。"
	if stage_def.has_method("get_unlock_text"):
		var raw_text: Variant = stage_def.call("get_unlock_text")
		return str(raw_text)
	var raw_unlocks: Variant = stage_def.get("unlock_labels")
	if raw_unlocks is PackedStringArray:
		var labels: PackedStringArray = raw_unlocks as PackedStringArray
		if labels.is_empty():
			return "暂无新的解锁项。"
		return "解锁：" + "、".join(labels)
	return "暂无新的解锁项。"


# 格式化阶段反馈文本。
# 形参 stage_def：目标阶段定义；template：反馈模板；costs_text：消耗文本；unlocks_text：解锁文本。
func _format_stage_feedback(stage_def: Resource, template: String, costs_text: String, unlocks_text: String) -> String:
	if stage_def != null and stage_def.has_method("format_feedback"):
		var raw_message: Variant = stage_def.call("format_feedback", template, costs_text, unlocks_text)
		return str(raw_message)
	var stage_name: String = "下一阶段"
	if stage_def != null:
		stage_name = str(stage_def.get("display_name"))
	var message: String = template
	message = message.replace("{stage_name}", stage_name)
	message = message.replace("{costs}", costs_text)
	message = message.replace("{unlocks}", unlocks_text)
	return message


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
# 形参 message：本次世界树交互产生的中文反馈。
func _set_feedback_message(message: String) -> void:
	print("[世界树交互] %s" % message)
	var feedback_service: Node = get_node_or_null("/root/FeedbackService")
	if feedback_service != null and feedback_service.has_method("set_message"):
		feedback_service.call("set_message", message)
		return
	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_feedback_message_changed"):
		event_bus.call("emit_feedback_message_changed", message)
