extends Node

# WT-041B 正式巢庭小人向世界树 input 的跨区域搬运专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const WAIT_FRAMES := 1800


# 验证正式端点、water 排除、跨区域交付和加工边界。形参：无。
func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var initialization := host.initialize_new_session(42101)
	if not _expect(initialization.succeeded, "WT-041B 测试应该初始化新会话：%s" % initialization.message):
		return
	var root := host.get_registered_region(&"root_surface") as RegionCtrl
	var nest := host.get_registered_region(&"twigling_nest") as RegionCtrl
	var source := root.get_node("Interactables/StorageChest01/StorageContainer") as ItemContainerComp
	var world_tree := root.get_node("SetPieces/WorldTreeRoot")
	var input := world_tree.get_node("InputContainer") as ItemContainerComp
	var water := world_tree.get_node("WaterContainer") as ItemContainerComp
	var processing := world_tree.get_node("ProcessingComp") as ProcessingComp
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var transfer_ctrl := task_ctrl.transfer_work_ctrl
	if not _expect(source.try_add_item(1000, 3), "正式来源箱应该能够准备三份污水。"):
		return
	if not _expect(processing.get_selected_recipe_id() == 0, "世界树测试开始时不应自动选择净水配方。"):
		return
	var pickup_candidates: Array[Dictionary] = transfer_ctrl.get_endpoint_candidates(
		TwiglingTransferWorkCtrl.EndpointAccess.PICKUP
	)
	var delivery_candidates: Array[Dictionary] = transfer_ctrl.get_endpoint_candidates(
		TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)
	var source_endpoint := _endpoint("root_surface", "facility_11002_0001", "storage")
	var target_endpoint := _endpoint("root_surface", "facility_10000_0001", "input")
	if not _expect(_has_endpoint(pickup_candidates, source_endpoint), "正式来源箱应该出现在 pickup 候选中。"):
		return
	if not _expect(_has_endpoint(delivery_candidates, target_endpoint), "世界树 input 应该出现在 delivery 候选中。"):
		return
	if not _expect(not _has_storage_key(pickup_candidates, "water") and not _has_storage_key(delivery_candidates, "water"),
		"WorldTreeRoot/water 不得出现在搬运候选中。"):
		return
	var water_endpoint := _endpoint("root_surface", "facility_10000_0001", "water")
	var forbidden_request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, water_endpoint, 1001, 1, 1
	)
	if not _expect(not task_ctrl.try_post_request(forbidden_request).succeeded,
		"手工构造的 WorldTreeRoot/water 搬运需求也必须被拒绝。"):
		return
	var target_result: SystemResult = transfer_ctrl.resolve_endpoint(
		target_endpoint, TwiglingTransferWorkCtrl.EndpointAccess.DELIVERY
	)
	if not _expect(target_result.succeeded, "世界树 input 精确端点应该可以解析：%s" % target_result.message):
		return

	var marker := Marker2D.new()
	marker.name = "WorldTreeTransferSpawn"
	marker.position = Vector2(400, 336)
	nest.actors.add_child(marker)
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var twigling_result := roster.try_create_twigling(30000, marker)
	var twigling := twigling_result.changes.get("twigling") as TwiglingCtrl
	if not _expect(twigling_result.succeeded and is_instance_valid(twigling), "应该创建正式巢庭出生的小人。"):
		return

	var request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.STANDING, source_endpoint, target_endpoint, 1000, 2, 2
	)
	var post_result := task_ctrl.try_post_request(request)
	if not _expect(post_result.succeeded, "正式 STANDING 搬运需求应该发布成功：%s" % post_result.message):
		return
	if not await _wait_for_delivery(twigling, input, task_ctrl):
		return
	if not _expect(twigling.get_region_id() == &"root_surface", "交货后小人应该属于正式地表区域。"):
		return
	if not _expect(twigling.inventory.get_total_amount() == 0, "交货后小人 Inventory 应该为空。"):
		return
	if not _expect(processing.get_selected_recipe_id() == 0 and processing.state == ProcessingComp.State.IDLE,
		"搬运不得启动世界树 ProcessingComp。"):
		return
	if not _expect(water.get_amount(1001) == 0, "搬运不得把污水搬到 WorldTreeRoot/water。"):
		return
	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-041B world tree transfer passed")
	get_tree().quit(0)


# 建立精确设施存储端点。region_id/facility_instance_id/storage_key：稳定身份三元组。
func _endpoint(region_id: String, facility_instance_id: String, storage_key: String) -> Dictionary:
	return {"region_id": region_id, "facility_instance_id": facility_instance_id, "storage_key": storage_key}


# 检查候选集合是否包含精确端点。candidates：搬运端点候选；endpoint：目标三元组。
func _has_endpoint(candidates: Array[Dictionary], endpoint: Dictionary) -> bool:
	for candidate: Dictionary in candidates:
		if candidate.get("endpoint", {}) == endpoint:
			return true
	return false


# 检查候选集合是否包含指定存储键。candidates：搬运端点候选；storage_key：存储组键。
func _has_storage_key(candidates: Array[Dictionary], storage_key: String) -> bool:
	for candidate: Dictionary in candidates:
		var endpoint := candidate.get("endpoint", {}) as Dictionary
		if endpoint.get("storage_key", "") == storage_key:
			return true
	return false


# 等待订单完成旅行和世界树 input 交付。twigling：正式执行者；target：目标容器。
func _wait_for_delivery(twigling: TwiglingCtrl, target: ItemContainerComp, task_ctrl: TwiglingTaskCtrl) -> bool:
	for _frame: int in WAIT_FRAMES:
		if twigling.get_region_id() == &"root_surface" and target.get_amount(1000) >= 2:
			return true
		await get_tree().process_frame
	var orders := task_ctrl.get_orders()
	var order_text := "none"
	if not orders.is_empty():
		var order := orders[0] as TwiglingTransferOrder
		order_text = "status=%d phase=%d wait=%d cargo=%d" % [
			order.status, order.phase, order.wait_reason, order.cargo_amount
		]
	return _expect(
		false,
		"WT-041B 搬运等待超时：region=%s target=%d %s" % [
			twigling.get_region_id(), target.get_amount(1000), order_text
		]
	)


# 验证测试条件，失败时输出错误并结束测试。condition：必须满足的条件；message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
