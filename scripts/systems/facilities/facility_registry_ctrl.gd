extends Node
class_name FacilityRegistryCtrl

# 当前会话的设施身份索引；不拥有设施节点、状态或存档。

signal facility_registered(facility: FacilityComp, region_id: StringName)
signal facility_unregistered(instance_id: StringName, region_id: StringName)

var _facilities_by_instance_id: Dictionary[StringName, FacilityComp] = {}
var _region_ids_by_instance_id: Dictionary[StringName, StringName] = {}
var _facility_ids_by_instance_id: Dictionary[StringName, int] = {}
var _instance_ids_by_type: Dictionary[int, Array] = {}
var _instance_ids_by_region: Dictionary[StringName, Array] = {}
var _regions_by_id: Dictionary[StringName, RegionCtrl] = {}
var _region_lifecycle_callbacks: Dictionary[StringName, Callable] = {}
var _lifecycle_callbacks: Dictionary[StringName, Callable] = {}
var _pending_region_exits: Dictionary[StringName, bool] = {}
var _pending_tree_exits: Dictionary[StringName, bool] = {}
var _committing := false


# 原子登记区域子树中的全部 FacilityComp。
# region：已经完成基础场景验证、尚未进入 RegionHost 缓存的区域。
func register_region(region: RegionCtrl) -> SystemResult:
	if _committing:
		return _mutation_blocked("登记区域")
	if not is_instance_valid(region) or region.region_id.is_empty():
		return SystemResult.failure("设施注册区域身份无效。")
	if _instance_ids_by_region.has(region.region_id):
		return SystemResult.failure("设施注册区域已经登记。")

	var facilities := _collect_region_facilities(region)
	var validation := _validate_facilities(region, facilities)
	if not validation.succeeded:
		return validation

	_committing = true
	_instance_ids_by_region[region.region_id] = []
	_regions_by_id[region.region_id] = region
	for facility: FacilityComp in facilities:
		_write_facility_indexes(region.region_id, facility)
		if not _connect_lifecycle(facility):
			_rollback_region_registration(region.region_id)
			_finish_commit()
			return _technical_failure("设施生命周期监听建立失败。", region.region_id, facility)
	if not _connect_region_lifecycle(region):
		_rollback_region_registration(region.region_id)
		_finish_commit()
		return SystemResult.failure("区域生命周期监听建立失败。")

	if not _report_internal_error("登记区域"):
		_rollback_region_registration(region.region_id)
		_finish_commit()
		return SystemResult.failure("设施注册表内部状态无效。")
	for facility: FacilityComp in facilities:
		facility_registered.emit(facility, region.region_id)
	_finish_commit()
	return SystemResult.success("区域设施已经登记。", {"facility_count": facilities.size()})


# 显式登记已经属于已登记区域的单个动态设施。
# region：设施直属区域；facility：已经完成装配的设施身份组件。
func register_facility(region: RegionCtrl, facility: FacilityComp) -> SystemResult:
	if _committing:
		return _mutation_blocked("登记设施")
	if not is_instance_valid(region) or _regions_by_id.get(region.region_id) != region:
		return SystemResult.failure("动态设施所属区域尚未登记。")
	var facilities: Array[FacilityComp] = [facility]
	var validation := _validate_facilities(region, facilities)
	if not validation.succeeded:
		return validation

	_committing = true
	_write_facility_indexes(region.region_id, facility)
	if not _connect_lifecycle(facility):
		_remove_facility_indexes(facility.instance_id)
		_finish_commit()
		return _technical_failure("设施生命周期监听建立失败。", region.region_id, facility)
	if not _report_internal_error("登记设施"):
		_disconnect_lifecycle(facility.instance_id)
		_remove_facility_indexes(facility.instance_id)
		_finish_commit()
		return SystemResult.failure("设施注册表内部状态无效。")
	facility_registered.emit(facility, region.region_id)
	_finish_commit()
	return SystemResult.success("设施已经登记。", {"facility": facility})


# 显式注销单个设施；重复注销返回可处理失败且不重复发信号。
# facility：当前仍由领域所有者持有的设施身份组件。
func unregister_facility(facility: FacilityComp) -> SystemResult:
	if _committing:
		return _mutation_blocked("注销设施")
	if not is_instance_valid(facility):
		return SystemResult.failure("待注销设施无效。")
	var instance_id := _find_registered_instance_id(facility)
	if instance_id.is_empty():
		return SystemResult.failure("设施尚未登记。")
	_unregister_instance_id(instance_id)
	return SystemResult.success("设施已经注销。")


# 原子注销一个区域的全部设施；inactive 区域不调用此接口。
# region：准备由 RegionHost 卸载的已登记区域。
func unregister_region(region: RegionCtrl) -> SystemResult:
	if _committing:
		return _mutation_blocked("注销区域")
	if not is_instance_valid(region) or _regions_by_id.get(region.region_id) != region:
		return SystemResult.failure("设施注册区域尚未登记。")

	var facility_count := (_instance_ids_by_region[region.region_id] as Array).size()
	_unregister_region_id(region.region_id)
	return SystemResult.success("区域设施已经注销。", {"facility_count": facility_count})


# 一次清空当前会话全部索引和生命周期监听，不逐项发布信号。
# 形参：无。
func reset_session_state() -> SystemResult:
	if _committing:
		return _mutation_blocked("重置会话")
	_committing = true
	for instance_id: StringName in _lifecycle_callbacks.keys():
		_disconnect_lifecycle(instance_id)
	for region_id: StringName in _region_lifecycle_callbacks.keys():
		_disconnect_region_lifecycle(region_id)
	_facilities_by_instance_id.clear()
	_region_ids_by_instance_id.clear()
	_facility_ids_by_instance_id.clear()
	_instance_ids_by_type.clear()
	_instance_ids_by_region.clear()
	_regions_by_id.clear()
	_region_lifecycle_callbacks.clear()
	_pending_region_exits.clear()
	_pending_tree_exits.clear()
	_finish_commit()
	return SystemResult.success("设施注册表会话状态已经重置。")


# 按稳定实例 ID 返回原 FacilityComp；技术性失效引用会记录错误。
# instance_id：设施实例稳定 ID。
func get_facility(instance_id: StringName) -> FacilityComp:
	if not _facilities_by_instance_id.has(instance_id):
		return null
	var facility := _facilities_by_instance_id.get(instance_id) as FacilityComp
	if not is_instance_valid(facility):
		_log_invalid_reference(instance_id)
		return null
	if not _has_registered_identity(instance_id, facility):
		return null
	return facility


# 只有设施存在且登记区域一致时返回实例。
# region_id：目标区域稳定 ID；instance_id：设施实例稳定 ID。
func get_facility_in_region(region_id: StringName, instance_id: StringName) -> FacilityComp:
	if _region_ids_by_instance_id.get(instance_id, &"") != region_id:
		return null
	return get_facility(instance_id)


# 按 instance_id 文本升序返回指定类型的全部设施副本。
# facility_id：设施配置类型 ID。
func get_facilities_by_type(facility_id: int) -> Array[FacilityComp]:
	return _get_facilities_for_ids(_instance_ids_by_type.get(facility_id, []))


# 按 instance_id 文本升序返回指定区域的全部设施副本。
# region_id：区域稳定 ID。
func get_facilities_by_region(region_id: StringName) -> Array[FacilityComp]:
	return _get_facilities_for_ids(_instance_ids_by_region.get(region_id, []))


# 按 instance_id 文本升序返回当前会话全部有效设施副本。形参：无。
func get_all_facilities() -> Array[FacilityComp]:
	var instance_ids: Array = _facilities_by_instance_id.keys()
	instance_ids.sort_custom(Callable(self, "_string_name_precedes"))
	return _get_facilities_for_ids(instance_ids)


# 只在指定设施类型恰好存在一个有效实例时成功。
# facility_id：设施配置类型 ID。
func get_unique_facility_by_type(facility_id: int) -> SystemResult:
	var facilities := get_facilities_by_type(facility_id)
	if facilities.is_empty():
		return SystemResult.failure("目标设施尚未登记。")
	if facilities.size() != 1:
		return SystemResult.failure("目标设施类型不是唯一实例。")
	return SystemResult.success("唯一设施查询成功。", {"facility": facilities[0]})


# 返回设施当前登记的区域 ID；不存在或技术性失效时返回空值。
# instance_id：设施实例稳定 ID。
func get_region_id(instance_id: StringName) -> StringName:
	if get_facility(instance_id) == null:
		return &""
	return _region_ids_by_instance_id.get(instance_id, &"") as StringName


# 递归收集最近 RegionCtrl 为目标区域的 FacilityComp，不跨入嵌套区域。
# region：收集根区域。
func _collect_region_facilities(region: RegionCtrl) -> Array[FacilityComp]:
	var facilities: Array[FacilityComp] = []
	_collect_facilities(region, region, facilities)
	facilities.sort_custom(func(left: FacilityComp, right: FacilityComp) -> bool:
		return String(left.instance_id) < String(right.instance_id)
	)
	return facilities


# 执行结构化设施收集。
# node：当前节点；region：目标区域；facilities：收集结果。
func _collect_facilities(node: Node, region: RegionCtrl, facilities: Array[FacilityComp]) -> void:
	for child: Node in node.get_children():
		if child is RegionCtrl and child != region:
			continue
		if child is FacilityComp:
			facilities.append(child as FacilityComp)
		_collect_facilities(child, region, facilities)


# 完整预检一批设施身份和区域归属，不写入任何索引。
# region：目标区域；facilities：按稳定 ID 排序的设施列表。
func _validate_facilities(region: RegionCtrl, facilities: Array[FacilityComp]) -> SystemResult:
	var local_instance_ids: Dictionary[StringName, bool] = {}
	for facility: FacilityComp in facilities:
		if not is_instance_valid(facility) or not facility.is_valid_facility():
			return _technical_failure("区域包含无效 FacilityComp。", region.region_id, facility)
		if facility.get_interaction_object_kind() != GlobalConfig.ObjectKind.FACILITY:
			return _technical_failure("设施 ID 未映射到 FACILITY。", region.region_id, facility)
		if _get_nearest_region(facility) != region:
			return _technical_failure("FacilityComp 不直属目标区域。", region.region_id, facility)
		if facility.instance_id.is_empty():
			return _technical_failure("设施实例 ID 不能为空。", region.region_id, facility)
		if local_instance_ids.has(facility.instance_id):
			return _technical_failure("区域内部存在重复设施实例 ID。", region.region_id, facility)
		if _facilities_by_instance_id.has(facility.instance_id):
			return _technical_failure("设施实例 ID 已在其他区域登记。", region.region_id, facility)
		local_instance_ids[facility.instance_id] = true
	return SystemResult.success("设施登记预检通过。")


# 写入一个设施的全部身份索引；调用方已经持有提交锁并完成预检。
# region_id：稳定区域 ID；facility：待登记设施。
func _write_facility_indexes(region_id: StringName, facility: FacilityComp) -> void:
	var instance_id := facility.instance_id
	_facilities_by_instance_id[instance_id] = facility
	_region_ids_by_instance_id[instance_id] = region_id
	_facility_ids_by_instance_id[instance_id] = facility.facility_id

	var type_instance_ids: Array = _instance_ids_by_type.get(facility.facility_id, [])
	type_instance_ids.append(instance_id)
	type_instance_ids.sort_custom(Callable(self, "_string_name_precedes"))
	_instance_ids_by_type[facility.facility_id] = type_instance_ids

	var region_instance_ids: Array = _instance_ids_by_region[region_id]
	region_instance_ids.append(instance_id)
	region_instance_ids.sort_custom(Callable(self, "_string_name_precedes"))


# 从全部身份索引移除一个设施；调用方负责断开监听和发布信号。
# instance_id：登记时保存的稳定实例 ID。
func _remove_facility_indexes(instance_id: StringName) -> void:
	var facility_id := int(_facility_ids_by_instance_id.get(instance_id, 0))
	var region_id := _region_ids_by_instance_id.get(instance_id, &"") as StringName
	_facilities_by_instance_id.erase(instance_id)
	_region_ids_by_instance_id.erase(instance_id)
	_facility_ids_by_instance_id.erase(instance_id)
	_remove_id_from_index(_instance_ids_by_type, facility_id, instance_id, true)
	_remove_id_from_index(_instance_ids_by_region, region_id, instance_id, false)


# 从类型或区域索引移除实例 ID，并按要求删除空索引键。
# index/key/instance_id：目标索引项；erase_empty：空列表时是否删除键。
func _remove_id_from_index(index: Dictionary, key: Variant, instance_id: StringName, erase_empty: bool) -> void:
	if not index.has(key):
		return
	var instance_ids: Array = index[key]
	instance_ids.erase(instance_id)
	if erase_empty and instance_ids.is_empty():
		index.erase(key)


# 建立设施退出树监听并保存精确 Callable，便于批量清理。
# facility：已经写入身份索引的设施。
func _connect_lifecycle(facility: FacilityComp) -> bool:
	var callback := _on_facility_tree_exiting.bind(facility.instance_id)
	var error := facility.tree_exiting.connect(callback)
	if error != OK:
		return false
	_lifecycle_callbacks[facility.instance_id] = callback
	return true


# 建立区域退出树监听，使区域卸载先于设施子节点退出执行整区注销。
# region：已经写入区域索引的区域。
func _connect_region_lifecycle(region: RegionCtrl) -> bool:
	var callback := _on_region_tree_exiting.bind(region.region_id)
	var error := region.tree_exiting.connect(callback)
	if error != OK:
		return false
	_region_lifecycle_callbacks[region.region_id] = callback
	return true


# 断开一个区域的退出树监听；重复调用安全。
# region_id：已登记区域稳定 ID。
func _disconnect_region_lifecycle(region_id: StringName) -> void:
	var callback: Callable = _region_lifecycle_callbacks.get(region_id, Callable())
	var region := _regions_by_id.get(region_id) as RegionCtrl
	if is_instance_valid(region) and callback.is_valid() and region.tree_exiting.is_connected(callback):
		region.tree_exiting.disconnect(callback)
	_region_lifecycle_callbacks.erase(region_id)


# 断开一个设施的退出树监听；重复调用安全。
# instance_id：登记时保存的稳定实例 ID。
func _disconnect_lifecycle(instance_id: StringName) -> void:
	var callback: Callable = _lifecycle_callbacks.get(instance_id, Callable())
	var facility := _facilities_by_instance_id.get(instance_id) as FacilityComp
	if is_instance_valid(facility) and callback.is_valid() and facility.tree_exiting.is_connected(callback):
		facility.tree_exiting.disconnect(callback)
	_lifecycle_callbacks.erase(instance_id)


# 设施退出树时按登记身份清理全部索引；提交期间延后到当前提交结束。
# instance_id：登记时绑定的稳定实例 ID。
func _on_facility_tree_exiting(instance_id: StringName) -> void:
	if not _facilities_by_instance_id.has(instance_id):
		return
	if _committing:
		_pending_tree_exits[instance_id] = true
		return
	_unregister_instance_id(instance_id)


# 区域退出树时原子注销全部设施，避免子节点回调观察到半清理状态。
# region_id：登记时绑定的稳定区域 ID。
func _on_region_tree_exiting(region_id: StringName) -> void:
	if not _instance_ids_by_region.has(region_id):
		return
	if _committing:
		_pending_region_exits[region_id] = true
		return
	_unregister_region_id(region_id)


# 按登记身份同步注销单个设施，并在最终状态可见后发信号。
# instance_id：登记时保存的稳定实例 ID。
func _unregister_instance_id(instance_id: StringName) -> void:
	if not _facilities_by_instance_id.has(instance_id):
		return
	var region_id := _region_ids_by_instance_id.get(instance_id, &"") as StringName
	var facility := _facilities_by_instance_id.get(instance_id) as FacilityComp
	if is_instance_valid(facility):
		_has_registered_identity(instance_id, facility)
	_committing = true
	_disconnect_lifecycle(instance_id)
	_remove_facility_indexes(instance_id)
	_report_internal_error("注销设施")
	facility_unregistered.emit(instance_id, region_id)
	_finish_commit()


# 按稳定区域 ID 原子注销整区设施，并在最终状态可见后发布信号。
# region_id：登记时保存的稳定区域 ID。
func _unregister_region_id(region_id: StringName) -> void:
	if not _instance_ids_by_region.has(region_id):
		return
	var instance_ids: Array = _instance_ids_by_region[region_id].duplicate()
	_committing = true
	_disconnect_region_lifecycle(region_id)
	for instance_id: StringName in instance_ids:
		_disconnect_lifecycle(instance_id)
	for instance_id: StringName in instance_ids:
		_remove_facility_indexes(instance_id)
	_instance_ids_by_region.erase(region_id)
	_regions_by_id.erase(region_id)
	_report_internal_error("注销区域")
	for instance_id: StringName in instance_ids:
		facility_unregistered.emit(instance_id, region_id)
	_finish_commit()


# 撤销尚未发布信号的整区登记。
# region_id：本次登记区域 ID。
func _rollback_region_registration(region_id: StringName) -> void:
	var instance_ids: Array = _instance_ids_by_region.get(region_id, []).duplicate()
	_disconnect_region_lifecycle(region_id)
	for instance_id: StringName in instance_ids:
		_disconnect_lifecycle(instance_id)
		_remove_facility_indexes(instance_id)
	_instance_ids_by_region.erase(region_id)
	_regions_by_id.erase(region_id)


# 完成当前提交，并依次清理提交期间退出树的设施。
# 形参：无。
func _finish_commit() -> void:
	_committing = false
	if _pending_region_exits.is_empty() and _pending_tree_exits.is_empty():
		return
	var pending_region_ids: Array[StringName] = []
	for region_id: StringName in _pending_region_exits:
		pending_region_ids.append(region_id)
	_pending_region_exits.clear()
	pending_region_ids.sort_custom(Callable(self, "_string_name_precedes"))
	for region_id: StringName in pending_region_ids:
		if _instance_ids_by_region.has(region_id):
			_unregister_region_id(region_id)
	var pending_ids: Array[StringName] = []
	for instance_id: StringName in _pending_tree_exits:
		pending_ids.append(instance_id)
	_pending_tree_exits.clear()
	pending_ids.sort_custom(Callable(self, "_string_name_precedes"))
	for instance_id: StringName in pending_ids:
		if _facilities_by_instance_id.has(instance_id):
			_unregister_instance_id(instance_id)


# 返回列表索引对应的有效设施副本。
# instance_ids：内部稳定实例 ID 列表。
func _get_facilities_for_ids(instance_ids: Array) -> Array[FacilityComp]:
	var facilities: Array[FacilityComp] = []
	for instance_id: StringName in instance_ids:
		var facility := get_facility(instance_id)
		if is_instance_valid(facility):
			facilities.append(facility)
	return facilities


# 查找一个已登记 FacilityComp 的原始稳定实例 ID。
# facility：可能已经被错误改写身份的设施引用。
func _find_registered_instance_id(facility: FacilityComp) -> StringName:
	for instance_id: StringName in _facilities_by_instance_id:
		if _facilities_by_instance_id[instance_id] == facility:
			return instance_id
	return &""


# 验证登记期间不可变的设施类型、实例和区域身份。
# instance_id：登记实例 ID；facility：当前设施引用。
func _has_registered_identity(instance_id: StringName, facility: FacilityComp) -> bool:
	var expected_region_id := _region_ids_by_instance_id.get(instance_id, &"") as StringName
	var expected_facility_id := int(_facility_ids_by_instance_id.get(instance_id, 0))
	var current_region := _get_nearest_region(facility)
	var current_region_id := current_region.region_id if is_instance_valid(current_region) else &""
	if facility.instance_id == instance_id and facility.facility_id == expected_facility_id \
		and current_region_id == expected_region_id and _regions_by_id.get(expected_region_id) == current_region:
		return true
	GameLog.error(GameLog.FACILITY, "登记中的设施身份发生变化。", {
		"registered_instance_id": instance_id,
		"current_instance_id": facility.instance_id,
		"registered_facility_id": expected_facility_id,
		"current_facility_id": facility.facility_id,
		"registered_region_id": expected_region_id,
		"current_region_id": current_region_id,
	})
	return false


# 返回节点最近的 RegionCtrl 祖先。
# node：设施身份组件。
func _get_nearest_region(node: Node) -> RegionCtrl:
	var current := node.get_parent()
	while current != null:
		if current is RegionCtrl:
			return current as RegionCtrl
		current = current.get_parent()
	return null


# 验证四类公开索引和设施类型快照保持一致。
# 形参：无。
func _get_internal_error() -> String:
	if _facilities_by_instance_id.size() != _region_ids_by_instance_id.size() \
		or _facilities_by_instance_id.size() != _facility_ids_by_instance_id.size():
		return "设施主索引数量不一致。"
	if _instance_ids_by_region.size() != _regions_by_id.size():
		return "设施区域索引数量不一致。"
	for instance_id: StringName in _facilities_by_instance_id:
		var region_id := _region_ids_by_instance_id.get(instance_id, &"") as StringName
		var facility_id := int(_facility_ids_by_instance_id.get(instance_id, 0))
		if not _index_contains(_instance_ids_by_region, region_id, instance_id):
			return "设施缺少区域反向索引：%s。" % instance_id
		if not _index_contains(_instance_ids_by_type, facility_id, instance_id):
			return "设施缺少类型反向索引：%s。" % instance_id
	for region_id: StringName in _instance_ids_by_region:
		if not is_instance_valid(_regions_by_id.get(region_id)):
			return "设施注册区域引用无效：%s。" % region_id
		if not _is_stable_unique_list(_instance_ids_by_region[region_id]):
			return "区域设施索引没有稳定排序或存在重复：%s。" % region_id
	for facility_id: int in _instance_ids_by_type:
		if not _is_stable_unique_list(_instance_ids_by_type[facility_id]):
			return "设施类型索引没有稳定排序或存在重复：%d。" % facility_id
	return ""


# 报告内部索引错误；Release 同样返回失败而不静默继续。
# operation：当前提交操作名称。
func _report_internal_error(operation: String) -> bool:
	var error := _get_internal_error()
	if error.is_empty():
		return true
	GameLog.error(GameLog.FACILITY, error, {"operation": operation})
	assert(false, "FacilityRegistryCtrl：%s" % error)
	return false


# 判断反向索引是否包含稳定实例 ID。
# index/key/instance_id：目标索引项。
func _index_contains(index: Dictionary, key: Variant, instance_id: StringName) -> bool:
	return index.has(key) and (index[key] as Array).has(instance_id)


# 判断实例 ID 列表是否升序且没有重复。
# instance_ids：待验证列表。
func _is_stable_unique_list(instance_ids: Array) -> bool:
	var previous := ""
	var first := true
	for instance_id: StringName in instance_ids:
		var text := String(instance_id)
		if not first and text <= previous:
			return false
		first = false
		previous = text
	return true


# 构造提交期重入失败并记录技术上下文。
# operation：被拒绝的变更操作。
func _mutation_blocked(operation: String) -> SystemResult:
	GameLog.error(GameLog.FACILITY, "设施注册表提交期间拒绝重入变更。", {"operation": operation})
	return SystemResult.failure("设施注册表正在提交变更。")


# 记录并返回带稳定身份上下文的设施技术错误。
# message/region_id/facility：错误说明和相关身份。
func _technical_failure(message: String, region_id: StringName, facility: FacilityComp) -> SystemResult:
	var facility_id := facility.facility_id if is_instance_valid(facility) else 0
	var instance_id := facility.instance_id if is_instance_valid(facility) else &""
	GameLog.error(GameLog.FACILITY, message, {
		"region_id": region_id,
		"facility_id": facility_id,
		"instance_id": instance_id,
	})
	return SystemResult.failure(message)


# 记录索引中的设施引用意外失效。
# instance_id：失效索引键。
func _log_invalid_reference(instance_id: StringName) -> void:
	GameLog.error(GameLog.FACILITY, "设施注册表包含失效引用。", {
		"instance_id": instance_id,
		"region_id": _region_ids_by_instance_id.get(instance_id, &""),
		"facility_id": _facility_ids_by_instance_id.get(instance_id, 0),
	})


# StringName 文本升序比较器。
# left/right：待比较稳定 ID。
func _string_name_precedes(left: StringName, right: StringName) -> bool:
	return String(left) < String(right)
