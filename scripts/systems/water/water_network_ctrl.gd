extends Node
class_name WaterNetworkCtrl

# 世界树水网运行时服务：管理自动供水顺序，但不拥有消费者事务。

signal network_state_changed(enabled: bool)
signal supply_changed()
signal reserve_changed(value: int)
signal requests_changed()

enum RequestPriority {
	ONCE_ORDER,
	BACKGROUND,
}

enum WaitReason {
	NONE,
	CENTRAL_SHORTAGE,
	RESERVE_LIMIT,
	ROTATION,
	CAPACITY_EXCEEDED,
}

const WORLD_TREE_FACILITY_ID: int = 10000
const WATER_ITEM_ID: int = 1001
const SAVE_KEYS: Array[String] = [
	"minimum_water_reserve",
	"last_granted_once_consumer_id",
	"last_granted_background_consumer_id",
]

@export var facility_registry_ctrl: FacilityRegistryCtrl = null
@export var main_save_ctrl: MainSaveCtrl = null

var minimum_water_reserve: int = 0
var last_granted_once_consumer_id: StringName = &""
var last_granted_background_consumer_id: StringName = &""

var _world_tree_facility: FacilityComp = null
var _world_tree_ctrl: WorldTreeCtrl = null
var _central_water: ItemContainerComp = null
var _network_enabled: bool = false
var _supply_change_scheduled: bool = false
var _dispatch_scheduled: bool = false
var _dispatching: bool = false
var _requests: Dictionary[StringName, Dictionary] = {}
var _request_generations: Dictionary[StringName, int] = {}
var _active_grant_consumer_id: StringName = &""
var _active_grant_generation: int = 0
var _active_grant_amount: int = 0


func _ready() -> void:
	assert(is_instance_valid(facility_registry_ctrl), "WaterNetworkCtrl：缺少 FacilityRegistryCtrl。")
	facility_registry_ctrl.facility_registered.connect(_on_facility_registered)
	facility_registry_ctrl.facility_unregistered.connect(_on_facility_unregistered)
	if is_instance_valid(main_save_ctrl):
		main_save_ctrl.load_completed.connect(_on_load_completed)
	_refresh_registered_world_tree()


func is_network_enabled() -> bool:
	return _network_enabled


func get_central_water_amount() -> int:
	return _central_water.get_amount(WATER_ITEM_ID) if is_instance_valid(_central_water) else 0


func get_central_water_capacity() -> int:
	if not is_instance_valid(_world_tree_ctrl) or not is_instance_valid(_world_tree_facility):
		return 0
	if not is_instance_valid(_world_tree_ctrl.water_storage_binder):
		return _central_water.get_slot_count() * ConfigDb.item.get_max_stack(WATER_ITEM_ID)
	var slot_info := ConfigDb.facility.get_storage_slot(
		_world_tree_facility.facility_id,
		_world_tree_facility.level,
		_world_tree_ctrl.water_storage_binder.storage_key,
		0
	)
	if slot_info == null:
		return 0
	return slot_info.max_stack if slot_info.max_stack > 0 else ConfigDb.item.get_max_stack(WATER_ITEM_ID)


func get_automatic_available_amount() -> int:
	return maxi(get_central_water_amount() - minimum_water_reserve, 0) if _network_enabled else 0


func get_waiting_request_count() -> int:
	return _requests.size() if _network_enabled else 0


func set_minimum_water_reserve(value: int) -> SystemResult:
	if value < 0:
		return SystemResult.failure("最低保留量不能小于零。")
	var clamped_value := mini(value, get_central_water_capacity())
	if minimum_water_reserve == clamped_value:
		return SystemResult.success("最低保留量未变化。")
	var previous_value := minimum_water_reserve
	minimum_water_reserve = clamped_value
	reserve_changed.emit(minimum_water_reserve)
	requests_changed.emit()
	_schedule_supply_changed()
	if minimum_water_reserve < previous_value:
		_schedule_dispatch()
	return SystemResult.success("最低保留量已经更新。", {"value": minimum_water_reserve})


func would_breach_minimum_reserve(central_amount: int) -> bool:
	return central_amount > 0 and get_central_water_amount() - central_amount < minimum_water_reserve


func get_save_data() -> Dictionary:
	return {
		"minimum_water_reserve": minimum_water_reserve,
		"last_granted_once_consumer_id": String(last_granted_once_consumer_id),
		"last_granted_background_consumer_id": String(last_granted_background_consumer_id),
	}


func can_load_save_data(data: Dictionary) -> SystemResult:
	if not _has_exact_keys(data, SAVE_KEYS):
		return SystemResult.failure("存档 water_network 字段无效。")
	if not _is_nonnegative_integer(data["minimum_water_reserve"]):
		return SystemResult.failure("存档最低保留量无效。")
	if not data["last_granted_once_consumer_id"] is String:
		return SystemResult.failure("存档一次性订单供水游标无效。")
	if not data["last_granted_background_consumer_id"] is String:
		return SystemResult.failure("存档后台供水游标无效。")
	return SystemResult.success("水网存档有效。")


func load_save_data(data: Dictionary) -> SystemResult:
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation
	var saved_reserve := int(data["minimum_water_reserve"])
	minimum_water_reserve = mini(saved_reserve, get_central_water_capacity())
	if minimum_water_reserve != saved_reserve:
		GameLog.warn(GameLog.WORLD_TREE, "存档最低保留量超过当前水槽容量，已自动收敛。", {
			"saved_value": saved_reserve,
			"capacity": get_central_water_capacity(),
		})
	last_granted_once_consumer_id = StringName(data["last_granted_once_consumer_id"])
	last_granted_background_consumer_id = StringName(data["last_granted_background_consumer_id"])
	_clear_requests()
	_request_generations.clear()
	reserve_changed.emit(minimum_water_reserve)
	return SystemResult.success("水网状态已经恢复。")


# 建立玩家主动行为使用的本地优先、中央补缺计划；最低保留量不限制此入口。
func build_supply_plan(
	required_amount: int,
	local_container: ItemContainerComp = null,
	consumer_context: Dictionary = {}
) -> SystemResult:
	if required_amount <= 0:
		return SystemResult.failure("淡水需求必须大于零。")

	var diagnostics := _build_supply_diagnostics(required_amount, local_container, consumer_context)
	var central_required := int(diagnostics["central_required"])
	if central_required > 0 and not _network_enabled:
		return SystemResult.failure("本地淡水不足。", diagnostics)
	if central_required > 0 and not is_instance_valid(_central_water):
		diagnostics["network_shortage"] = true
		GameLog.error(GameLog.FACILITY, "水网已开启但中央水槽绑定无效。", consumer_context)
		return SystemResult.failure("中央水槽不可用。", diagnostics)
	if central_required > int(diagnostics["central_available"]):
		diagnostics["network_shortage"] = true
		return SystemResult.failure("中央淡水不足。", diagnostics)

	var plans: Array[Dictionary] = []
	var local_amount := int(diagnostics["local_amount"])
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


func get_automatic_supply_snapshot(
	required_amount: int,
	local_container: ItemContainerComp = null,
	consumer_context: Dictionary = {}
) -> Dictionary:
	var snapshot := _build_supply_diagnostics(required_amount, local_container, consumer_context)
	var central_required := int(snapshot["central_required"])
	snapshot["central_amount"] = central_required
	snapshot["automatic_available"] = get_automatic_available_amount()
	snapshot["central_capacity"] = get_central_water_capacity()
	snapshot["succeeded"] = central_required <= 0 or (
		_network_enabled and central_required <= get_automatic_available_amount()
	)
	if central_required > get_central_water_capacity():
		snapshot["wait_reason"] = WaitReason.CAPACITY_EXCEEDED
	elif central_required > get_automatic_available_amount():
		snapshot["wait_reason"] = (
			WaitReason.RESERVE_LIMIT
			if central_required <= get_central_water_amount()
			else WaitReason.CENTRAL_SHORTAGE
		)
	else:
		snapshot["wait_reason"] = WaitReason.NONE
	return snapshot


func register_automatic_request(
	consumer_id: StringName,
	priority: RequestPriority,
	required_central_amount: int,
	commit_callback: Callable
) -> SystemResult:
	if consumer_id.is_empty() or required_central_amount <= 0 or not commit_callback.is_valid():
		return SystemResult.failure("自动供水请求字段无效。")
	if priority < 0 or priority >= RequestPriority.size():
		return SystemResult.failure("自动供水请求优先级无效。")
	if not _network_enabled or not is_instance_valid(_central_water):
		cancel_automatic_request(consumer_id)
		return SystemResult.failure("水网尚未开启。")
	if required_central_amount > get_central_water_capacity():
		cancel_automatic_request(consumer_id)
		return SystemResult.failure("单轮供水需求超过水网容量。", {
			"wait_reason": WaitReason.CAPACITY_EXCEEDED,
		})

	var existing := _requests.get(consumer_id, {}) as Dictionary
	if not existing.is_empty():
		var unchanged: bool = (
			int(existing["priority"]) == priority
			and int(existing["required_central_amount"]) == required_central_amount
			and existing["commit_callback"] == commit_callback
		)
		if unchanged:
			return SystemResult.success("自动供水请求未变化。", {"generation": int(existing["generation"])})

	var generation := _next_generation(consumer_id)
	_requests[consumer_id] = {
		"consumer_id": consumer_id,
		"priority": priority,
		"required_central_amount": required_central_amount,
		"generation": generation,
		"commit_callback": commit_callback,
	}
	requests_changed.emit()
	_schedule_dispatch()
	return SystemResult.success("自动供水请求已经登记。", {"generation": generation})


func cancel_automatic_request(consumer_id: StringName) -> void:
	if consumer_id.is_empty() or not _requests.has(consumer_id):
		return
	_requests.erase(consumer_id)
	_next_generation(consumer_id)
	requests_changed.emit()
	_schedule_dispatch()


func get_request_wait_reason(consumer_id: StringName) -> WaitReason:
	if not _requests.has(consumer_id):
		return WaitReason.NONE
	var request := _requests[consumer_id] as Dictionary
	var next_request := _select_next_request()
	if next_request.is_empty() or StringName(next_request["consumer_id"]) != consumer_id:
		return WaitReason.ROTATION
	var required_amount := int(request["required_central_amount"])
	if required_amount <= get_automatic_available_amount():
		return WaitReason.NONE
	return (
		WaitReason.RESERVE_LIMIT
		if required_amount <= get_central_water_amount()
		else WaitReason.CENTRAL_SHORTAGE
	)


func build_granted_supply_plan(
	consumer_id: StringName,
	generation: int,
	required_amount: int,
	local_container: ItemContainerComp = null,
	consumer_context: Dictionary = {}
) -> SystemResult:
	if consumer_id != _active_grant_consumer_id or generation != _active_grant_generation:
		return SystemResult.failure("自动供水批准已经失效。")
	var local_available := local_container.get_amount(WATER_ITEM_ID) if is_instance_valid(local_container) else 0
	var central_required := required_amount - mini(local_available, required_amount)
	if central_required <= 0 or central_required > _active_grant_amount:
		return SystemResult.failure("自动供水批准与当前中央缺口不一致。")
	if central_required > get_automatic_available_amount():
		return SystemResult.failure("自动可用淡水不足。", {"network_shortage": true})
	return build_supply_plan(required_amount, local_container, consumer_context)


func _on_facility_registered(facility: FacilityComp, _region_id: StringName) -> void:
	_bind_facility_consumers(facility)
	if facility.facility_id == WORLD_TREE_FACILITY_ID:
		_bind_world_tree(facility)


func _on_facility_unregistered(instance_id: StringName, _region_id: StringName) -> void:
	cancel_automatic_request(instance_id)
	if is_instance_valid(_world_tree_facility) and _world_tree_facility.instance_id == instance_id:
		_clear_world_tree_binding()


func _on_world_tree_level_changed(_previous_level: int, _current_level: int) -> void:
	_clamp_reserve_to_capacity()
	_refresh_network_state()


func _on_central_water_changed(item_id: int, _previous_amount: int, _current_amount: int) -> void:
	if item_id == WATER_ITEM_ID:
		_schedule_supply_changed()


func _on_load_completed() -> void:
	_refresh_registered_world_tree()
	_refresh_network_state(true)
	_schedule_dispatch()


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
	_clamp_reserve_to_capacity()
	_refresh_network_state(true)


func _clear_world_tree_binding() -> void:
	_disconnect_world_tree_signals()
	_world_tree_facility = null
	_world_tree_ctrl = null
	_central_water = null
	var changed := _network_enabled
	_network_enabled = false
	_clear_requests()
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
	if not _network_enabled:
		_clear_requests()
	if changed:
		network_state_changed.emit(_network_enabled)
	if changed or force_supply_refresh:
		_schedule_supply_changed()
	if _network_enabled:
		_schedule_dispatch()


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


func _build_supply_diagnostics(
	required_amount: int,
	local_container: ItemContainerComp,
	consumer_context: Dictionary
) -> Dictionary:
	var local_available := local_container.get_amount(WATER_ITEM_ID) if is_instance_valid(local_container) else 0
	var local_amount := mini(local_available, required_amount)
	return {
		"required_amount": required_amount,
		"local_amount": local_amount,
		"central_amount": 0,
		"central_required": required_amount - local_amount,
		"central_available": get_central_water_amount() if _network_enabled else 0,
		"network_enabled": _network_enabled,
		"network_shortage": false,
		"consumer_context": consumer_context.duplicate(true),
	}


func _schedule_supply_changed() -> void:
	if _supply_change_scheduled or not is_inside_tree():
		return
	_supply_change_scheduled = true
	_emit_supply_changed.call_deferred()


func _emit_supply_changed() -> void:
	_supply_change_scheduled = false
	if not is_inside_tree():
		return
	supply_changed.emit()
	requests_changed.emit()
	_schedule_dispatch()


func _schedule_dispatch() -> void:
	if _dispatch_scheduled or not is_inside_tree():
		return
	_dispatch_scheduled = true
	_dispatch_requests.call_deferred()


func _dispatch_requests() -> void:
	_dispatch_scheduled = false
	if _dispatching or not _network_enabled or not is_instance_valid(_central_water):
		return
	_dispatching = true
	while true:
		var request := _select_next_request()
		if request.is_empty():
			break
		var required_amount := int(request["required_central_amount"])
		if required_amount > get_automatic_available_amount():
			break
		var consumer_id := StringName(request["consumer_id"])
		var generation := int(request["generation"])
		_active_grant_consumer_id = consumer_id
		_active_grant_generation = generation
		_active_grant_amount = required_amount
		var raw_result: Variant = (request["commit_callback"] as Callable).call(generation)
		_clear_active_grant()
		if not raw_result is SystemResult:
			_cancel_invalid_callback(consumer_id, generation, "自动供水 callback 未返回 SystemResult。")
			break
		var result := raw_result as SystemResult
		if not result.succeeded:
			if not bool(result.changes.get("network_shortage", false)):
				_remove_request_if_current(consumer_id, generation)
			break
		var central_consumed := int(result.changes.get("central_consumed", 0))
		if central_consumed <= 0 or central_consumed > required_amount:
			_cancel_invalid_callback(consumer_id, generation, "自动供水 callback 返回了非法中央消耗量。")
			break
		if not _remove_request_if_current(consumer_id, generation):
			break
		_set_last_granted_consumer(int(request["priority"]), consumer_id)
		requests_changed.emit()
	_dispatching = false


func _select_next_request() -> Dictionary:
	var priority := RequestPriority.ONCE_ORDER
	if not _has_priority_requests(priority):
		priority = RequestPriority.BACKGROUND
	if not _has_priority_requests(priority):
		return {}
	var cursor := (
		last_granted_once_consumer_id
		if priority == RequestPriority.ONCE_ORDER
		else last_granted_background_consumer_id
	)
	var ids: Array[StringName] = []
	for consumer_id: StringName in _requests:
		if int((_requests[consumer_id] as Dictionary)["priority"]) == priority:
			ids.append(consumer_id)
	ids.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	for consumer_id: StringName in ids:
		if String(consumer_id) > String(cursor):
			return _requests[consumer_id]
	return _requests[ids[0]]


func _has_priority_requests(priority: RequestPriority) -> bool:
	for request: Dictionary in _requests.values():
		if int(request["priority"]) == priority:
			return true
	return false


func _set_last_granted_consumer(priority: RequestPriority, consumer_id: StringName) -> void:
	if priority == RequestPriority.ONCE_ORDER:
		last_granted_once_consumer_id = consumer_id
	else:
		last_granted_background_consumer_id = consumer_id


func _remove_request_if_current(consumer_id: StringName, generation: int) -> bool:
	if not _requests.has(consumer_id):
		return false
	var request := _requests[consumer_id] as Dictionary
	if int(request["generation"]) != generation:
		return false
	_requests.erase(consumer_id)
	return true


func _cancel_invalid_callback(consumer_id: StringName, generation: int, message: String) -> void:
	GameLog.error(GameLog.FACILITY, message, {
		"consumer_id": String(consumer_id),
		"generation": generation,
	})
	assert(false, "WaterNetworkCtrl：自动供水 callback 违反合同。")
	_remove_request_if_current(consumer_id, generation)
	requests_changed.emit()


func _next_generation(consumer_id: StringName) -> int:
	var generation := int(_request_generations.get(consumer_id, 0)) + 1
	_request_generations[consumer_id] = generation
	return generation


func _clear_requests() -> void:
	if _requests.is_empty():
		return
	_requests.clear()
	requests_changed.emit()


func _clear_active_grant() -> void:
	_active_grant_consumer_id = &""
	_active_grant_generation = 0
	_active_grant_amount = 0


func _clamp_reserve_to_capacity() -> void:
	var clamped_value := mini(minimum_water_reserve, get_central_water_capacity())
	if clamped_value == minimum_water_reserve:
		return
	minimum_water_reserve = clamped_value
	reserve_changed.emit(minimum_water_reserve)


func _has_exact_keys(data: Dictionary, expected_keys: Array[String]) -> bool:
	if data.size() != expected_keys.size():
		return false
	for key: String in expected_keys:
		if not data.has(key):
			return false
	return true


func _is_nonnegative_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	return is_finite(float(value)) and float(value) == floorf(float(value)) and float(value) >= 0.0
