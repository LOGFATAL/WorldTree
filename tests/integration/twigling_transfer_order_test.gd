extends Node

# WT-083 搬运订单状态、阶段、稳定端点和存档不变量专项测试。

# 场景就绪后验证合法订单往返和全部关键非法组合。
# 形参：无。
func _ready() -> void:
	var source := _build_endpoint("root_surface", "facility_11002_0001", "storage")
	var target := _build_endpoint("root_surface", "facility_11000_0001", "input")
	var order := TwiglingTransferOrder.new().setup(
		&"twigling_work_order_1", &"twigling_work_request_1", 1, source, target, 1000, 4
	)
	if not _expect(order.validate_invariants().succeeded, "合法 PENDING 订单应该通过不变量验证。"):
		return
	if not _expect(order.get_unfinished_commitment_amount() == 4, "PENDING 订单必须计入全部计划承诺。"):
		return
	if not _expect(not order.is_in_cleanup_phase(), "PENDING 订单不能处于结束清包阶段。"):
		return
	var round_trip := TwiglingTransferOrder.from_save_data(order.get_save_data())
	if not _expect(round_trip.succeeded, "合法 PENDING 订单应该完成存档往返。"):
		return
	var restored := round_trip.changes["order"] as TwiglingTransferOrder
	if not _expect(restored.get_save_data() == order.get_save_data(), "订单存档往返必须保持完全等价。"):
		return

	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.phase = TwiglingTransferOrder.Phase.TO_SOURCE
	order.assigned_twigling_id = &"twigling_0001"
	if not _expect(order.validate_invariants().succeeded, "合法 TO_SOURCE 订单应该通过验证。"):
		return
	order.cargo_amount = 1
	if not _expect(not order.validate_invariants().succeeded, "TO_SOURCE 订单不能已经保存 cargo。"):
		return
	order.phase = TwiglingTransferOrder.Phase.TO_TARGET
	if not _expect(order.validate_invariants().succeeded, "合法 TO_TARGET 订单应该通过验证。"):
		return
	order.status = TwiglingWorkOrder.Status.WAITING
	if not _expect(not order.validate_invariants().succeeded, "WAITING 订单必须保存等待原因。"):
		return
	order.wait_reason = TwiglingTransferOrder.WaitReason.TARGET_FULL
	if not _expect(order.validate_invariants().succeeded, "目标满的 WAITING 订单应该通过验证。"):
		return
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.phase = TwiglingTransferOrder.Phase.RETURN_TO_SOURCE
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	if not _expect(order.validate_invariants().succeeded, "退回来源的清包订单应该通过验证。"):
		return
	if not _expect(order.is_in_cleanup_phase(), "RETURN_TO_SOURCE 必须是搬运订单的结束清包阶段。"):
		return
	if not _expect(order.get_unfinished_commitment_amount() == 0, "结束清包不能继续占用目标承诺。"):
		return
	var cleanup_round_trip := TwiglingTransferOrder.from_save_data(order.get_save_data())
	if not _expect(cleanup_round_trip.succeeded, "结束清包订单必须完整往返存档。"):
		return

	var terminal_data := order.get_save_data()
	terminal_data["status"] = TwiglingWorkOrder.Status.COMPLETED
	terminal_data["phase"] = TwiglingTransferOrder.Phase.NONE
	terminal_data["assigned_twigling_id"] = ""
	terminal_data["cargo_amount"] = 0
	terminal_data["wait_reason"] = TwiglingTransferOrder.WaitReason.NONE
	if not _expect(not TwiglingTransferOrder.from_save_data(terminal_data).succeeded, "活动任务存档不能包含终态。"):
		return

	var same_endpoint := TwiglingTransferOrder.new().setup(
		&"twigling_work_order_2", &"twigling_work_request_2", 2, source, source, 1000, 1
	)
	if not _expect(not same_endpoint.validate_invariants().succeeded, "来源和目标相同的订单必须失败。"):
		return

	print("[WorldTreeTest] WT-040 twigling transfer order passed")
	get_tree().quit(0)


# 构造一份稳定设施存储端点。
# region_id/facility_id/storage_key：端点三个稳定字符串字段。
func _build_endpoint(region_id: String, facility_id: String, storage_key: String) -> Dictionary:
	return {"region_id": region_id, "facility_instance_id": facility_id, "storage_key": storage_key}


# 验证测试条件，失败时结束当前 Godot 进程。
# condition：必须满足的条件；message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
