extends Node

# DefinitionDb：项目级定义数据库 Autoload，集中加载、查询和校验静态 Resource 定义。

# 是否在 Autoload 就绪后自动校验当前定义数据。
@export var validate_on_ready: bool = true

# 资源定义路径。
const RESOURCE_DEF_PATHS: Array[String] = [
	"res://data/definitions/resources/polluted_water.tres",
	"res://data/definitions/resources/clean_water.tres",
	"res://data/definitions/resources/tree_water.tres",
	"res://data/definitions/resources/life_sprouts.tres",
]

# 建筑定义路径。
const BUILDING_DEF_PATHS: Array[String] = [
	"res://data/definitions/buildings/purification_basin_ruin_01.tres",
]

# 净化器定义路径。
const PURIFIER_DEF_PATHS: Array[String] = [
	"res://data/definitions/purifiers/simple_purifier.tres",
]

# 世界树供水定义路径。
const WORLD_TREE_FEED_DEF_PATHS: Array[String] = [
	"res://data/definitions/world_tree/root_surface_feed.tres",
]

# 世界树阶段定义路径。
const WORLD_TREE_STAGE_DEF_PATHS: Array[String] = [
	"res://data/definitions/world_tree/root_surface_stage_01_dormant.tres",
	"res://data/definitions/world_tree/root_surface_stage_02_awakened.tres",
]

# 采集规则定义路径。
const GATHERING_RULE_DEF_PATHS: Array[String] = [
	"res://data/definitions/gathering/polluted_pool_basic.tres",
]

# 复苏规则定义路径。
const RESTORATION_RULE_DEF_PATHS: Array[String] = [
	"res://data/definitions/restoration/root_surface_first_revival.tres",
]

# 交互定义路径。
const INTERACTION_DEF_PATHS: Array[String] = [
	"res://data/definitions/interactions/polluted_pool_01.tres",
	"res://data/definitions/interactions/simple_purifier.tres",
	"res://data/definitions/interactions/world_tree_feed_point.tres",
	"res://data/definitions/interactions/treehouse_bed.tres",
	"res://data/definitions/interactions/purification_basin_ruin_01.tres",
]

# 交互路由表定义路径。
const INTERACTION_ROUTE_TABLE_DEF_PATHS: Array[String] = [
	"res://data/definitions/interactions/root_surface_route_table.tres",
]

# 当前已知的交互动作 ID；新增动作执行器时需要同步扩展这里。
const KNOWN_INTERACTION_ACTION_IDS: Array[StringName] = [
	&"collect_polluted_pool",
	&"use_simple_purifier",
	&"feed_world_tree",
	&"interact_world_tree",
	&"sleep_and_resolve_night",
	&"repair_purification_basin",
]

# 已加载资源定义表；键是 resource_id。
var _resource_defs: Dictionary = {}

# 已加载建筑定义表；键是 building_id。
var _building_defs: Dictionary = {}

# 已加载净化器定义表；键是 purifier_id。
var _purifier_defs: Dictionary = {}

# 已加载世界树供水定义表；键是 feed_id。
var _world_tree_feed_defs: Dictionary = {}

# 已加载世界树阶段定义表；键是 stage_id。
var _world_tree_stage_defs: Dictionary = {}

# 已加载采集规则定义表；键是 gather_id。
var _gathering_rule_defs: Dictionary = {}

# 已加载复苏规则定义表；键是 rule_id。
var _restoration_rule_defs: Dictionary = {}

# 已加载交互定义表；键是 interaction_id。
var _interaction_defs: Dictionary = {}


# Autoload 就绪时加载所有当前定义，并按需执行数据校验。
# 形参：无。
func _ready() -> void:
	reload_definitions()
	if validate_on_ready:
		var result: Dictionary = validate_definitions()
		_log_validation_result(result)


# 重新加载所有定义；后续编辑器工具或调试面板可以手动调用。
# 形参：无。
func reload_definitions() -> void:
	_resource_defs.clear()
	_building_defs.clear()
	_purifier_defs.clear()
	_world_tree_feed_defs.clear()
	_world_tree_stage_defs.clear()
	_gathering_rule_defs.clear()
	_restoration_rule_defs.clear()
	_interaction_defs.clear()

	_load_resource_defs()
	_load_building_defs()
	_load_purifier_defs()
	_load_world_tree_feed_defs()
	_load_world_tree_stage_defs()
	_load_gathering_rule_defs()
	_load_restoration_rule_defs()
	_load_interaction_defs()


# 校验当前定义数据，返回错误和警告列表，不直接修改数据。
# 形参：无。
func validate_definitions() -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	_validate_definition_path_lists(errors)
	var resource_ids: Dictionary = _validate_resource_defs(errors, warnings)
	var interaction_ids: Dictionary = _validate_interaction_defs(errors, warnings)
	_validate_gathering_rule_defs(resource_ids, errors, warnings)
	_validate_world_tree_feed_defs(resource_ids, errors, warnings)
	_validate_world_tree_stage_defs(resource_ids, errors, warnings)
	_validate_restoration_rule_defs(resource_ids, errors, warnings)
	_validate_building_defs(resource_ids, errors, warnings)
	_validate_purifier_defs(resource_ids, errors, warnings)
	_validate_interaction_route_table_defs(interaction_ids, errors, warnings)

	return {
		"valid": errors.is_empty(),
		"errors": errors,
		"warnings": warnings,
	}


# 查询资源定义。
# 形参 resource_id：资源稳定 ID。
func get_resource_def(resource_id: StringName) -> ResourceDef:
	return _resource_defs.get(resource_id, null) as ResourceDef


# 查询建筑定义。
# 形参 building_id：建筑稳定 ID。
func get_building_def(building_id: StringName) -> BuildingDef:
	return _building_defs.get(building_id, null) as BuildingDef


# 查询净化器定义。
# 形参 purifier_id：净化器稳定 ID。
func get_purifier_def(purifier_id: StringName) -> PurifierDef:
	return _purifier_defs.get(purifier_id, null) as PurifierDef


# 查询世界树供水定义。
# 形参 feed_id：供水规则稳定 ID。
func get_world_tree_feed_def(feed_id: StringName) -> WorldTreeFeedDef:
	return _world_tree_feed_defs.get(feed_id, null) as WorldTreeFeedDef


# 查询世界树阶段定义。
# 形参 stage_id：世界树阶段稳定 ID。
func get_world_tree_stage_def(stage_id: StringName) -> Resource:
	return _world_tree_stage_defs.get(stage_id, null) as Resource


# 查询采集规则定义。
# 形参 gather_id：采集规则稳定 ID。
func get_gathering_rule_def(gather_id: StringName) -> GatheringRuleDef:
	return _gathering_rule_defs.get(gather_id, null) as GatheringRuleDef


# 查询交互定义。
# 形参 interaction_id：交互稳定 ID。
func get_interaction_def(interaction_id: StringName) -> InteractionDef:
	return _interaction_defs.get(interaction_id, null) as InteractionDef


# 查询复苏规则定义。
# 形参 rule_id：复苏规则稳定 ID。
func get_restoration_rule_def(rule_id: StringName) -> Resource:
	return _restoration_rule_defs.get(rule_id, null) as Resource


# 返回指定资源显示名；找不到定义时回退为 ID 字符串。
# 形参 resource_id：资源稳定 ID。
func get_resource_display_name(resource_id: StringName) -> String:
	var resource_def: ResourceDef = get_resource_def(resource_id)
	if resource_def == null:
		return String(resource_id)
	return resource_def.display_name


# 加载资源定义。
# 形参：无。
func _load_resource_defs() -> void:
	for path in RESOURCE_DEF_PATHS:
		var resource_def: ResourceDef = load(path) as ResourceDef
		if resource_def == null:
			push_warning("DefinitionDb: missing ResourceDef: %s" % path)
			continue
		_resource_defs[resource_def.resource_id] = resource_def


# 加载建筑定义。
# 形参：无。
func _load_building_defs() -> void:
	for path in BUILDING_DEF_PATHS:
		var building_def: BuildingDef = load(path) as BuildingDef
		if building_def == null:
			push_warning("DefinitionDb: missing BuildingDef: %s" % path)
			continue
		_building_defs[building_def.building_id] = building_def


# 加载净化器定义。
# 形参：无。
func _load_purifier_defs() -> void:
	for path in PURIFIER_DEF_PATHS:
		var purifier_def: PurifierDef = load(path) as PurifierDef
		if purifier_def == null:
			push_warning("DefinitionDb: missing PurifierDef: %s" % path)
			continue
		_purifier_defs[purifier_def.purifier_id] = purifier_def


# 加载世界树供水定义。
# 形参：无。
func _load_world_tree_feed_defs() -> void:
	for path in WORLD_TREE_FEED_DEF_PATHS:
		var feed_def: WorldTreeFeedDef = load(path) as WorldTreeFeedDef
		if feed_def == null:
			push_warning("DefinitionDb: missing WorldTreeFeedDef: %s" % path)
			continue
		_world_tree_feed_defs[feed_def.feed_id] = feed_def


# 加载世界树阶段定义。
# 形参：无。
func _load_world_tree_stage_defs() -> void:
	for path in WORLD_TREE_STAGE_DEF_PATHS:
		var stage_def: Resource = load(path) as Resource
		if stage_def == null:
			push_warning("DefinitionDb: missing WorldTreeStageDef: %s" % path)
			continue
		_world_tree_stage_defs[StringName(str(stage_def.get("stage_id")))] = stage_def


# 加载采集规则定义。
# 形参：无。
func _load_gathering_rule_defs() -> void:
	for path in GATHERING_RULE_DEF_PATHS:
		var gathering_rule_def: GatheringRuleDef = load(path) as GatheringRuleDef
		if gathering_rule_def == null:
			push_warning("DefinitionDb: missing GatheringRuleDef: %s" % path)
			continue
		_gathering_rule_defs[gathering_rule_def.gather_id] = gathering_rule_def


# 加载复苏规则定义。
# 形参：无。
func _load_restoration_rule_defs() -> void:
	for path in RESTORATION_RULE_DEF_PATHS:
		var restoration_rule_def: Resource = load(path) as Resource
		if restoration_rule_def == null:
			push_warning("DefinitionDb: missing RestorationRuleDef: %s" % path)
			continue
		_restoration_rule_defs[StringName(str(restoration_rule_def.get("rule_id")))] = restoration_rule_def


# 加载交互定义。
# 形参：无。
func _load_interaction_defs() -> void:
	for path in INTERACTION_DEF_PATHS:
		var interaction_def: InteractionDef = load(path) as InteractionDef
		if interaction_def == null:
			push_warning("DefinitionDb: missing InteractionDef: %s" % path)
			continue
		_interaction_defs[interaction_def.interaction_id] = interaction_def


# 校验资源定义并返回已知资源 ID 表。
# 形参 errors：错误列表；warnings：警告列表。
func _validate_resource_defs(errors: Array[String], warnings: Array[String]) -> Dictionary:
	var ids: Dictionary = {}
	for path in RESOURCE_DEF_PATHS:
		var resource_def: ResourceDef = _load_validation_resource(path, "ResourceDef") as ResourceDef
		if resource_def == null:
			errors.append("缺少或类型错误的资源定义：%s" % path)
			continue
		_validate_unique_id(resource_def.resource_id, path, "resource_id", ids, errors)
		if resource_def.display_name.strip_edges() == "":
			warnings.append("资源显示名为空：%s" % path)
	return ids


# 校验交互定义，并返回已知交互 ID 表。
# 形参 errors：错误列表；warnings：警告列表。
func _validate_interaction_defs(errors: Array[String], warnings: Array[String]) -> Dictionary:
	var ids: Dictionary = {}
	for path in INTERACTION_DEF_PATHS:
		var interaction_def: InteractionDef = _load_validation_resource(path, "InteractionDef") as InteractionDef
		if interaction_def == null:
			errors.append("缺少或类型错误的交互定义：%s" % path)
			continue
		_validate_unique_id(interaction_def.interaction_id, path, "interaction_id", ids, errors)
		if interaction_def.display_name.strip_edges() == "":
			warnings.append("交互显示名为空：%s" % path)
		if interaction_def.prompt_text.strip_edges() == "":
			warnings.append("交互提示文本为空：%s" % path)
	return ids


# 校验采集规则定义。
# 形参 resource_ids：已知资源 ID 表；errors：错误列表；warnings：警告列表。
func _validate_gathering_rule_defs(resource_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var ids: Dictionary = {}
	for path in GATHERING_RULE_DEF_PATHS:
		var rule_def: GatheringRuleDef = _load_validation_resource(path, "GatheringRuleDef") as GatheringRuleDef
		if rule_def == null:
			errors.append("缺少或类型错误的采集规则：%s" % path)
			continue
		_validate_unique_id(rule_def.gather_id, path, "gather_id", ids, errors)
		_validate_stack_array(rule_def.outputs, "%s.outputs" % path, resource_ids, errors)
		if rule_def.outputs.is_empty():
			warnings.append("采集规则没有配置产出：%s" % path)


# 校验世界树供水定义。
# 形参 resource_ids：已知资源 ID 表；errors：错误列表；warnings：警告列表。
func _validate_world_tree_feed_defs(resource_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var ids: Dictionary = {}
	for path in WORLD_TREE_FEED_DEF_PATHS:
		var feed_def: WorldTreeFeedDef = _load_validation_resource(path, "WorldTreeFeedDef") as WorldTreeFeedDef
		if feed_def == null:
			errors.append("缺少或类型错误的世界树供水定义：%s" % path)
			continue
		_validate_unique_id(feed_def.feed_id, path, "feed_id", ids, errors)
		_validate_stack_array(feed_def.inputs, "%s.inputs" % path, resource_ids, errors)
		_validate_stack_array(feed_def.outputs, "%s.outputs" % path, resource_ids, errors)


# 校验世界树阶段定义。
# 形参 resource_ids：已知资源 ID 表；errors：错误列表；warnings：警告列表。
func _validate_world_tree_stage_defs(resource_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var ids: Dictionary = {}
	var stage_defs: Array[Resource] = []
	for path in WORLD_TREE_STAGE_DEF_PATHS:
		var stage_def: Resource = _load_validation_resource(path, "WorldTreeStageDef") as Resource
		if stage_def == null:
			errors.append("缺少或类型错误的世界树阶段：%s" % path)
			continue
		var stage_id: StringName = StringName(str(stage_def.get("stage_id")))
		_validate_unique_id(stage_id, path, "stage_id", ids, errors)
		if int(stage_def.get("stage_index")) < 1:
			errors.append("世界树阶段序号不能小于 1：%s" % path)
		if str(stage_def.get("display_name")).strip_edges() == "":
			warnings.append("世界树阶段显示名为空：%s" % path)

		var cost_stacks: Array[Resource] = []
		var raw_costs: Variant = stage_def.get("advance_costs")
		if raw_costs is Array:
			for raw_cost in raw_costs:
				var cost_resource: Resource = raw_cost as Resource
				if cost_resource != null:
					cost_stacks.append(cost_resource)
		else:
			errors.append("世界树阶段 advance_costs 不是数组：%s" % path)
		_validate_stack_array(cost_stacks, "%s.advance_costs" % path, resource_ids, errors)
		stage_defs.append(stage_def)

	for stage_def in stage_defs:
		var next_stage_id: StringName = StringName(str(stage_def.get("next_stage_id")))
		if String(next_stage_id) != "" and not ids.has(next_stage_id):
			errors.append("世界树阶段引用了未知下一阶段：%s -> %s" % [StringName(str(stage_def.get("stage_id"))), next_stage_id])

# 校验复苏规则定义。
# 形参 resource_ids：已知资源 ID 表；errors：错误列表；warnings：警告列表。
func _validate_restoration_rule_defs(resource_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var ids: Dictionary = {}
	for path in RESTORATION_RULE_DEF_PATHS:
		var rule_def: Resource = _load_validation_resource(path, "RestorationRuleDef") as Resource
		if rule_def == null:
			errors.append("缺少或类型错误的复苏规则：%s" % path)
			continue
		var rule_id: StringName = StringName(str(rule_def.get("rule_id")))
		_validate_unique_id(rule_id, path, "rule_id", ids, errors)
		if str(rule_def.get("display_name")).strip_edges() == "":
			warnings.append("复苏规则显示名为空：%s" % path)
		if int(rule_def.get("required_absorbed_tree_water")) < 1:
			errors.append("复苏规则触发水量不能小于 1：%s" % path)

		var reward_stacks: Array[Resource] = []
		var raw_rewards: Variant = rule_def.get("rewards")
		if raw_rewards is Array:
			for raw_reward in raw_rewards:
				var reward_resource: Resource = raw_reward as Resource
				if reward_resource != null:
					reward_stacks.append(reward_resource)
		else:
			errors.append("复苏规则 rewards 不是数组：%s" % path)
		_validate_stack_array(reward_stacks, "%s.rewards" % path, resource_ids, errors)

		if str(rule_def.get("first_success_feedback")).strip_edges() == "":
			warnings.append("复苏规则首次成功反馈为空：%s" % path)


# 校验建筑定义。
# 形参 resource_ids：已知资源 ID 表；errors：错误列表；warnings：警告列表。
func _validate_building_defs(resource_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var ids: Dictionary = {}
	for path in BUILDING_DEF_PATHS:
		var building_def: BuildingDef = _load_validation_resource(path, "BuildingDef") as BuildingDef
		if building_def == null:
			errors.append("缺少或类型错误的建筑定义：%s" % path)
			continue
		_validate_unique_id(building_def.building_id, path, "building_id", ids, errors)
		_validate_stack_array(building_def.repair_costs, "%s.repair_costs" % path, resource_ids, errors)
		if building_def.unlocks_purifier_level < 1:
			errors.append("建筑解锁净化器等级不能小于 1：%s" % path)


# 校验净化器定义。
# 形参 resource_ids：已知资源 ID 表；errors：错误列表；warnings：警告列表。
func _validate_purifier_defs(resource_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var ids: Dictionary = {}
	for path in PURIFIER_DEF_PATHS:
		var purifier_def: PurifierDef = _load_validation_resource(path, "PurifierDef") as PurifierDef
		if purifier_def == null:
			errors.append("缺少或类型错误的净化器定义：%s" % path)
			continue
		_validate_unique_id(purifier_def.purifier_id, path, "purifier_id", ids, errors)
		_validate_purifier_levels(purifier_def, path, resource_ids, errors, warnings)

# 校验交互路由表定义。
# 形参 interaction_ids：已知交互 ID 表；errors：错误列表；warnings：警告列表。
func _validate_interaction_route_table_defs(interaction_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	for path in INTERACTION_ROUTE_TABLE_DEF_PATHS:
		var route_table: InteractionRouteTableDef = _load_validation_resource(path, "InteractionRouteTableDef") as InteractionRouteTableDef
		if route_table == null:
			errors.append("缺少或类型错误的交互路由表：%s" % path)
			continue
		_validate_interaction_routes(route_table.routes, path, interaction_ids, errors, warnings)


# 校验交互路由数组中的类型、重复项、交互 ID 和动作 ID。
# 形参 raw_routes：原始路由数组；owner_path：路由表路径；interaction_ids：已知交互 ID 表；errors：错误列表；warnings：警告列表。
func _validate_interaction_routes(raw_routes: Array[Resource], owner_path: String, interaction_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var route_ids: Dictionary = {}
	if raw_routes.is_empty():
		errors.append("交互路由表没有配置任何路由：%s" % owner_path)
		return

	for raw_route in raw_routes:
		var route_def: InteractionRouteDef = raw_route as InteractionRouteDef
		if route_def == null:
			errors.append("交互路由不是 InteractionRouteDef：%s" % owner_path)
			continue
		if not route_def.is_valid_route():
			errors.append("交互路由缺少 interaction_id 或 action_id：%s" % owner_path)
			continue
		_validate_unique_id(route_def.interaction_id, owner_path, "route.interaction_id", route_ids, errors)
		if not interaction_ids.has(route_def.interaction_id):
			errors.append("交互路由引用了未知交互 ID：%s -> %s" % [owner_path, route_def.interaction_id])
		if not KNOWN_INTERACTION_ACTION_IDS.has(route_def.action_id):
			errors.append("交互路由引用了未知动作 ID：%s -> %s" % [owner_path, route_def.action_id])

	for interaction_id in interaction_ids.keys():
		if not route_ids.has(interaction_id):
			warnings.append("交互定义没有对应路由：%s -> %s" % [owner_path, interaction_id])

# 校验单个净化器的等级数组。
# 形参 purifier_def：净化器定义；owner_path：定义来源路径；resource_ids：已知资源 ID 表；errors：错误列表；warnings：警告列表。
func _validate_purifier_levels(purifier_def: PurifierDef, owner_path: String, resource_ids: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var level_ids: Dictionary = {}
	if purifier_def.levels.is_empty():
		errors.append("净化器缺少等级配置：%s" % owner_path)
		return

	for raw_level in purifier_def.levels:
		var level_def: PurifierLevelDef = raw_level as PurifierLevelDef
		if level_def == null:
			errors.append("净化器等级不是 PurifierLevelDef：%s" % owner_path)
			continue
		var safe_level: int = level_def.get_safe_level()
		_validate_unique_int_id(safe_level, owner_path, "level", level_ids, errors)
		_validate_stack_array(level_def.inputs, "%s.level_%d.inputs" % [owner_path, safe_level], resource_ids, errors)
		_validate_stack_array(level_def.outputs, "%s.level_%d.outputs" % [owner_path, safe_level], resource_ids, errors)
		_validate_stack_array(level_def.upgrade_costs, "%s.level_%d.upgrade_costs" % [owner_path, safe_level], resource_ids, errors)
		_validate_effect_array(level_def.effects, "%s.level_%d.effects" % [owner_path, safe_level], errors, warnings)


# 校验资源堆叠数组中的类型、数量和资源 ID。
# 形参 raw_stacks：原始资源数组；owner_label：错误定位文本；resource_ids：已知资源 ID 表；errors：错误列表。
func _validate_stack_array(raw_stacks: Array[Resource], owner_label: String, resource_ids: Dictionary, errors: Array[String]) -> void:
	for raw_stack in raw_stacks:
		var stack_def: ResourceStackDef = raw_stack as ResourceStackDef
		if stack_def == null:
			errors.append("资源堆叠不是 ResourceStackDef：%s" % owner_label)
			continue
		if not stack_def.is_valid_stack():
			errors.append("资源堆叠缺少有效资源 ID 或数量：%s" % owner_label)
			continue
		if not resource_ids.has(stack_def.resource_id):
			errors.append("资源堆叠引用了未知资源 ID：%s -> %s" % [owner_label, stack_def.resource_id])


# 校验效果数组中的类型和基础字段。
# 形参 raw_effects：原始效果数组；owner_label：错误定位文本；errors：错误列表；warnings：警告列表。
func _validate_effect_array(raw_effects: Array[Resource], owner_label: String, errors: Array[String], warnings: Array[String]) -> void:
	for raw_effect in raw_effects:
		var effect_def: PurifierEffectDef = raw_effect as PurifierEffectDef
		if effect_def == null:
			errors.append("净化器效果不是 PurifierEffectDef：%s" % owner_label)
			continue
		if not effect_def.is_valid_effect():
			errors.append("净化器效果缺少 effect_type：%s" % owner_label)
		if String(effect_def.effect_id) == "":
			warnings.append("净化器效果没有 effect_id：%s" % owner_label)

# 校验所有定义路径清单自身是否有重复项或缺失文件。
# 形参 errors：错误列表。
func _validate_definition_path_lists(errors: Array[String]) -> void:
	_validate_path_list(RESOURCE_DEF_PATHS, "资源定义", errors)
	_validate_path_list(BUILDING_DEF_PATHS, "建筑定义", errors)
	_validate_path_list(PURIFIER_DEF_PATHS, "净化器定义", errors)
	_validate_path_list(WORLD_TREE_FEED_DEF_PATHS, "世界树供水定义", errors)
	_validate_path_list(WORLD_TREE_STAGE_DEF_PATHS, "世界树阶段定义", errors)
	_validate_path_list(GATHERING_RULE_DEF_PATHS, "采集规则定义", errors)
	_validate_path_list(RESTORATION_RULE_DEF_PATHS, "复苏规则定义", errors)
	_validate_path_list(INTERACTION_DEF_PATHS, "交互定义", errors)
	_validate_path_list(INTERACTION_ROUTE_TABLE_DEF_PATHS, "交互路由表", errors)


# 校验单个路径清单。
# 形参 paths：待检查路径数组；label：中文类型名；errors：错误列表。
func _validate_path_list(paths: Array[String], label: String, errors: Array[String]) -> void:
	var seen_paths: Dictionary = {}
	for path in paths:
		if path.strip_edges() == "":
			errors.append("%s路径为空" % label)
			continue
		if seen_paths.has(path):
			errors.append("%s路径重复：%s" % [label, path])
			continue
		seen_paths[path] = true
		if not ResourceLoader.exists(path):
			errors.append("%s路径不存在：%s" % [label, path])

# 加载校验用 Resource；路径不存在或类型错误时返回 null。
# 形参 path：资源路径；kind：错误显示用类型名。
func _load_validation_resource(path: String, kind: String) -> Resource:
	if not ResourceLoader.exists(path):
		return null
	var raw_resource: Resource = load(path)
	if raw_resource == null:
		push_warning("DefinitionDb: failed to load %s at %s" % [kind, path])
	return raw_resource


# 校验字符串 ID 是否为空或重复。
# 形参 id_value：待检查 ID；path：来源路径；field_name：字段名；ids：已见 ID 表；errors：错误列表。
func _validate_unique_id(id_value: StringName, path: String, field_name: String, ids: Dictionary, errors: Array[String]) -> void:
	if String(id_value) == "":
		errors.append("%s 为空：%s" % [field_name, path])
		return
	if ids.has(id_value):
		errors.append("%s 重复：%s 同时出现在 %s 和 %s" % [field_name, id_value, ids[id_value], path])
		return
	ids[id_value] = path


# 校验整数 ID 是否重复。
# 形参 id_value：待检查数字；path：来源路径；field_name：字段名；ids：已见 ID 表；errors：错误列表。
func _validate_unique_int_id(id_value: int, path: String, field_name: String, ids: Dictionary, errors: Array[String]) -> void:
	if id_value < 1:
		errors.append("%s 不能小于 1：%s" % [field_name, path])
		return
	if ids.has(id_value):
		errors.append("%s 重复：%d 出现在 %s" % [field_name, id_value, path])
		return
	ids[id_value] = path


# 将校验结果输出到 Godot 警告面板；没有问题时保持安静。
# 形参 result：validate_definitions() 返回的结果字典。
func _log_validation_result(result: Dictionary) -> void:
	var errors: Array = result.get("errors", []) as Array
	var warnings: Array = result.get("warnings", []) as Array
	for message in errors:
		push_warning("DefinitionDb validation error: %s" % str(message))
	for message in warnings:
		push_warning("DefinitionDb validation warning: %s" % str(message))
