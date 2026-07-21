extends Node

# WT-079 ResourcePointComp 预留、提交失败、并发上限和无限资源专项测试。

const FINITE_POINT_ID: int = 40951
const OUTPUT_ITEM_ID: int = 1000

var _finite_info: GlobalConfig.ResourcePoint = null


# 安装内存测试配置并依次验证有限和无限资源事务。
# 形参：无。
func _ready() -> void:
	_install_finite_config()
	if not _test_finite_reservations_and_commit():
		return
	if not _test_infinite_resource_never_depletes():
		return
	_remove_finite_config()
	print("[WorldTreeTest] WT-079 resource point comp passed")
	get_tree().quit(0)


# 验证多个采集者的预留上限、提交失败保留预留，以及成功后才消费次数。
# 形参：无。
func _test_finite_reservations_and_commit() -> bool:
	var point := _create_point(FINITE_POINT_ID, &"resource_test_finite_0001")
	var collector_a := Node.new()
	var collector_b := Node.new()
	var collector_c := Node.new()
	add_child(collector_a)
	add_child(collector_b)
	add_child(collector_c)

	if not _expect(point.try_reserve_harvest(collector_a).succeeded, "第一个采集者应该成功预留。"):
		return false
	if not _expect(point.try_reserve_harvest(collector_b).succeeded, "第二个采集者应该成功预留。"):
		return false
	if not _expect(not point.try_reserve_harvest(collector_a).succeeded, "同一采集者不能重复预留。"):
		return false
	if not _expect(not point.try_reserve_harvest(collector_c).succeeded, "有限资源预留不能超过剩余次数。"):
		return false

	var failed := point.try_complete_harvest(collector_a, Callable(self, "_fail_output_commit"))
	if not _expect(not failed.succeeded and point.harvests_used == 0, "产物提交失败不能消费采集次数。"):
		return false
	if not _expect(point.has_reservation(collector_a), "产物提交失败必须保留当前轮预留供调用者取消。"):
		return false

	var completed := point.try_complete_harvest(collector_a, Callable(self, "_succeed_output_commit"))
	if not _expect(completed.succeeded and point.harvests_used == 1, "成功提交后应该消费一次采集次数。"):
		return false
	if not _expect(not point.has_reservation(collector_a) and point.has_reservation(collector_b), "提交只能消费对应采集者的预留。"):
		return false
	if not _expect(point.cancel_harvest(collector_b).succeeded, "取消应该释放第二个采集者的预留。"):
		return false
	if not _expect(point.try_reserve_harvest(collector_c).succeeded, "释放预留后其他采集者应该能够申请最后一次。"):
		return false

	collector_c.free()
	if not _expect(point.get_active_reservation_count() == 0, "采集者退出场景树时必须自动释放预留。"):
		return false
	point.free()
	collector_a.free()
	collector_b.free()
	return true


# 验证正式污水池配置可以连续完成且不会进入耗尽状态。
# 形参：无。
func _test_infinite_resource_never_depletes() -> bool:
	var point := _create_point(40000, &"resource_test_infinite_0001")
	var collector_a := Node.new()
	var collector_b := Node.new()
	add_child(collector_a)
	add_child(collector_b)
	if not _expect(point.try_reserve_harvest(collector_a).succeeded, "无限资源应该接受第一个预留。"):
		return false
	if not _expect(point.try_reserve_harvest(collector_b).succeeded, "无限资源应该接受并发预留。"):
		return false
	if not _expect(point.try_complete_harvest(collector_a, Callable(self, "_succeed_output_commit")).succeeded, "无限资源第一轮应该完成。"):
		return false
	if not _expect(point.try_complete_harvest(collector_b, Callable(self, "_succeed_output_commit")).succeeded, "无限资源第二轮应该完成。"):
		return false
	if not _expect(point.harvests_used == 2 and point.is_interaction_source_valid(), "无限资源完成多轮后仍应可交互。"):
		return false
	point.free()
	collector_a.free()
	collector_b.free()
	return true


# 创建不进入场景树的资源组件并赋予稳定测试身份。
# point_id：资源点配置 ID；instance_id：测试实例稳定 ID。
func _create_point(point_id: int, instance_id: StringName) -> ResourcePointComp:
	var point := ResourcePointComp.new()
	point.resource_point_id = point_id
	point.instance_id_mode = InteractionSourceComp.InstanceIdMode.MANUAL
	point.instance_id = instance_id
	return point


# 返回测试使用的成功产物提交结果。
# 形参：无。
func _succeed_output_commit() -> SystemResult:
	return SystemResult.success("测试产物已提交。", {"accepted": [ItemStack.new(OUTPUT_ITEM_ID, 1)]})


# 返回测试使用的失败产物提交结果。
# 形参：无。
func _fail_output_commit() -> SystemResult:
	return SystemResult.failure("测试产物提交失败。")


# 在 ResourcePoint 配置表中临时加入二次有限资源配置。
# 形参：无。
func _install_finite_config() -> void:
	_finite_info = GlobalConfig.ResourcePoint.new({
		"id": FINITE_POINT_ID,
		"display_name": "测试有限资源",
		"time_cost": 0.1,
		"max_harvests": 2,
		"outputs": [{"id": OUTPUT_ITEM_ID, "amount": 1}],
	})
	ConfigDb.resource_point._tables.TbPoint.get_data_map()[FINITE_POINT_ID] = _finite_info
	ConfigDb.resource_point._tables.TbPoint.get_data_list().append(_finite_info)


# 删除测试临时配置，避免污染后续集成测试。
# 形参：无。
func _remove_finite_config() -> void:
	ConfigDb.resource_point._tables.TbPoint.get_data_map().erase(FINITE_POINT_ID)
	ConfigDb.resource_point._tables.TbPoint.get_data_list().erase(_finite_info)


# 验证测试条件，失败时恢复配置并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	_remove_finite_config()
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
