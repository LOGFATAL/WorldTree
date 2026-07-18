extends Node

# WT-079 区域资源 schema v3 往返、槽位归属、种群守恒和计数器校验专项测试。

const RESOURCE_POINT_TEST_FIXTURE = preload("res://tests/fixtures/resource_points/resource_point_test_fixture.gd")

var _fixture: RefCounted = RESOURCE_POINT_TEST_FIXTURE.new()


# 安装临时配置并执行资源快照预检与恢复测试。
# 形参：无。
func _ready() -> void:
	_fixture.install()
	if not _test_resource_save_round_trip():
		return
	_fixture.uninstall()
	print("[WorldTreeTest] WT-079 resource point save passed")
	get_tree().quit(0)


# 验证合法快照往返一致，并拒绝错误槽位、种群缺口和回退计数器。
# 形参：无。
func _test_resource_save_round_trip() -> bool:
	var source: Dictionary = _fixture.create_runtime()
	var source_ctrl := source["ctrl"] as RegionResourceCtrl
	if not _expect(source_ctrl.initialize_new_region(9127).succeeded, "源区域应该初始化成功。"):
		return false
	var source_result := source_ctrl.build_save_data()
	if not _expect(source_result.succeeded, "源区域应该构建资源快照。"):
		return false
	var source_data := source_result.changes["resources"] as Dictionary

	var target: Dictionary = _fixture.create_runtime()
	var target_ctrl := target["ctrl"] as RegionResourceCtrl
	if not _expect(not target_ctrl.is_initialized(), "读档候选不能提前首次生成。"):
		return false
	if not _expect(target_ctrl.prepare_restore(9127).succeeded, "读档候选应该先绑定 world_seed。"):
		return false
	if not _expect(target_ctrl.can_load_save_data(source_data).succeeded, "合法资源快照应该通过无副作用预检。"):
		return false
	if not _expect(target_ctrl.get_active_resource_count() == 0, "预检不能提前生成资源实例。"):
		return false
	if not _expect(target_ctrl.load_save_data(source_data).succeeded, "合法资源快照应该恢复成功。"):
		return false
	var restored_data := target_ctrl.build_save_data().changes["resources"] as Dictionary
	if not _expect(restored_data == source_data, "资源快照恢复后再次保存必须完全一致。"):
		return false

	var wrong_slot := source_data.duplicate(true)
	((wrong_slot["active_resources"] as Array)[0] as Dictionary)["slot_id"] = "foreign_fixed_slot"
	if not _expect(not source_ctrl.can_load_save_data(wrong_slot).succeeded, "资源不能恢复到不属于当前规则的槽位。"):
		return false

	var missing_population := source_data.duplicate(true)
	(missing_population["active_resources"] as Array).pop_back()
	if not _expect(not source_ctrl.can_load_save_data(missing_population).succeeded, "活动资源与 ticket 总数必须等于种群上限。"):
		return false

	var rollback_counter := source_data.duplicate(true)
	rollback_counter["next_resource_instance_index"] = 2
	if not _expect(not source_ctrl.can_load_save_data(rollback_counter).succeeded, "资源实例计数器不能低于已有历史编号。"):
		return false

	var reserved_data := source_data["active_resources"] as Array
	var resource := source_ctrl.get_resource(StringName((reserved_data[0] as Dictionary)["instance_id"]))
	var collector := Node.new()
	add_child(collector)
	if not _expect(resource.try_reserve_harvest(collector).succeeded, "保存阻断测试应该建立活动预留。"):
		return false
	if not _expect(not source_ctrl.build_save_data().succeeded, "存在活动采集预留时必须拒绝保存。"):
		return false
	resource.cancel_harvest(collector)

	collector.free()
	(source["region"] as RegionCtrl).free()
	(target["region"] as RegionCtrl).free()
	return true


# 验证测试条件，失败时恢复临时配置并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	_fixture.uninstall()
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
