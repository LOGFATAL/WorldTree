extends Node
class_name ResourceBank

# 资源银行：统一保存当前闭环里会变化的资源数量。
# 静态资源定义、中文显示名和后续表格数据都交给 DefinitionDb 维护。

# 污水资源 ID；用于采集、净化和后续数据化规则。
const POLLUTED_WATER: StringName = GameIds.RESOURCE_POLLUTED_WATER

# 淡水资源 ID；用于供给世界树和后续建筑消耗。
const CLEAN_WATER: StringName = GameIds.RESOURCE_CLEAN_WATER

# 世界树今日储水资源 ID；睡觉结算时会被世界树吸收。
const TREE_WATER: StringName = GameIds.RESOURCE_TREE_WATER

# 生命芽资源 ID；当前由第一次复苏奖励，用于修复第一座建筑。
const LIFE_SPROUTS: StringName = GameIds.RESOURCE_LIFE_SPROUTS

# 资源数量变化后发出；四个形参分别是当前污水、淡水、世界树储水和生命芽数量。
signal resources_changed(polluted_water: int, clean_water: int, tree_water: int, life_sprouts: int)

# 当前污水数量。
var polluted_water: int = 0

# 当前淡水数量。
var clean_water: int = 0

# 当前世界树今日储水数量。
var tree_water: int = 0

# 当前生命芽数量。
var life_sprouts: int = 0


# 场景或服务就绪后主动发出一次资源状态，方便 HUD 和监听者初始化。
# 形参：无。
func _ready() -> void:
	_emit_resources_changed()


# 查询指定资源的当前数量。
# 形参 resource_id：资源稳定 ID，例如 polluted_water 或 clean_water。
func get_amount(resource_id: StringName) -> int:
	match resource_id:
		POLLUTED_WATER:
			return polluted_water
		CLEAN_WATER:
			return clean_water
		TREE_WATER:
			return tree_water
		LIFE_SPROUTS:
			return life_sprouts
		_:
			push_warning("ResourceBank: unknown resource id: %s" % resource_id)
			return 0


# 返回资源定义；资源定义由 DefinitionDb 统一加载，找不到时返回 null。
# 形参 resource_id：需要查询的资源稳定 ID。
func get_resource_def(resource_id: StringName) -> ResourceDef:
	var definition_db: Node = _get_definition_db()
	if definition_db == null:
		return null
	if not definition_db.has_method("get_resource_def"):
		return null

	var raw_resource_def: Variant = definition_db.call("get_resource_def", resource_id)
	return raw_resource_def as ResourceDef


# 返回资源显示名；没有定义时回退为资源 ID 字符串。
# 形参 resource_id：需要查询显示名的资源稳定 ID。
func get_resource_display_name(resource_id: StringName) -> String:
	var definition_db: Node = _get_definition_db()
	if definition_db != null and definition_db.has_method("get_resource_display_name"):
		var raw_display_name: Variant = definition_db.call("get_resource_display_name", resource_id)
		return str(raw_display_name)

	var resource_def: ResourceDef = get_resource_def(resource_id)
	if resource_def == null:
		return String(resource_id)
	return resource_def.display_name


# 增加指定资源数量。
# 形参 resource_id：资源稳定 ID；amount：要增加的数量，必须大于 0。
func add_resource(resource_id: StringName, amount: int) -> void:
	if amount <= 0:
		push_warning("ResourceBank: add_resource amount must be positive: %d" % amount)
		return

	_set_amount(resource_id, get_amount(resource_id) + amount)
	_emit_resources_changed()


# 判断指定资源是否足够支付。
# 形参 resource_id：资源稳定 ID；amount：需要支付的数量。
func can_spend(resource_id: StringName, amount: int) -> bool:
	if amount <= 0:
		return true
	return get_amount(resource_id) >= amount


# 尝试扣除指定资源，数量不足时返回 false。
# 形参 resource_id：资源稳定 ID；amount：要扣除的数量。
func spend_resource(resource_id: StringName, amount: int) -> bool:
	if amount <= 0:
		return true
	if not can_spend(resource_id, amount):
		return false

	_set_amount(resource_id, get_amount(resource_id) - amount)
	_emit_resources_changed()
	return true


# 清空指定资源并返回清空前的数量。
# 形参 resource_id：资源稳定 ID。
func clear_resource(resource_id: StringName) -> int:
	var previous_amount: int = get_amount(resource_id)
	if previous_amount <= 0:
		return 0

	_set_amount(resource_id, 0)
	_emit_resources_changed()
	return previous_amount


# 重置所有资源数量，供未来新游戏、读档失败或调试流程使用。
# 形参：无。
func reset_amounts() -> void:
	_set_amount(POLLUTED_WATER, 0)
	_set_amount(CLEAN_WATER, 0)
	_set_amount(TREE_WATER, 0)
	_set_amount(LIFE_SPROUTS, 0)
	_emit_resources_changed()


# 返回当前四种资源的快照，供控制器初始化 UI 使用。
# 形参：无。
func get_snapshot() -> Dictionary:
	return {
		POLLUTED_WATER: polluted_water,
		CLEAN_WATER: clean_water,
		TREE_WATER: tree_water,
		LIFE_SPROUTS: life_sprouts,
	}


# 返回可存档的资源数据；只保存稳定 ID 和基础整数，不保存节点引用。
# 形参：无。
func get_save_data() -> Dictionary:
	return {
		"save_version": 1,
		"amounts": {
			String(POLLUTED_WATER): polluted_water,
			String(CLEAN_WATER): clean_water,
			String(TREE_WATER): tree_water,
			String(LIFE_SPROUTS): life_sprouts,
		},
	}


# 从存档数据恢复资源数量；缺失字段会回到 0。
# 形参 data：由 get_save_data() 或未来 SaveService 提供的资源状态字典。
func load_save_data(data: Dictionary) -> void:
	var raw_amounts: Variant = data.get("amounts", {})
	if raw_amounts is Dictionary:
		_set_amount(POLLUTED_WATER, int(raw_amounts.get(String(POLLUTED_WATER), 0)))
		_set_amount(CLEAN_WATER, int(raw_amounts.get(String(CLEAN_WATER), 0)))
		_set_amount(TREE_WATER, int(raw_amounts.get(String(TREE_WATER), 0)))
		_set_amount(LIFE_SPROUTS, int(raw_amounts.get(String(LIFE_SPROUTS), 0)))
	else:
		_set_amount(POLLUTED_WATER, 0)
		_set_amount(CLEAN_WATER, 0)
		_set_amount(TREE_WATER, 0)
		_set_amount(LIFE_SPROUTS, 0)

	_emit_resources_changed()


# 返回 DefinitionDb Autoload 节点；不存在时返回 null。
# 形参：无。
func _get_definition_db() -> Node:
	return get_node_or_null("/root/DefinitionDb")


# 返回 EventBus Autoload 节点；不存在时返回 null。
# 形参：无。
func _get_event_bus() -> Node:
	return get_node_or_null("/root/EventBus")


# 设置指定资源数量，不直接发信号，由调用方决定何时广播。
# 形参 resource_id：资源稳定 ID；amount：新的资源数量。
func _set_amount(resource_id: StringName, amount: int) -> void:
	var safe_amount: int = amount
	if safe_amount < 0:
		safe_amount = 0

	match resource_id:
		POLLUTED_WATER:
			polluted_water = safe_amount
		CLEAN_WATER:
			clean_water = safe_amount
		TREE_WATER:
			tree_water = safe_amount
		LIFE_SPROUTS:
			life_sprouts = safe_amount
		_:
			push_warning("ResourceBank: cannot set unknown resource id: %s" % resource_id)


# 发出当前资源数量，并同步到 EventBus。
# 形参：无。
func _emit_resources_changed() -> void:
	resources_changed.emit(polluted_water, clean_water, tree_water, life_sprouts)

	var event_bus: Node = _get_event_bus()
	if event_bus != null and event_bus.has_method("emit_resources_changed"):
		event_bus.call("emit_resources_changed", polluted_water, clean_water, tree_water, life_sprouts)