extends Node

# WT-079 RegionResourceCtrl 初始化、确定性布局、耗尽刷新和区域激活专项测试。

const RESOURCE_POINT_TEST_FIXTURE = preload("res://tests/fixtures/resource_points/resource_point_test_fixture.gd")

var _fixture: RefCounted = RESOURCE_POINT_TEST_FIXTURE.new()


# 安装临时配置并执行区域资源完整生命周期测试。
# 形参：无。
func _ready() -> void:
	_fixture.install()
	if not _test_region_resource_lifecycle():
		return
	_fixture.uninstall()
	print("[WorldTreeTest] WT-079 region resource ctrl passed")
	get_tree().quit(0)


# 验证同一世界种子布局稳定、有限资源耗尽后生成 ticket，并在到期日恢复种群。
# 形参：无。
func _test_region_resource_lifecycle() -> bool:
	var first: Dictionary = _fixture.create_runtime()
	var first_ctrl := first["ctrl"] as RegionResourceCtrl
	if not _expect(first_ctrl.validate_contract().succeeded, "合法测试区域应该通过静态合同验证。"):
		return false
	if not _expect(first_ctrl.initialize_new_region(7319).succeeded, "首次访问应该初始化完整资源种群。"):
		return false
	if not _expect(first_ctrl.get_active_resource_count() == 2, "population_cap=2 应该生成两个资源实例。"):
		return false
	var malformed_root := Node2D.new()
	var nested_owner := Node2D.new()
	var nested_blocker := NavigationBlockerComp.new()
	malformed_root.add_child(nested_owner)
	nested_owner.add_child(nested_blocker)
	var malformed_result := first_ctrl._can_place_resource_candidate(malformed_root, Vector2(160, 160))
	malformed_root.free()
	if not _expect(not malformed_result.succeeded, "资源点导航阻挡组件不是根节点直属子节点时必须拒绝生成。"):
		return false
	var initial_save := first_ctrl.build_save_data()
	if not _expect(initial_save.succeeded, "初始化后应该能够构建资源快照。"):
		return false
	var initial_data := initial_save.changes["resources"] as Dictionary

	var second: Dictionary = _fixture.create_runtime()
	var second_ctrl := second["ctrl"] as RegionResourceCtrl
	if not _expect(second_ctrl.initialize_new_region(7319).succeeded, "第二个同种子区域应该初始化成功。"):
		return false
	var second_data := second_ctrl.build_save_data().changes["resources"] as Dictionary
	if not _expect(initial_data["active_resources"] == second_data["active_resources"], "同一 world_seed 必须得到相同初始布局。"):
		return false

	var first_resource_data := (initial_data["active_resources"] as Array)[0] as Dictionary
	var resource := first_ctrl.get_resource(StringName(first_resource_data["instance_id"]))
	var collector := Node.new()
	add_child(collector)
	if not _expect(resource.try_reserve_harvest(collector).succeeded, "有限资源应该接受当前轮预留。"):
		return false
	if not _expect(resource.try_complete_harvest(collector, Callable(self, "_commit_output")).succeeded, "最后一轮应该原子完成。"):
		return false
	if not _expect(first_ctrl.get_active_resource_count() == 1, "耗尽资源必须立即退出活动索引。"):
		return false
	if not _expect(first_ctrl.get_pending_respawn_count() == 1, "可再生资源耗尽后必须创建一个刷新记录。"):
		return false

	var depleted_save := first_ctrl.build_save_data().changes["resources"] as Dictionary
	var ticket := (depleted_save["pending_respawns"] as Array)[0] as Dictionary
	var due_day := int(ticket["depleted_day"]) + int(ticket["rolled_respawn_days"])
	first_ctrl._on_day_changed(due_day)
	if not _expect(first_ctrl.get_active_resource_count() == 2, "刷新到期后应该恢复完整种群。"):
		return false
	if not _expect(first_ctrl.get_pending_respawn_count() == 0, "刷新成功后必须删除对应 ticket。"):
		return false
	if not _expect(first_ctrl.get_resource(&"resource_test_resource_region_0003") != null, "刷新实例 ID 必须单调递增。"):
		return false

	first_ctrl.set_region_active(false)
	var refreshed_save := first_ctrl.build_save_data().changes["resources"] as Dictionary
	for resource_data: Dictionary in refreshed_save["active_resources"]:
		var active_resource := first_ctrl.get_resource(StringName(resource_data["instance_id"]))
		if not _expect(not active_resource.get_parent().visible, "非活动区域资源必须隐藏。"):
			return false
	first_ctrl.set_region_active(true)

	collector.free()
	(first["region"] as RegionCtrl).free()
	(second["region"] as RegionCtrl).free()
	return true


# 返回有限资源测试使用的同步成功产物提交结果。
# 形参：无。
func _commit_output() -> SystemResult:
	return SystemResult.success("测试产物已提交。")


# 验证测试条件，失败时恢复临时配置并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	_fixture.uninstall()
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
