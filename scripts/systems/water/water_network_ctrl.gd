extends Node
class_name WaterNetworkCtrl

# 世界树水网运行时服务：只建立淡水移除计划，不拥有消费者事务。

signal network_state_changed(enabled: bool)
signal supply_changed()

const WORLD_TREE_FACILITY_ID: int = 10000
const WATER_ITEM_ID: int = 1001

@export var facility_registry_ctrl: FacilityRegistryCtrl = null
@export var main_save_ctrl: MainSaveCtrl = null

var _world_tree_facility: FacilityComp = null
var _world_tree_ctrl: WorldTreeCtrl = null
var _central_water: ItemContainerComp = null
var _network_enabled: bool = false
var _supply_change_scheduled: bool = false


func _ready() -> void:
	assert(is_instance_valid(facility_registry_ctrl), "WaterNetworkCtrl：缺少 FacilityRegistryCtrl。")
	facility_registry_ctrl.facility_registered.connect(_on_facility_registered)
	facility_registry_ctrl.facility_unregistered.connect(_on_facility_unregistered)
	if is_instance_valid(main_save_ctrl):
		main_save_ctrl.load_completed.connect(_on_load_completed)
	_refresh_registered_world_tree()


# 返回当前世界树等级是否已经开启水网能力。
func is_network_enabled() -> bool:
	return _network_enabled


# 返回当前中央水槽淡水数量；未完成合法绑定时返回零。
func get_central_water_amount() -> int:
	return _central_water.get_amount(WATER_ITEM_ID) if is_instance_valid(_central_water) else 0


# 建立本地优先、中央补缺的淡水移除计划，不提交任何容器变化。
func build_supply_plan(
	required_amount: int,
	local_container: ItemContainerComp = null,
	consumer_context: Dictionary = {}
) -> SystemResult:
	if required_amount <= 0:
		return SystemResult.failure("淡水需求必须大于零。")

	var local_available := local_container.get_amount(WATER_ITEM_ID) if is_instance_valid(local_container) else 0
	var local_amount := mini(local_available, required_amount)
	var central_required := required_amount - local_amount
	var central_available := get_central_water_amount() if _network_enabled else 0
	var diagnostics := {
		"required_amount": required_amount,
		"local_amount": local_amount,
		"central_amount": 0,
		"central_available": central_available,
		"network_enabled": _network_enabled,
		"network_shortage": false,
		"consumer_context": consumer_context.duplicate(true),
	}
	if central_required > 0 and not _network_enabled:
		return SystemResult.failure("本地淡水不足。", diagnostics)
	if central_required > 0 and not is_instance_valid(_central_water):
		diagnostics["network_shortage"] = true
		GameLog.error(GameLog.FACILITY, "水网已开启但中央水槽绑定无效。", consumer_context)
		return SystemResult.failure("中央水槽不可用。", diagnostics)
	if central_required > central_available:
		diagnostics["network_shortage"] = true
		return SystemResult.failure("中央淡水不足。", diagnostics)

	var plans: Array[Dictionary] = []
	if local_amount > 0:
		var local_items: Array[ItemStack] = [ItemStack.new(WATER_ITEM_ID, local_amount)]
		var local_result := local_container.build_remove_plan(local_items)
		if not local_result.succeeded:
			return SystemResult.failure("本地淡水计划建立失败。", diagnostics)
		plans.append({"container": local_container, "plan": local_result.changes})
	if central_required > 0:
		var central_items: Array[ItemStack] = [ItemStack.new(WATER_ITEM_ID, central_required)]
		var central_result := _central_water.build_remove_plan(central_items)
		if not central_result.succeeded:
			diagnostics["network_shortage"] = true
			return SystemResult.failure("中央淡水计划建立失败。", diagnostics)
		plans.append({"container": _central_water, "plan": central_result.changes})

	diagnostics["central_amount"] = central_required
	diagnostics["plans"] = plans
	return SystemResult.success("淡水供给计划已经建立。", diagnostics)


func _on_facility_registered(facility: FacilityComp, _region_id: StringName) -> void:
	_bind_facility_consumers(facility)
	if facility.facility_id == WORLD_TREE_FACILITY_ID:
		_bind_world_tree(facility)


func _on_facility_unregistered(instance_id: StringName, _region_id: StringName) -> void:
	if is_instance_valid(_world_tree_facility) and _world_tree_facility.instance_id == instance_id:
		_clear_world_tree_binding()


func _on_world_tree_level_changed(_previous_level: int, _current_level: int) -> void:
	_refresh_network_state()


func _on_central_water_changed(item_id: int, _previous_amount: int, _current_amount: int) -> void:
	if item_id == WATER_ITEM_ID:
		_schedule_supply_changed()


func _on_load_completed() -> void:
	_refresh_registered_world_tree()
	_refresh_network_state(true)


func _refresh_registered_world_tree() -> void:
	var result := facility_registry_ctrl.get_unique_facility_by_type(WORLD_TREE_FACILITY_ID)
	if result.succeeded:
		_bind_world_tree(result.changes["facility"] as FacilityComp)


func _bind_world_tree(facility: FacilityComp) -> void:
	if not is_instance_valid(facility):
		return
	var world_tree := _find_world_tree_ctrl(facility.get_parent())
	if not is_instance_valid(world_tree) or world_tree.facility_comp != facility:
		GameLog.error(GameLog.WORLD_TREE, "水网找不到正式世界树控制器。", {"instance_id": facility.instance_id})
		assert(false, "WaterNetworkCtrl：正式世界树运行时合同缺失。")
		return
	if not is_instance_valid(world_tree.water_container):
		GameLog.error(GameLog.WORLD_TREE, "水网找不到世界树中央水槽。", {"instance_id": facility.instance_id})
		assert(false, "WaterNetworkCtrl：世界树中央水槽合同缺失。")
		return

	_disconnect_world_tree_signals()
	_world_tree_facility = facility
	_world_tree_ctrl = world_tree
	_central_water = world_tree.water_container
	_world_tree_facility.level_changed.connect(_on_world_tree_level_changed)
	_central_water.item_amount_changed.connect(_on_central_water_changed)
	_refresh_network_state(true)


func _clear_world_tree_binding() -> void:
	_disconnect_world_tree_signals()
	_world_tree_facility = null
	_world_tree_ctrl = null
	_central_water = null
	var changed := _network_enabled
	_network_enabled = false
	if changed:
		network_state_changed.emit(false)
	_schedule_supply_changed()


func _disconnect_world_tree_signals() -> void:
	if is_instance_valid(_world_tree_facility):
		if _world_tree_facility.level_changed.is_connected(_on_world_tree_level_changed):
			_world_tree_facility.level_changed.disconnect(_on_world_tree_level_changed)
	if is_instance_valid(_central_water):
		if _central_water.item_amount_changed.is_connected(_on_central_water_changed):
			_central_water.item_amount_changed.disconnect(_on_central_water_changed)


func _refresh_network_state(force_supply_refresh: bool = false) -> void:
	var enabled := false
	if is_instance_valid(_world_tree_facility):
		enabled = ConfigDb.facility.has_component(
			_world_tree_facility.facility_id,
			_world_tree_facility.level,
			GlobalConfig.CompType.WATER_NETWORK
		)
	var changed := enabled != _network_enabled
	_network_enabled = enabled
	if changed:
		network_state_changed.emit(_network_enabled)
	if changed or force_supply_refresh:
		_schedule_supply_changed()


func _bind_facility_consumers(facility: FacilityComp) -> void:
	var root := facility.get_parent()
	if not is_instance_valid(root):
		return
	_bind_consumers_in_subtree(root)


func _bind_consumers_in_subtree(node: Node) -> void:
	for child: Node in node.get_children():
		if child is ProcessingComp:
			(child as ProcessingComp).bind_water_network(self)
		elif child.has_method("bind_water_network"):
			child.call("bind_water_network", self)
		_bind_consumers_in_subtree(child)


func _find_world_tree_ctrl(node: Node) -> WorldTreeCtrl:
	if node is WorldTreeCtrl:
		return node as WorldTreeCtrl
	for child: Node in node.get_children():
		var result := _find_world_tree_ctrl(child)
		if is_instance_valid(result):
			return result
	return null


func _schedule_supply_changed() -> void:
	if _supply_change_scheduled or not is_inside_tree():
		return
	_supply_change_scheduled = true
	_emit_supply_changed.call_deferred()


func _emit_supply_changed() -> void:
	_supply_change_scheduled = false
	if is_inside_tree():
		supply_changed.emit()
