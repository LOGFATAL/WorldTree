extends Node

# WT-084 采集需求、完整产物快照和订单严格存档专项测试。


func _ready() -> void:
	var endpoint := {"region_id": "root_surface", "facility_instance_id": "facility_11000_0001", "storage_key": "input"}
	var request := TwiglingHarvestRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, &"root_surface", 40000, 1000, endpoint, 20
	)
	if not _expect(request.validate_request(false).succeeded, "采集需求候选应该有效。"):
		return
	var outputs: Array[ItemStack] = [ItemStack.new(1000, 20)]
	var order := TwiglingHarvestOrder.new().setup(
		&"twigling_work_order_1", &"twigling_work_request_1", 1, request, outputs, 20
	)
	if not _expect(order.validate_invariants(false).succeeded, "PENDING 采集订单应该有效。"):
		return
	var restored := TwiglingHarvestOrder.from_save_data(order.get_save_data())
	if not _expect(restored.succeeded, "采集订单应该能够严格往返存档。"):
		return
	var restored_order := restored.changes["order"] as TwiglingHarvestOrder
	if not _expect(restored_order.output_snapshot[0].amount == 20, "订单应该保留完整产物快照。"):
		return
	order.phase = TwiglingHarvestOrder.Phase.TO_SOURCE
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.assigned_twigling_id = &"twigling_1"
	order.selected_resource_instance_id = &"resource_1"
	if not _expect(order.validate_invariants(false).succeeded, "TO_SOURCE 订单应该接受资源实例。"):
		return
	print("[WorldTreeTest] WT-084 harvest order passed")
	get_tree().quit(0)


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
