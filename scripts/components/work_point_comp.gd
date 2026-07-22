extends Node2D
class_name WorkPointComp

# 通用空间操作点：运行时生成访问槽、等待点、软票据和硬占用。

signal queue_changed
signal access_changed(owner_id: StringName)

@export var access_capacity: int = 1
@export var waiting_capacity: int = 1
@export var slot_spacing: float = 32.0
@export var waiting_distance: float = 32.0

var _access_markers: Array[Marker2D] = []
var _waiting_markers: Array[Marker2D] = []
var _tickets: Dictionary[StringName, Dictionary] = {}
var _access_owners: Dictionary[int, StringName] = {}
var _next_ticket_index: int = 1


func _ready() -> void:
	assert(_validate_parameters().succeeded, "WorkPointComp：参数无效。")
	_rebuild_markers()


# WorkPoint 自身退出时释放全部 owner 约束和临时票据。
# 形参：无。
func _exit_tree() -> void:
	for owner_id: StringName in get_ticket_owner_ids():
		release(owner_id)


# 无副作用检查当前 WorkPoint 的参数和运行时锚点是否有效。
# navigation：可选区域导航控制器；传入时同时验证锚点可走性。
func validate_layout(navigation: Node = null) -> SystemResult:
	var parameters := _validate_parameters()
	if not parameters.succeeded:
		return parameters
	if _access_markers.size() != access_capacity or _waiting_markers.size() != waiting_capacity:
		return SystemResult.failure("WorkPoint 运行时锚点数量与容量不一致。")
	var occupied_cells: Dictionary = {}
	for marker: Marker2D in _access_markers + _waiting_markers:
		if not is_instance_valid(marker) or not _is_finite_vector(marker.global_position):
			return SystemResult.failure("WorkPoint 运行时锚点位置无效。")
		if navigation != null:
			if not navigation.has_method("is_world_position_walkable"):
				return SystemResult.failure("WorkPoint 缺少区域导航验证接口。")
			if not bool(navigation.call("is_world_position_walkable", marker.global_position)):
				return SystemResult.failure("WorkPoint 运行时锚点不在可走网格。")
			if navigation.has_method("world_to_cell"):
				var cell: Vector2i = navigation.call("world_to_cell", marker.global_position)
				if occupied_cells.has(cell):
					return SystemResult.failure("同一 WorkPoint 的运行时锚点发生重叠。")
				occupied_cells[cell] = true
	return SystemResult.success("WorkPoint 布局有效。", {"cells": occupied_cells})


# 无副作用检查一个 owner 能否取得软排队票。
# owner_id：订单、未来制作任务或 NPC 行为使用的稳定运行时 ID。
func can_enqueue(owner_id: StringName) -> SystemResult:
	if owner_id.is_empty():
		return SystemResult.failure("WorkPoint owner_id 不能为空。")
	if _tickets.has(owner_id):
		return SystemResult.success("WorkPoint 已经持有该 owner 的软票据。")
	if _tickets.size() >= access_capacity + waiting_capacity:
		return SystemResult.failure("WorkPoint 软队列已满。")
	return SystemResult.success("WorkPoint 可以加入软队列。")


# 提交一个软排队票；重复提交是幂等成功。
# owner_id：稳定运行时所有者 ID。
func try_enqueue(owner_id: StringName) -> SystemResult:
	var validation := can_enqueue(owner_id)
	if not validation.succeeded or _tickets.has(owner_id):
		return validation
	var soft_index := _find_available_soft_index()
	if soft_index < 0:
		return SystemResult.failure("WorkPoint 没有可分配的软接近点。")
	_tickets[owner_id] = {
		"sequence": _next_ticket_index,
		"soft_index": soft_index,
		"arrived": false,
		"access_slot": -1,
		"owner": null,
		"exit_callback": Callable(),
	}
	_next_ticket_index += 1
	queue_changed.emit()
	return SystemResult.success("WorkPoint 软票据已经提交。")


# 标记 owner 已经到达等待区域；未持票时返回失败。
# owner_id：稳定运行时所有者 ID。
func mark_arrived(owner_id: StringName) -> SystemResult:
	if not _tickets.has(owner_id):
		return SystemResult.failure("WorkPoint 不存在该 owner 的软票据。")
	var ticket := _tickets[owner_id] as Dictionary
	ticket["arrived"] = true
	return SystemResult.success("WorkPoint 已登记 owner 到场。")


# 返回 owner 是否已经拥有硬 AccessSlot。
# owner_id：稳定运行时所有者 ID。
func has_access(owner_id: StringName) -> bool:
	return _tickets.has(owner_id) and int((_tickets[owner_id] as Dictionary)["access_slot"]) >= 0


# 在 owner 到场后申请硬 AccessSlot，并绑定位置约束。
# owner：支持 add/remove_position_constraint 的运行时角色节点。
func try_acquire_access(owner_id: StringName, owner: Node) -> SystemResult:
	if not _tickets.has(owner_id):
		return SystemResult.failure("WorkPoint 不存在该 owner 的软票据。")
	if has_access(owner_id):
		return SystemResult.success("WorkPoint 已经持有硬占用。")
	if not is_instance_valid(owner) or not owner.has_method("add_position_constraint"):
		return SystemResult.failure("WorkPoint owner 缺少位置约束接口。")
	var ticket := _tickets[owner_id] as Dictionary
	if not bool(ticket["arrived"]):
		return SystemResult.failure("WorkPoint owner 尚未到达等待区域。")
	var slot := _find_available_access_slot()
	if slot < 0 or not _is_first_waiting_ticket(owner_id):
		return SystemResult.failure("WorkPoint 当前没有轮到该 owner 的 AccessSlot。")
	var constraint_id := _get_constraint_id(owner_id)
	if not bool(owner.call("add_position_constraint", constraint_id)):
		return SystemResult.failure("WorkPoint owner 拒绝位置约束。")
	ticket["access_slot"] = slot
	ticket["owner"] = owner
	var callback := _on_owner_tree_exiting.bind(owner_id)
	ticket["exit_callback"] = callback
	owner.tree_exiting.connect(callback, CONNECT_ONE_SHOT)
	_access_owners[slot] = owner_id
	access_changed.emit(owner_id)
	return SystemResult.success("WorkPoint 硬占用已经提交。", {"slot": slot})


# 释放硬 AccessSlot 但保留软票据。
# owner_id：稳定运行时所有者 ID。
func release_access(owner_id: StringName) -> void:
	if not _tickets.has(owner_id):
		return
	var ticket := _tickets[owner_id] as Dictionary
	var slot := int(ticket["access_slot"])
	if slot < 0:
		return
	var owner := ticket["owner"] as Node
	if is_instance_valid(owner) and owner.has_method("remove_position_constraint"):
		owner.call("remove_position_constraint", _get_constraint_id(owner_id))
	_disconnect_owner_exit(owner, ticket["exit_callback"] as Callable)
	_access_owners.erase(slot)
	ticket["access_slot"] = -1
	ticket["owner"] = null
	ticket["exit_callback"] = Callable()
	ticket["arrived"] = false
	access_changed.emit(owner_id)


# 释放 owner 的硬占用和软票据；重复释放安全成功。
# owner_id：稳定运行时所有者 ID。
func release(owner_id: StringName) -> void:
	if not _tickets.has(owner_id):
		return
	release_access(owner_id)
	_tickets.erase(owner_id)
	queue_changed.emit()


# 返回 owner 当前应前往的访问槽或等待点。
# owner_id：稳定运行时所有者 ID。
func get_navigation_target(owner_id: StringName) -> Marker2D:
	if not _tickets.has(owner_id):
		return null
	if has_access(owner_id):
		var slot := int((_tickets[owner_id] as Dictionary)["access_slot"])
		return _access_markers[slot] if slot >= 0 and slot < _access_markers.size() else null
	var queue_index := int((_tickets[owner_id] as Dictionary)["soft_index"])
	if queue_index >= 0 and queue_index < _access_markers.size():
		return _access_markers[queue_index]
	var waiting_index := queue_index - _access_markers.size()
	return _waiting_markers[waiting_index] if waiting_index >= 0 and waiting_index < _waiting_markers.size() else null


# 返回尚未持票时用于路径预检的第一个稳定接近点。
# 形参：无。
func get_entry_target() -> Marker2D:
	return _access_markers[0] if not _access_markers.is_empty() else null


# 返回当前所有软票据的稳定顺序。
# 形参：无。
func get_ticket_owner_ids() -> Array[StringName]:
	var owners: Array[StringName] = []
	for owner_id: StringName in _tickets:
		owners.append(owner_id)
	owners.sort_custom(func(left: StringName, right: StringName) -> bool:
		return int((_tickets[left] as Dictionary)["sequence"]) < int((_tickets[right] as Dictionary)["sequence"])
	)
	return owners


# 返回 owner 是否已经进入等待区域。
# owner_id：稳定运行时所有者 ID。
func has_arrived(owner_id: StringName) -> bool:
	return _tickets.has(owner_id) and bool((_tickets[owner_id] as Dictionary)["arrived"])


func _validate_parameters() -> SystemResult:
	if access_capacity <= 0 or waiting_capacity < 0:
		return SystemResult.failure("WorkPoint 容量必须有效。")
	if not is_finite(slot_spacing) or slot_spacing <= 0.0:
		return SystemResult.failure("WorkPoint slot_spacing 必须大于零。")
	if waiting_capacity > 0 and (not is_finite(waiting_distance) or waiting_distance <= 0.0):
		return SystemResult.failure("WorkPoint waiting_distance 必须大于零。")
	return SystemResult.success()


func _rebuild_markers() -> void:
	for child: Node in get_children():
		if child.get_meta("work_point_generated", false):
			child.free()
	_access_markers.clear()
	_waiting_markers.clear()
	for index: int in range(access_capacity):
		var marker := Marker2D.new()
		marker.name = "AccessSlot%02d" % (index + 1)
		marker.position = _get_spaced_position(index, access_capacity, 0.0)
		marker.set_meta("work_point_generated", true)
		add_child(marker)
		_access_markers.append(marker)
	for index: int in range(waiting_capacity):
		var marker := Marker2D.new()
		marker.name = "WaitingPoint%02d" % (index + 1)
		marker.position = _get_spaced_position(index, waiting_capacity, waiting_distance)
		marker.set_meta("work_point_generated", true)
		add_child(marker)
		_waiting_markers.append(marker)


func _get_spaced_position(index: int, count: int, y: float) -> Vector2:
	var center := (float(count) - 1.0) * 0.5
	return Vector2((float(index) - center) * slot_spacing, y)


func _find_available_access_slot() -> int:
	for index: int in range(access_capacity):
		if not _access_owners.has(index):
			return index
	return -1


func _find_available_soft_index() -> int:
	var used: Dictionary[int, bool] = {}
	for ticket: Dictionary in _tickets.values():
		used[int(ticket["soft_index"])] = true
	for index: int in range(access_capacity + waiting_capacity):
		if not used.has(index):
			return index
	return -1


func _is_first_waiting_ticket(owner_id: StringName) -> bool:
	var sequence := int((_tickets[owner_id] as Dictionary)["sequence"])
	for other_id: StringName in _tickets:
		if other_id == owner_id:
			continue
		var other := _tickets[other_id] as Dictionary
		if int(other["access_slot"]) < 0 and int(other["sequence"]) < sequence:
			return false
	return true


func _on_owner_tree_exiting(owner_id: StringName) -> void:
	release(owner_id)


func _disconnect_owner_exit(owner: Node, callback: Callable) -> void:
	if is_instance_valid(owner) and callback.is_valid() and owner.tree_exiting.is_connected(callback):
		owner.tree_exiting.disconnect(callback)


func _get_constraint_id(owner_id: StringName) -> StringName:
	return StringName("work_point:%s:%s" % [get_instance_id(), String(owner_id)])


func _is_finite_vector(value: Vector2) -> bool:
	return is_finite(value.x) and is_finite(value.y)
