extends InteractionActionExecutor
class_name BuildingRepairActionExecutor

# 建筑修复动作执行器：处理建筑修复条件、资源支付和修复后解锁效果。
# 当前场景只有净化池废墟，但逻辑按 building_id 泛化，后续可支持任意建筑修复点。

# 交互动作分发器路径；就绪后会把自己注册进去。
@export var interaction_action_dispatcher_path: NodePath = NodePath("../InteractionActionDispatcher")

# 是否优先使用全局资源服务。
@export var use_global_resource_bank: bool = true

# 局部资源银行路径；仅在全局资源服务不可用时回退使用。
@export var resource_bank_path: NodePath = NodePath("../ResourceBank")

# 建筑状态节点路径。
@export var building_state_path: NodePath = NodePath("../BuildingState")

# 复苏状态节点路径；建筑修复前置条件从这里读取。
@export var restoration_state_path: NodePath = NodePath("../RestorationState")

# 净化器运行时状态节点路径。
@export var purifier_runtime_state_path: NodePath = NodePath("../PurifierRuntimeState")

# 当前默认建筑 ID；当 interaction_id 为空或没有单独映射时使用。
@export var default_building_id: StringName = GameIds.INTERACTION_PURIFICATION_BASIN_RUIN

# 交互 ID 列表；与 mapped_building_ids 使用相同下标配对。
@export var mapped_interaction_ids: Array[StringName] = [GameIds.INTERACTION_PURIFICATION_BASIN_RUIN]

# 建筑 ID 列表；与 mapped_interaction_ids 使用相同下标配对。
@export var mapped_building_ids: Array[StringName] = [GameIds.INTERACTION_PURIFICATION_BASIN_RUIN]

# 净化器类型 ID；用于修复后反馈当前净化器规则。
@export var purifier_id: StringName = GameIds.PURIFIER_SIMPLE

# 已解析到的资源银行。
var _resource_bank: ResourceBank = null

# 已解析到的建筑状态节点。
var _building_state: BuildingState = null

# 已解析到的复苏状态节点。
var _restoration_state: RestorationState = null

# 已解析到的净化器运行时状态。
var _purifier_runtime_state: PurifierRuntimeState = null

# 已解析到的净化器静态定义。
var _purifier_def: PurifierDef = null

# 运行时交互 ID 到建筑 ID 的映射表。
var _interaction_to_building: Dictionary = {}


# 场景就绪后解析依赖和定义，并注册为交互动作执行器。
# 形参：无。
func _ready() -> void:
	_rebuild_interaction_mapping()
	_resolve_resource_bank()
	_resolve_building_state()
	_resolve_restoration_state()
	_resolve_purifier_runtime_state()
	_resolve_definition_exports()
	_register_action_executor()


# 返回本执行器支持的 action_id 列表。
# 形参：无。
func get_supported_interaction_actions() -> Array[StringName]:
	return [InteractionRouter.ACTION_REPAIR_PURIFICATION_BASIN]


# 执行建筑修复 action。
# 形参 action_id：动作 ID；interaction_id：原始交互 ID；interactor：触发交互的主体节点。
func execute_interaction_action(action_id: StringName, interaction_id: StringName, interactor: Node) -> ActionResult:
	if action_id != InteractionRouter.ACTION_REPAIR_PURIFICATION_BASIN:
		return ActionResult.make_failure("建筑修复执行器不支持该动作。", action_id, interaction_id)
	var building_id: StringName = _get_building_id_for_interaction(interaction_id)
	return _repair_building(building_id, action_id, interaction_id, interactor)


# 尝试修复指定建筑；成功后应用该建筑的解锁效果。
# 形参 building_id：要修复的建筑 ID；action_id：动作 ID；interaction_id：原始交互 ID；_interactor：触发修复的主体节点。
func _repair_building(building_id: StringName, action_id: StringName, interaction_id: StringName, _interactor: Node) -> ActionResult:
	if String(building_id) == "":
		return _fail("建筑 ID 为空，无法修复。", action_id, interaction_id)
	if _building_state == null:
		return _fail("建筑系统尚未就绪，暂时无法修复废墟。", action_id, interaction_id)

	var building_name: String = _get_building_display_name(building_id)
	if _building_state.is_building_repaired(building_id):
		var already_message: String = _format_building_feedback(building_id, _get_already_repaired_feedback(building_id), {})
		_set_feedback_message(already_message)
		return ActionResult.make_success(already_message, action_id, interaction_id)
	if not _is_revival_ready():
		return _fail(_format_building_feedback(building_id, _get_not_ready_feedback(building_id), {}), action_id, interaction_id)
	if _resource_bank == null:
		return _fail("资源系统尚未就绪，暂时无法修复废墟。", action_id, interaction_id)

	var repair_costs: Array[ResourceStackDef] = _building_state.get_repair_cost_stacks(building_id)
	if repair_costs.size() == 0:
		return _fail("%s 缺少修复消耗配置，暂时无法修复。" % building_name, action_id, interaction_id)

	var missing_stack: ResourceStackDef = ResourceTransactionHelper.find_missing_resource_stack(_resource_bank, repair_costs)
	if missing_stack != null:
		var missing_values: Dictionary = {
			"missing_cost": ResourceTransactionHelper.resource_stack_to_label(missing_stack, _resource_bank, _get_definition_db()),
		}
		return _fail(_format_building_feedback(building_id, _get_missing_cost_feedback(building_id), missing_values), action_id, interaction_id)

	ResourceTransactionHelper.spend_resource_stacks(_resource_bank, repair_costs)
	if not _building_state.repair_building(building_id):
		ResourceTransactionHelper.add_resource_stacks(_resource_bank, repair_costs)
		return _fail(_format_building_feedback(building_id, _get_repair_failed_feedback(building_id), {}), action_id, interaction_id)

	_unlock_purifier_level_from_building(building_id)
	var message: String = _format_building_feedback(building_id, _get_repair_success_feedback(building_id), {
		"costs": ResourceTransactionHelper.format_resource_stacks(repair_costs, _resource_bank, _get_definition_db()),
	})
	_set_feedback_message(message)
	return ActionResult.make_success(message, action_id, interaction_id)


# 重建交互 ID 到建筑 ID 的映射表。
# 形参：无。
func _rebuild_interaction_mapping() -> void:
	_interaction_to_building.clear()
	var count: int = mini(mapped_interaction_ids.size(), mapped_building_ids.size())
	for index in range(count):
		var interaction_id: StringName = mapped_interaction_ids[index]
		var building_id: StringName = mapped_building_ids[index]
		if String(interaction_id) == "" or String(building_id) == "":
			continue
		_interaction_to_building[interaction_id] = building_id


# 返回交互 ID 对应的建筑 ID。
# 形参 interaction_id：原始交互 ID。
func _get_building_id_for_interaction(interaction_id: StringName) -> StringName:
	if _interaction_to_building.has(interaction_id):
		return _interaction_to_building[interaction_id] as StringName
	if String(interaction_id) != "":
		return interaction_id
	return default_building_id


# 解析资源银行。
# 形参：无。
func _resolve_resource_bank() -> void:
	_resource_bank = null
	if use_global_resource_bank:
		_resource_bank = get_node_or_null("/root/ResourceBankService") as ResourceBank
	if _resource_bank == null:
		_resource_bank = get_node_or_null(resource_bank_path) as ResourceBank


# 解析建筑状态节点。
# 形参：无。
func _resolve_building_state() -> void:
	_building_state = get_node_or_null(building_state_path) as BuildingState


# 解析复苏状态节点。
# 形参：无。
func _resolve_restoration_state() -> void:
	_restoration_state = get_node_or_null(restoration_state_path) as RestorationState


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


# 返回复苏是否已经满足修复前置条件。
# 形参：无。
func _is_revival_ready() -> bool:
	if _restoration_state == null:
		return false
	var state: Dictionary = _restoration_state.get_revival_state()
	return bool(state.get("revived", false))


# 根据已修复建筑解锁净化器等级。
# 形参 building_id：刚修复的建筑 ID。
func _unlock_purifier_level_from_building(building_id: StringName) -> void:
	if _building_state == null or _purifier_runtime_state == null:
		return
	var unlocked_level: int = _building_state.get_unlocked_purifier_level_for_building(building_id)
	_purifier_runtime_state.unlock_level(unlocked_level)


# 返回建筑显示名。
# 形参 building_id：建筑稳定 ID。
func _get_building_display_name(building_id: StringName) -> String:
	if _building_state == null:
		return String(building_id)
	var building_def: BuildingDef = _building_state.get_building_def(building_id)
	if building_def == null:
		return String(building_id)
	return building_def.display_name


# 格式化建筑反馈文本。
# 形参 building_id：建筑稳定 ID；template：反馈模板；extra_values：额外模板字段。
func _format_building_feedback(building_id: StringName, template: String, extra_values: Dictionary) -> String:
	var values: Dictionary = {
		"building_name": _get_building_display_name(building_id),
		"purifier_name": _get_purifier_display_name(),
		"purifier_level": _get_current_purifier_level(),
		"purifier_inputs": ResourceTransactionHelper.format_resource_stacks(_get_purifier_input_stacks(), _resource_bank, _get_definition_db()),
		"purifier_outputs": ResourceTransactionHelper.format_resource_stacks(_get_purifier_output_stacks(), _resource_bank, _get_definition_db()),
	}
	for key in extra_values.keys():
		values[key] = extra_values[key]

	var building_def: BuildingDef = _get_building_def(building_id)
	if building_def != null and building_def.has_method("format_feedback"):
		return building_def.format_feedback(template, values)

	var message: String = template
	for key in values.keys():
		message = message.replace("{%s}" % str(key), str(values[key]))
	return message


# 返回建筑定义。
# 形参 building_id：建筑稳定 ID。
func _get_building_def(building_id: StringName) -> BuildingDef:
	if _building_state == null:
		return null
	return _building_state.get_building_def(building_id)


# 返回复苏前修复反馈模板。
# 形参 building_id：建筑稳定 ID。
func _get_not_ready_feedback(building_id: StringName) -> String:
	var building_def: BuildingDef = _get_building_def(building_id)
	if building_def == null:
		return "废墟周围还没有复苏。先给世界树供水并睡一觉。"
	return building_def.not_ready_feedback


# 返回资源不足反馈模板。
# 形参 building_id：建筑稳定 ID。
func _get_missing_cost_feedback(building_id: StringName) -> String:
	var building_def: BuildingDef = _get_building_def(building_id)
	if building_def == null:
		return "修复 {building_name} 需要 {missing_cost}。先完成第一次复苏。"
	return building_def.missing_cost_feedback


# 返回修复成功反馈模板。
# 形参 building_id：建筑稳定 ID。
func _get_repair_success_feedback(building_id: StringName) -> String:
	var building_def: BuildingDef = _get_building_def(building_id)
	if building_def == null:
		return "{building_name} 已修复，消耗 {costs}。{purifier_name} 升级到 {purifier_level} 级：{purifier_inputs} -> {purifier_outputs}。"
	return building_def.repair_success_feedback


# 返回已修复反馈模板。
# 形参 building_id：建筑稳定 ID。
func _get_already_repaired_feedback(building_id: StringName) -> String:
	var building_def: BuildingDef = _get_building_def(building_id)
	if building_def == null:
		return "{building_name} 已经修复。{purifier_name} 当前为 {purifier_level} 级：{purifier_inputs} -> {purifier_outputs}。"
	return building_def.already_repaired_feedback


# 返回修复失败反馈模板。
# 形参 building_id：建筑稳定 ID。
func _get_repair_failed_feedback(building_id: StringName) -> String:
	var building_def: BuildingDef = _get_building_def(building_id)
	if building_def == null:
		return "{building_name} 修复失败，资源已返还。"
	return building_def.repair_failed_feedback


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
func _get_purifier_display_name() -> String:
	if _purifier_def == null:
		return "简易净化器"
	return _purifier_def.display_name


# 返回当前净化器等级。
# 形参：无。
func _get_current_purifier_level() -> int:
	var level: int = 1
	if _purifier_runtime_state != null:
		level = _purifier_runtime_state.get_current_level()
	return _clamp_purifier_level(level)


# 把等级限制在净化器定义范围内。
# 形参 requested_level：请求使用的等级。
func _clamp_purifier_level(requested_level: int) -> int:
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


# 返回净化器输入资源数组。
# 形参：无。
func _get_purifier_input_stacks() -> Array[ResourceStackDef]:
	if _purifier_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_POLLUTED_WATER, 1)
	var stacks: Array[ResourceStackDef] = _purifier_def.get_input_stacks(_get_current_purifier_level())
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_POLLUTED_WATER, 1)
	return stacks


# 返回净化器输出资源数组。
# 形参：无。
func _get_purifier_output_stacks() -> Array[ResourceStackDef]:
	if _purifier_def == null:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	var stacks: Array[ResourceStackDef] = _purifier_def.get_output_stacks(_get_current_purifier_level())
	if stacks.size() == 0:
		return ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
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
# 形参 message：本次建筑修复产生的中文反馈。
func _set_feedback_message(message: String) -> void:
	print("[建筑修复] %s" % message)
	var feedback_service: Node = get_node_or_null("/root/FeedbackService")
	if feedback_service != null and feedback_service.has_method("set_message"):
		feedback_service.call("set_message", message)
		return
	var event_bus: Node = get_node_or_null("/root/EventBus")
	if event_bus != null and event_bus.has_method("emit_feedback_message_changed"):
		event_bus.call("emit_feedback_message_changed", message)
