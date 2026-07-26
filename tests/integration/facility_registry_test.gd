extends Node

# WT-091 设施注册表原子登记、生命周期、稳定查询和真实消费者专项测试。

const MAIN_SCENE: PackedScene = preload("res://scenes/app/main.tscn")

class TestRegion extends RegionCtrl:
	func _ready() -> void:
		pass


var _registry: FacilityRegistryCtrl = null
var _registered_count := 0
var _registered_callback_saw_complete := false
var _registered_reentry_blocked := false
var _unregistered_count := 0
var _unregistered_callback_saw_complete := false
var _checking_batch_unregistration := false


# 依次验证纯注册表合同和正式 Main 消费者接入。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在设施注册表测试前完成加载。"):
		return
	if not await _test_registry_contract():
		return
	if not await _test_main_integration():
		return
	print("[WorldTreeTest] WT-091 facility registry passed")
	get_tree().quit(0)


# 验证原子登记、唯一性、查询副本、生命周期信号和 reset。
# 形参：无。
func _test_registry_contract() -> bool:
	_registry = FacilityRegistryCtrl.new()
	add_child(_registry)
	_registry.facility_registered.connect(_on_facility_registered)
	_registry.facility_unregistered.connect(_on_facility_unregistered)

	var region := _build_region(&"region_alpha", [
		{"facility_id": 11002, "instance_id": &"facility_11002_0002", "level": 0},
		{"facility_id": 10000, "instance_id": &"facility_10000_0001", "level": 1},
		{"facility_id": 11002, "instance_id": &"facility_11002_0001", "level": 1},
	])
	var nested := _build_region(&"region_nested", [
		{"facility_id": 11001, "instance_id": &"facility_11001_0001", "level": 1},
	], false)
	region.add_child(nested)
	var static_source := StaticInteractionSourceComp.new()
	static_source.object_id = 100000
	static_source.instance_id = &"travel_point_test_0001"
	region.add_child(static_source)
	add_child(region)

	var registration := _registry.register_region(region)
	if not _expect(registration.succeeded, "合法区域应该完成设施批量登记。"):
		return false
	if not _expect(_registered_count == 3, "外层区域应该只登记自己的三个 FacilityComp。"):
		return false
	if not _expect(_registered_callback_saw_complete, "首个登记回调应该观察到整区最终状态。"):
		return false
	if not _expect(_registered_reentry_blocked, "登记回调中的注册表变更重入必须被拒绝。"):
		return false
	if not _expect(_registry.get_facilities_by_region(&"region_nested").is_empty(), "外层登记不能跨入嵌套区域。"):
		return false
	if not _expect(_registry.get_facility(&"travel_point_test_0001") == null, "静态旅行来源不能误登记为设施。"):
		return false

	var storage_facilities := _registry.get_facilities_by_type(11002)
	if not _expect(storage_facilities.size() == 2, "同类型不同实例应该同时登记。"):
		return false
	if not _expect(
		storage_facilities[0].instance_id == &"facility_11002_0001"
		and storage_facilities[1].instance_id == &"facility_11002_0002",
		"同类型设施应该按 instance_id 稳定排序。"
	):
		return false
	storage_facilities.clear()
	if not _expect(_registry.get_facilities_by_type(11002).size() == 2, "调用方不能修改注册表内部列表。"):
		return false
	if not _expect(_registry.get_facility(&"facility_11002_0002").level == 0, "Lv0 设施仍应登记。"):
		return false
	if not _expect(
		_registry.get_facility_in_region(&"wrong_region", &"facility_10000_0001") == null,
		"区域不匹配的精确查询必须失败。"
	):
		return false
	var unique_world_tree := _registry.get_unique_facility_by_type(10000)
	if not _expect(unique_world_tree.succeeded, "恰好一个设施类型时唯一查询应该成功。"):
		return false
	if not _expect(not _registry.get_unique_facility_by_type(11002).succeeded, "多实例类型不能随便返回第一项。"):
		return false
	if not _expect(not _registry.get_unique_facility_by_type(11999).succeeded, "零实例类型应该明确失败。"):
		return false
	var impostor_region := TestRegion.new()
	impostor_region.region_id = region.region_id
	add_child(impostor_region)
	var impostor_root := _append_facility(impostor_region, 11003, &"facility_11003_0098", 1)
	var impostor_facility := impostor_root.get_node("FacilityComp") as FacilityComp
	if not _expect(
		not _registry.register_facility(impostor_region, impostor_facility).succeeded
		and not _registry.unregister_region(impostor_region).succeeded,
		"动态 API 必须验证同一个已登记 Region 实例，不能只比较 region_id。"
	):
		return false

	var same_region_duplicate := _build_region(&"region_duplicate", [
		{"facility_id": 11000, "instance_id": &"facility_duplicate_0001", "level": 1},
		{"facility_id": 11001, "instance_id": &"facility_duplicate_0001", "level": 1},
	])
	add_child(same_region_duplicate)
	if not _expect(
		not _registry.register_region(same_region_duplicate).succeeded
		and _registry.get_facilities_by_region(&"region_duplicate").is_empty(),
		"同区域重复实例 ID 应该整批失败且零残留。"
	):
		return false

	var cross_region_duplicate := _build_region(&"region_cross_duplicate", [
		{"facility_id": 11000, "instance_id": &"facility_10000_0001", "level": 1},
	])
	add_child(cross_region_duplicate)
	if not _expect(
		not _registry.register_region(cross_region_duplicate).succeeded
		and _registry.get_facilities_by_region(&"region_alpha").size() == 3,
		"跨区域重复实例 ID 应该拒绝新区域并保留旧区域。"
	):
		return false

	if not _expect(_registry.register_region(nested).succeeded, "嵌套区域应该能够独立登记自己的设施。"):
		return false
	var dynamic_root := _append_facility(region, 11003, &"facility_11003_0099", 0)
	var dynamic_facility := dynamic_root.get_node("FacilityComp") as FacilityComp
	if not _expect(_registry.register_facility(region, dynamic_facility).succeeded, "动态设施应该显式登记成功。"):
		return false
	dynamic_facility.set_level(1)
	if not _expect(_registry.get_facility(dynamic_facility.instance_id).level == 1, "等级变化不能使身份索引失效。"):
		return false
	dynamic_root.queue_free()
	await get_tree().process_frame
	if not _expect(_registry.get_facility(&"facility_11003_0099") == null, "设施退出树后应该自动注销。"):
		return false

	_checking_batch_unregistration = true
	_unregistered_count = 0
	var unregister_result := _registry.unregister_region(region)
	_checking_batch_unregistration = false
	if not _expect(unregister_result.succeeded, "整区域注销应该成功。"):
		return false
	if not _expect(_unregistered_count == 3, "整区域注销应该为三个稳定实例发布信号。"):
		return false
	if not _expect(_unregistered_callback_saw_complete, "首个注销回调应该看到整区设施全部不可查。"):
		return false
	if not _expect(not _registry.unregister_region(region).succeeded, "重复区域注销不能重复发布信号。"):
		return false
	if not _expect(_registry.get_facilities_by_region(&"region_nested").size() == 1, "外层注销不能移除嵌套区域。"):
		return false

	var unregister_count_before_reset := _unregistered_count
	if not _expect(_registry.register_region(region).succeeded, "已注销但仍有效的区域应该可以重新登记。"):
		return false
	if not _expect(_registry.reset_session_state().succeeded, "会话 reset 应该清空全部注册表状态。"):
		return false
	if not _expect(
		_registry.get_facilities_by_region(&"region_alpha").is_empty()
		and _registry.get_facilities_by_region(&"region_nested").is_empty(),
		"会话 reset 后所有区域设施都应该不可查。"
	):
		return false
	if not _expect(_unregistered_count == unregister_count_before_reset, "会话 reset 不应该逐项发布注销信号。"):
		return false

	region.queue_free()
	impostor_region.queue_free()
	same_region_duplicate.queue_free()
	cross_region_duplicate.queue_free()
	_registry.queue_free()
	_registry = null
	await get_tree().process_frame
	return true


# 验证 Main 唯一装配、inactive 查询和制作/搬运候选迁移。
# 形参：无。
func _test_main_integration() -> bool:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame

	var registry := main.get_node("ServicesRoot/FacilityRegistryCtrl") as FacilityRegistryCtrl
	var region_host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	if not _expect(is_instance_valid(registry) and region_host.facility_registry_ctrl == registry, "Main 应装配唯一注册表。"):
		return false
	if not _expect(registry.get_unique_facility_by_type(10000).succeeded, "正式世界树应该能按唯一类型查询。"):
		return false
	if not _expect(registry.get_facilities_by_type(11003).size() == 1, "无 FacilitySaveComp 的任务布告栏应该登记。"):
		return false
	if not _expect(
		registry.get_facility(&"facility_10001_0001") != null
		and not region_host.get_registered_region(&"twigling_nest").is_region_active(),
		"inactive 巢庭区域的设施仍应该可查询。"
	):
		return false

	var pickup_candidates: Array[Dictionary] = task_ctrl.transfer_work_ctrl.get_endpoint_candidates(
		TwiglingTransferWorkCtrl.EndpointAccess.PICKUP
	)
	if not _expect(
		_has_endpoint(pickup_candidates, &"root_surface", &"facility_11002_0001", &"storage"),
		"搬运候选应该继续包含正式地表储物箱。"
	):
		return false
	var wrong_region_endpoint := {
		"region_id": "back_mountain",
		"facility_instance_id": "facility_11002_0001",
		"storage_key": "storage",
	}
	if not _expect(
		not task_ctrl.transfer_work_ctrl.resolve_endpoint(wrong_region_endpoint).succeeded,
		"搬运精确端点的区域不匹配时必须失败。"
	):
		return false

	var craft_facilities: Array[Dictionary] = task_ctrl.craft_work_ctrl.get_facility_candidates(1000)
	if not _expect(_has_craft_facility(craft_facilities, &"root_surface", &"facility_10000_0001"),
		"世界树特殊加工装配应该继续成为净水配方候选。"):
		return false
	if not _expect(SaveService.CURRENT_SCHEMA_VERSION == 11, "WT-091 不应该提升存档 schema。"):
		return false

	main.queue_free()
	await get_tree().process_frame
	return true


# 构造不执行正式 RegionCtrl ready 校验的测试区域。
# region_id：稳定区域 ID；facility_specs：设施身份和等级；attach：是否立即挂到测试树。
func _build_region(region_id: StringName, facility_specs: Array, attach: bool = false) -> TestRegion:
	var region := TestRegion.new()
	region.name = String(region_id)
	region.region_id = region_id
	for spec: Dictionary in facility_specs:
		_append_facility(region, int(spec["facility_id"]), spec["instance_id"], int(spec["level"]))
	if attach:
		add_child(region)
	return region


# 向测试区域增加一个最小设施组合根。
# region/facility_id/instance_id/level：设施直属区域和身份状态。
func _append_facility(region: RegionCtrl, facility_id: int, instance_id: StringName, level: int) -> Node2D:
	var root := Node2D.new()
	root.name = "Facility_%s" % instance_id
	var facility := FacilityComp.new()
	facility.name = "FacilityComp"
	facility.facility_id = facility_id
	facility.instance_id = instance_id
	facility.level = level
	root.add_child(facility)
	region.add_child(root)
	return root


# 判断候选列表是否包含指定稳定搬运端点。
# candidates/region_id/instance_id/storage_key：候选集合和目标身份。
func _has_endpoint(
	candidates: Array[Dictionary],
	region_id: StringName,
	instance_id: StringName,
	storage_key: StringName
) -> bool:
	for candidate: Dictionary in candidates:
		var endpoint := candidate.get("endpoint", {}) as Dictionary
		if StringName(endpoint.get("region_id", "")) != region_id:
			continue
		if StringName(endpoint.get("facility_instance_id", "")) != instance_id:
			continue
		if StringName(endpoint.get("storage_key", "")) == storage_key:
			return true
	return false


# 判断制作设施候选是否包含指定区域和实例。
# candidates/region_id/instance_id：候选集合和目标身份。
func _has_craft_facility(candidates: Array[Dictionary], region_id: StringName, instance_id: StringName) -> bool:
	for candidate: Dictionary in candidates:
		var facility := candidate.get("facility", {}) as Dictionary
		if StringName(facility.get("region_id", "")) == region_id \
			and StringName(facility.get("facility_instance_id", "")) == instance_id:
			return true
	return false


# 登记信号中验证整区最终可见和变更重入拒绝。
# facility：已登记设施；region_id：设施所属区域。
func _on_facility_registered(facility: FacilityComp, region_id: StringName) -> void:
	_registered_count += 1
	if _registered_count != 1:
		return
	_registered_callback_saw_complete = _registry.get_facilities_by_region(region_id).size() == 3
	_registered_reentry_blocked = not _registry.unregister_facility(facility).succeeded


# 批量注销信号中验证整区已经全部不可查。
# instance_id：已注销设施身份；region_id：原所属区域。
func _on_facility_unregistered(_instance_id: StringName, region_id: StringName) -> void:
	if not _checking_batch_unregistration:
		return
	_unregistered_count += 1
	if _unregistered_count == 1:
		_unregistered_callback_saw_complete = _registry.get_facilities_by_region(region_id).is_empty()


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
