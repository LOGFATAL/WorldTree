extends Node
class_name RuleStateProvider

# 规则状态提供器：专门给 HUD 提供采集、净化器、世界树供水和世界树阶段的显示快照。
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

# 世界树阶段状态节点路径。
@export var world_tree_stage_state_path: NodePath = NodePath("../WorldTreeStageState")

# 已解析到的资源银行。
var _resource_bank: ResourceBank = null

# 已解析到的净化器运行时状态。
var _purifier_runtime_state: PurifierRuntimeState = null

# 已解析到的世界树阶段状态。
var _world_tree_stage_state: Node = null


# 场景就绪后解析依赖。
# 形参：无。
func _ready() -> void:
	_resolve_resource_bank()
	_resolve_purifier_runtime_state()
	_resolve_world_tree_stage_state()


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



# 返回当前世界树阶段状态快照。
# 形参：无。
func get_world_tree_stage_state() -> Dictionary:
	if _world_tree_stage_state == null:
		_resolve_world_tree_stage_state()

	var current_stage_def: Resource = null
	var next_stage_def: Resource = null
	if _world_tree_stage_state != null and _world_tree_stage_state.has_method("get_current_stage_def"):
		var raw_current_stage: Variant = _world_tree_stage_state.call("get_current_stage_def")
		current_stage_def = raw_current_stage as Resource
	if _world_tree_stage_state != null and _world_tree_stage_state.has_method("get_next_stage_def"):
		var raw_next_stage: Variant = _world_tree_stage_state.call("get_next_stage_def")
		next_stage_def = raw_next_stage as Resource

	return {
		"current_stage": _stage_def_to_dictionary(current_stage_def),
		"next_stage": _stage_def_to_dictionary(next_stage_def),
		"has_next_stage": next_stage_def != null,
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



# 解析世界树阶段状态。
# 形参：无。
func _resolve_world_tree_stage_state() -> void:
	_world_tree_stage_state = get_node_or_null(world_tree_stage_state_path)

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



# 把世界树阶段定义转换成 HUD 可读字典。
# 形参 stage_def：世界树阶段定义，可为空。
func _stage_def_to_dictionary(stage_def: Resource) -> Dictionary:
	if stage_def == null:
		return {}

	var cost_stacks: Array[ResourceStackDef] = _get_stage_advance_cost_stacks(stage_def)
	return {
		"stage_id": StringName(str(stage_def.get("stage_id"))),
		"stage_index": _get_stage_index(stage_def),
		"display_name": str(stage_def.get("display_name")),
		"description": str(stage_def.get("description")),
		"next_stage_id": StringName(str(stage_def.get("next_stage_id"))),
		"advance_costs": ResourceTransactionHelper.resource_stacks_to_dictionaries(cost_stacks, _resource_bank, _get_definition_db()),
		"requires_first_revival": bool(stage_def.get("requires_first_revival")),
		"unlock_labels": _get_stage_unlock_labels(stage_def),
		"unlock_text": _get_stage_unlock_text(stage_def),
	}


# 返回世界树阶段的安全序号。
# 形参 stage_def：世界树阶段定义。
func _get_stage_index(stage_def: Resource) -> int:
	if stage_def == null:
		return 1
	if stage_def.has_method("get_safe_stage_index"):
		var raw_stage_index: Variant = stage_def.call("get_safe_stage_index")
		return int(raw_stage_index)
	var stage_index: int = int(stage_def.get("stage_index"))
	if stage_index < 1:
		return 1
	return stage_index


# 返回世界树阶段升级消耗数组。
# 形参 stage_def：世界树阶段定义。
func _get_stage_advance_cost_stacks(stage_def: Resource) -> Array[ResourceStackDef]:
	if stage_def == null:
		return []
	if stage_def.has_method("get_advance_cost_stacks"):
		var raw_costs_from_method: Variant = stage_def.call("get_advance_cost_stacks")
		return _collect_resource_stack_defs(raw_costs_from_method)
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


# 返回世界树阶段解锁标签数组。
# 形参 stage_def：世界树阶段定义。
func _get_stage_unlock_labels(stage_def: Resource) -> Array[String]:
	var labels: Array[String] = []
	if stage_def == null:
		return labels
	var raw_labels: Variant = stage_def.get("unlock_labels")
	if raw_labels is PackedStringArray:
		var packed_labels: PackedStringArray = raw_labels as PackedStringArray
		for label in packed_labels:
			labels.append(label)
	return labels


# 返回世界树阶段解锁说明文本。
# 形参 stage_def：世界树阶段定义。
func _get_stage_unlock_text(stage_def: Resource) -> String:
	if stage_def == null:
		return "暂无新的解锁项。"
	if stage_def.has_method("get_unlock_text"):
		var raw_text: Variant = stage_def.call("get_unlock_text")
		return str(raw_text)
	var labels: Array[String] = _get_stage_unlock_labels(stage_def)
	if labels.is_empty():
		return "暂无新的解锁项。"
	var packed_labels_for_join: PackedStringArray = PackedStringArray()
	for label in labels:
		packed_labels_for_join.append(label)
	return "解锁：" + "、".join(packed_labels_for_join)

# 把特殊效果数组转换成字典数组。
# 形参 effects：需要转换的特殊效果数组。
func _effect_defs_to_dictionaries(effects: Array[PurifierEffectDef]) -> Array[Dictionary]:
	var snapshots: Array[Dictionary] = []
	for effect_def in effects:
		if effect_def == null:
			continue
		snapshots.append(effect_def.to_dictionary())
	return snapshots
