extends Node


func _ready() -> void:
	if not _test_request_and_order_round_trip():
		return
	if not _test_finite_processing_owner():
		return
	print("[WorldTreeTest] WT-085 craft order passed")
	get_tree().quit(0)


func _test_request_and_order_round_trip() -> bool:
	var request := TwiglingCraftRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, 1001, 2, TwiglingCraftRequest.SelectorMode.SPECIFIC, 1000, 2
	)
	request.assign_identity(&"twigling_work_request_1", 1)
	var request_round_trip := TwiglingCraftRequest.from_save_data(request.get_save_data())
	if not _expect(request_round_trip.succeeded, "制作需求应该严格往返。"):
		return false
	var order := TwiglingCraftOrder.new().setup_from_request(&"twigling_work_order_1", request, 1, 2)
	order.status = TwiglingWorkOrder.Status.ACTIVE
	order.assigned_twigling_id = &"twigling_0001"
	order.phase = TwiglingCraftOrder.Phase.TO_FACILITY
	order.selected_final_recipe_id = 1000
	order.current_recipe_id = 1000
	order.current_step_item_id = 1001
	order.current_step_target_amount = 2
	order.current_batch_cycles_total = 2
	order.facility_selector = {
		"mode": TwiglingCraftRequest.SelectorMode.SPECIFIC,
		"region_id": "root_surface",
		"facility_instance_id": "facility_10000_0001",
	}
	order.destination_selector = {"mode": TwiglingCraftRequest.SelectorMode.AUTO}
	var order_round_trip := TwiglingCraftOrder.from_save_data(order.get_save_data())
	if not _expect(order_round_trip.succeeded, "制作订单应该严格往返。"):
		return false
	var invalid := order.get_save_data()
	invalid["status"] = TwiglingWorkOrder.Status.PENDING
	invalid["assigned_twigling_id"] = ""
	invalid["phase"] = TwiglingCraftOrder.Phase.PLANNING
	invalid["cargo_manifest"] = {"1000": 1}
	return _expect(not TwiglingCraftOrder.from_save_data(invalid).succeeded, "PENDING 制作订单不能保存 cargo。")


func _test_finite_processing_owner() -> bool:
	var fixture := _make_processing_fixture()
	var processing := fixture.processing as ProcessingComp
	var input := fixture.input as ItemContainerComp
	var output := fixture.output as ItemContainerComp
	input.try_add_item(1000, 2)
	var started := processing.try_start_craft_batch(1000, &"twigling_work_order_7", 2)
	if not _expect(started.succeeded, "制作 owner 应该启动两轮有限加工。"):
		return false
	if not _expect(not processing.try_start(1000).succeeded, "玩家不能抢占制作 owner。"):
		return false
	if not _expect(not processing.request_stop().succeeded, "玩家不能停止制作 owner。"):
		return false
	processing._process(processing.active_duration)
	if not _expect(processing.state == ProcessingComp.State.RUNNING, "第一轮后应该自动开始第二轮。"):
		return false
	processing._process(processing.active_duration)
	var finished := processing.state == ProcessingComp.State.AWAITING_RELEASE
	finished = finished and processing.get_craft_cycles_completed() == 2 and output.get_amount(1001) == 2
	if not _expect(finished, "两轮真实产出后应该等待订单收尾。"):
		return false
	var save_data := processing.get_save_data()
	if not _expect(save_data["control_owner_id"] == "twigling_work_order_7", "加工快照应该保存制作 owner。"):
		return false
	if not _expect(processing.release_craft_batch(&"twigling_work_order_7").succeeded, "收尾后应该释放 owner。"):
		return false
	(fixture.root as Node).queue_free()
	return _expect(processing.state == ProcessingComp.State.IDLE, "释放后加工设施应该空闲。")


func _make_processing_fixture() -> Dictionary:
	var root := Node.new()
	var facility := FacilityComp.new()
	facility.facility_id = 10000
	facility.level = 1
	facility.instance_id = &"craft_processing_fixture"
	var input := ItemContainerComp.new()
	input.setup_configured_slots(ConfigDb.facility.get_storage_slots(10000, 1, &"input"))
	var output := ItemContainerComp.new()
	output.setup_configured_slots(ConfigDb.facility.get_storage_slots(10000, 1, &"water"))
	var processing := ProcessingComp.new()
	processing.facility_comp = facility
	processing.input_container = input
	processing.output_container = output
	root.add_child(facility)
	root.add_child(input)
	root.add_child(output)
	root.add_child(processing)
	add_child(root)
	return {"root": root, "input": input, "output": output, "processing": processing}


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
