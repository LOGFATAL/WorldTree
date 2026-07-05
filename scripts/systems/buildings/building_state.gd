extends Node
class_name BuildingState

# 建筑状态：保存当前地图里建筑是否修复，并根据建筑 ID 从 DefinitionDb 查询静态配置。
# 当前只配置净化池废墟，但内部已经按 building_id 组织，方便后续扩展多建筑。

# 建筑状态变化后发出；purification_basin_repaired 表示净化池废墟是否已经修复。
signal building_state_changed(purification_basin_repaired: bool)

# 任意建筑修复状态变化后发出；building_id 是变化的建筑稳定 ID，repaired 表示是否修复。
signal building_repair_state_changed(building_id: StringName, repaired: bool)

# 净化池废墟建筑 ID；对应 data/definitions/buildings/purification_basin_ruin_01.tres。
@export var purification_basin_id: StringName = GameIds.INTERACTION_PURIFICATION_BASIN_RUIN

# 当前场景会主动解析的建筑 ID 列表；后续新增建筑时优先加入这里。
@export var known_building_ids: Array[StringName] = [GameIds.INTERACTION_PURIFICATION_BASIN_RUIN]

# 已修复建筑表；键是 building_id，值为 true 表示已修复。
var _repaired_buildings: Dictionary = {}

# 已解析建筑定义表；键是 building_id，值是 BuildingDef。
var _building_defs: Dictionary = {}


# 场景就绪后解析建筑定义，并推送一次建筑状态，方便 HUD 初始化。
# 形参：无。
func _ready() -> void:
	_resolve_definition_exports()
	_emit_building_state_changed()


# 判断指定建筑是否已经修复。
# 形参 building_id：建筑稳定 ID。
func is_building_repaired(building_id: StringName) -> bool:
	return bool(_repaired_buildings.get(building_id, false))


# 判断净化池废墟是否已经修复。
# 形参：无。
func is_purification_basin_repaired() -> bool:
	return is_building_repaired(_get_purification_basin_id())


# 返回指定建筑的定义；缓存中没有时会尝试从 DefinitionDb 查询。
# 形参 building_id：建筑稳定 ID。
func get_building_def(building_id: StringName) -> BuildingDef:
	if _building_defs.has(building_id):
		return _building_defs[building_id] as BuildingDef

	var building_def: BuildingDef = _load_building_def(building_id)
	if building_def != null:
		_building_defs[building_id] = building_def
	return building_def


# 返回指定建筑的修复消耗数组。
# 形参 building_id：建筑稳定 ID。
func get_repair_cost_stacks(building_id: StringName) -> Array[ResourceStackDef]:
	var building_def: BuildingDef = get_building_def(building_id)
	if building_def == null:
		return []
	return building_def.get_repair_cost_stacks()


# 返回净化池废墟的修复消耗数组。
# 形参：无。
func get_purification_basin_repair_cost_stacks() -> Array[ResourceStackDef]:
	return get_repair_cost_stacks(_get_purification_basin_id())


# 返回指定建筑修复后解锁的净化器等级；没有配置时返回 1。
# 形参 building_id：建筑稳定 ID。
func get_unlocked_purifier_level_for_building(building_id: StringName) -> int:
	var building_def: BuildingDef = get_building_def(building_id)
	if building_def == null:
		return 1
	if not is_building_repaired(building_id):
		return 1
	if building_def.unlocks_purifier_level < 1:
		return 1
	return building_def.unlocks_purifier_level


# 返回当前已解锁的净化器等级；净化池未修复时固定为 1 级。
# 形参：无。
func get_unlocked_purifier_level() -> int:
	return get_unlocked_purifier_level_for_building(_get_purification_basin_id())


# 尝试把指定建筑标记为已修复。
# 形参 building_id：建筑稳定 ID。
func repair_building(building_id: StringName) -> bool:
	if String(building_id) == "":
		return false
	if is_building_repaired(building_id):
		return false

	_repaired_buildings[building_id] = true
	building_repair_state_changed.emit(building_id, true)
	_emit_building_state_changed()
	_emit_building_repaired_event(building_id)
	return true


# 尝试把净化池废墟标记为已修复。
# 形参：无。
func repair_purification_basin() -> bool:
	return repair_building(_get_purification_basin_id())


# 返回当前建筑状态快照，供 HUD 或控制器初始化使用。
# 形参：无。
func get_building_state() -> Dictionary:
	return {
		"purification_basin_id": String(_get_purification_basin_id()),
		"purification_basin_repaired": is_purification_basin_repaired(),
		"repaired_buildings": _get_repaired_building_strings(),
	}


# 返回可存档的建筑状态数据；当前只保存稳定 ID，不保存节点引用。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"repaired_buildings": _get_repaired_building_strings(),
	}


# 从存档数据恢复建筑状态；缺失字段会使用默认空状态。
# 形参 data：由 get_save_data() 或未来 SaveService 提供的建筑状态字典。
func load_save_data(data: Dictionary) -> void:
	_repaired_buildings.clear()

	var raw_repaired_buildings: Array = []
	if data.has("repaired_buildings") and data["repaired_buildings"] is Array:
		raw_repaired_buildings = data["repaired_buildings"] as Array

	for raw_building_id in raw_repaired_buildings:
		var building_id: StringName = StringName(str(raw_building_id))
		_repaired_buildings[building_id] = true

	_emit_building_state_changed()


# 从 DefinitionDb 解析当前场景已知建筑 ID 对应的 .tres 定义。
# 形参：无。
func _resolve_definition_exports() -> void:
	_building_defs.clear()

	for building_id in known_building_ids:
		var building_def: BuildingDef = _load_building_def(building_id)
		if building_def == null:
			continue
		_building_defs[building_id] = building_def

	var purification_basin_def: BuildingDef = _load_building_def(_get_purification_basin_id())
	if purification_basin_def != null:
		_building_defs[_get_purification_basin_id()] = purification_basin_def


# 从 DefinitionDb 读取单个建筑定义。
# 形参 building_id：建筑稳定 ID。
func _load_building_def(building_id: StringName) -> BuildingDef:
	var definition_db: Node = _get_definition_db()
	if definition_db == null:
		push_warning("BuildingState: DefinitionDb is missing, building definitions are unavailable.")
		return null
	if not definition_db.has_method("get_building_def"):
		push_warning("BuildingState: DefinitionDb does not provide get_building_def().")
		return null

	var raw_building_def: Variant = definition_db.call("get_building_def", building_id)
	var building_def: BuildingDef = raw_building_def as BuildingDef
	if building_def == null:
		push_warning("BuildingState: missing BuildingDef for id: %s" % building_id)
	return building_def


# 返回净化池废墟建筑 ID；配置为空时仍回退到当前 MVP 的默认 ID。
# 形参：无。
func _get_purification_basin_id() -> StringName:
	if String(purification_basin_id) == "":
		return GameIds.INTERACTION_PURIFICATION_BASIN_RUIN
	return purification_basin_id


# 返回所有已修复建筑 ID 的字符串数组。
# 形参：无。
func _get_repaired_building_strings() -> Array[String]:
	var repaired_buildings: Array[String] = []
	for raw_building_id in _repaired_buildings.keys():
		var building_id: StringName = StringName(str(raw_building_id))
		if not is_building_repaired(building_id):
			continue
		repaired_buildings.append(String(building_id))
	return repaired_buildings


# 返回 DefinitionDb Autoload 节点；不存在时返回 null。
# 形参：无。
func _get_definition_db() -> Node:
	return get_node_or_null("/root/DefinitionDb")


# 返回 EventBus Autoload 节点；不存在时返回 null。
# 形参：无。
func _get_event_bus() -> Node:
	return get_node_or_null("/root/EventBus")


# 发出当前建筑状态。
# 形参：无。
func _emit_building_state_changed() -> void:
	building_state_changed.emit(is_purification_basin_repaired())


# 广播建筑修复领域事件，供未来任务、音效或 UI 系统监听。
# 形参 building_id：刚刚修复完成的建筑稳定 ID。
func _emit_building_repaired_event(building_id: StringName) -> void:
	var event_bus: Node = _get_event_bus()
	if event_bus != null and event_bus.has_method("emit_building_repaired"):
		event_bus.call("emit_building_repaired", building_id)