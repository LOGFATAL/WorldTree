extends Node
class_name RuleStateProvider

# 规则状态提供器：专门给 HUD 提供采集、净化器和世界树供水的显示快照。
# 执行器负责执行玩法，本节点只负责读取静态定义和运行时等级。

# 是否优先使用全局资源服务来解析资源显示名。
@export var use_global_resource_bank: bool = true

# 局部资源银行路径；仅在全局资源服务不可用时回退使用。
@export var resource_bank_path: NodePath = NodePath("../ResourceBank")

# 净化器运行时状态节点路径。
@export var purifier_runtime_state_path: NodePath = NodePath("../PurifierRuntimeState")

# 污水池采集规则 ID。
@export var gathering_rule_id: StringName = GameIds.GATHERING_POLLUTED_POOL_BASIC

# 当前净化器类型 ID。
@export var purifier_id: StringName = GameIds.PURIFIER_SIMPLE

# 世界树供水规则 ID。
@export var world_tree_feed_id: StringName = GameIds.WORLD_TREE_FEED_ROOT_SURFACE_BASIC

# 已解析到的资源银行。
var _resource_bank: ResourceBank = null

# 已解析到的净化器运行时状态。
var _purifier_runtime_state: PurifierRuntimeState = null


# 场景就绪后解析依赖。
# 形参：无。
func _ready() -> void:
	_resolve_resource_bank()
	_resolve_purifier_runtime_state()


# 返回当前采集规则快照。
# 形参：无。
func get_gathering_state() -> Dictionary:
	var rule_def: GatheringRuleDef = _get_gathering_rule_def()
	var outputs: Array[ResourceStackDef] = ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_POLLUTED_WATER, 1)
	var display_name: String = "污水池采集"
	var rule_id: StringName = _get_gathering_rule_id()
	if rule_def != null:
		display_name = rule_def.display_name
		rule_id = rule_def.gather_id
		var configured_outputs: Array[ResourceStackDef] = rule_def.get_output_stacks()
		if configured_outputs.size() > 0:
			outputs = configured_outputs
	return {
		"gather_id": String(rule_id),
		"display_name": display_name,
		"outputs": ResourceTransactionHelper.resource_stacks_to_dictionaries(outputs, _resource_bank, _get_definition_db()),
	}


# 返回当前净化器规则快照。
# 形参：无。
func get_purifier_state() -> Dictionary:
	var purifier_def: PurifierDef = _get_purifier_def()
	var level: int = _get_current_purifier_level(purifier_def)
	var inputs: Array[ResourceStackDef] = ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_POLLUTED_WATER, 1)
	var outputs: Array[ResourceStackDef] = ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	var upgrade_costs: Array[ResourceStackDef] = []
	var effects: Array[PurifierEffectDef] = []
	var display_name: String = "简易净化器"
	var resolved_purifier_id: StringName = _get_purifier_id()
	if purifier_def != null:
		display_name = purifier_def.display_name
		resolved_purifier_id = purifier_def.purifier_id
		var configured_inputs: Array[ResourceStackDef] = purifier_def.get_input_stacks(level)
		var configured_outputs: Array[ResourceStackDef] = purifier_def.get_output_stacks(level)
		if configured_inputs.size() > 0:
			inputs = configured_inputs
		if configured_outputs.size() > 0:
			outputs = configured_outputs
		upgrade_costs = purifier_def.get_upgrade_cost_stacks(level)
		effects = purifier_def.get_effect_defs(level)
	return {
		"purifier_id": String(resolved_purifier_id),
		"display_name": display_name,
		"level": level,
		"inputs": ResourceTransactionHelper.resource_stacks_to_dictionaries(inputs, _resource_bank, _get_definition_db()),
		"outputs": ResourceTransactionHelper.resource_stacks_to_dictionaries(outputs, _resource_bank, _get_definition_db()),
		"upgrade_costs": ResourceTransactionHelper.resource_stacks_to_dictionaries(upgrade_costs, _resource_bank, _get_definition_db()),
		"effects": _effect_defs_to_dictionaries(effects),
	}


# 返回当前世界树供水规则快照。
# 形参：无。
func get_world_tree_feed_state() -> Dictionary:
	var feed_def: WorldTreeFeedDef = _get_world_tree_feed_def()
	var inputs: Array[ResourceStackDef] = ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_CLEAN_WATER, 1)
	var outputs: Array[ResourceStackDef] = ResourceTransactionHelper.make_single_resource_stack(GameIds.RESOURCE_TREE_WATER, 1)
	var display_name: String = "世界树供水"
	var feed_id: StringName = _get_world_tree_feed_id()
	if feed_def != null:
		display_name = feed_def.display_name
		feed_id = feed_def.feed_id
		var configured_inputs: Array[ResourceStackDef] = feed_def.get_input_stacks()
		var configured_outputs: Array[ResourceStackDef] = feed_def.get_output_stacks()
		if configured_inputs.size() > 0:
			inputs = configured_inputs
		if configured_outputs.size() > 0:
			outputs = configured_outputs
	return {
		"feed_id": String(feed_id),
		"display_name": display_name,
		"inputs": ResourceTransactionHelper.resource_stacks_to_dictionaries(inputs, _resource_bank, _get_definition_db()),
		"outputs": ResourceTransactionHelper.resource_stacks_to_dictionaries(outputs, _resource_bank, _get_definition_db()),
	}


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


# 返回采集规则 ID。
# 形参：无。
func _get_gathering_rule_id() -> StringName:
	if String(gathering_rule_id) == "":
		return GameIds.GATHERING_POLLUTED_POOL_BASIC
	return gathering_rule_id


# 返回净化器类型 ID。
# 形参：无。
func _get_purifier_id() -> StringName:
	if String(purifier_id) == "":
		return GameIds.PURIFIER_SIMPLE
	return purifier_id


# 返回世界树供水规则 ID。
# 形参：无。
func _get_world_tree_feed_id() -> StringName:
	if String(world_tree_feed_id) == "":
		return GameIds.WORLD_TREE_FEED_ROOT_SURFACE_BASIC
	return world_tree_feed_id


# 返回当前净化器等级。
# 形参 purifier_def：净化器定义，可为空。
func _get_current_purifier_level(purifier_def: PurifierDef) -> int:
	var level: int = 1
	if _purifier_runtime_state != null:
		level = _purifier_runtime_state.get_current_level()
	if purifier_def == null:
		return level
	var highest_level: int = purifier_def.get_highest_level()
	if level > highest_level:
		level = highest_level
	if purifier_def.has_level(level):
		return level
	return 1


# 返回采集规则定义。
# 形参：无。
func _get_gathering_rule_def() -> GatheringRuleDef:
	var definition_db: Node = _get_definition_db()
	if definition_db == null or not definition_db.has_method("get_gathering_rule_def"):
		return null
	return definition_db.call("get_gathering_rule_def", _get_gathering_rule_id()) as GatheringRuleDef


# 返回净化器定义。
# 形参：无。
func _get_purifier_def() -> PurifierDef:
	var definition_db: Node = _get_definition_db()
	if definition_db == null or not definition_db.has_method("get_purifier_def"):
		return null
	return definition_db.call("get_purifier_def", _get_purifier_id()) as PurifierDef


# 返回世界树供水定义。
# 形参：无。
func _get_world_tree_feed_def() -> WorldTreeFeedDef:
	var definition_db: Node = _get_definition_db()
	if definition_db == null or not definition_db.has_method("get_world_tree_feed_def"):
		return null
	return definition_db.call("get_world_tree_feed_def", _get_world_tree_feed_id()) as WorldTreeFeedDef


# 返回 DefinitionDb Autoload 节点。
# 形参：无。
func _get_definition_db() -> Node:
	return get_node_or_null("/root/DefinitionDb")


# 把特殊效果数组转换成字典数组。
# 形参 effects：需要转换的特殊效果数组。
func _effect_defs_to_dictionaries(effects: Array[PurifierEffectDef]) -> Array[Dictionary]:
	var snapshots: Array[Dictionary] = []
	for effect_def in effects:
		if effect_def == null:
			continue
		snapshots.append(effect_def.to_dictionary())
	return snapshots