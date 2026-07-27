extends Node

const WATER_NETWORK_CTRL_SCRIPT: Script = preload("res://scripts/systems/water/water_network_ctrl.gd")


class TestRegion extends RegionCtrl:
	func _ready() -> void:
		pass


class TestWorldTree extends WorldTreeCtrl:
	func _ready() -> void:
		pass

	func _exit_tree() -> void:
		pass


var _registry: FacilityRegistryCtrl = null
var _network: Node = null
var _world_tree_facility: FacilityComp = null
var _central_water: ItemContainerComp = null
var _processing: ProcessingComp = null
var _processing_input: ItemContainerComp = null
var _processing_catalyst: ItemContainerComp = null
var _recipe: GlobalConfig.CommonRecipe = null
var _original_catalysts: Array[GlobalConfig.ItemPair] = []
var _signal_count: int = 0
var _grant_order: Array[StringName] = []


func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在水网测试前完成加载。"):
		return
	_recipe = ConfigDb.recipe.get_recipe(1000)
	_original_catalysts.assign(_recipe.catalysts)
	_recipe.catalysts.assign([GlobalConfig.ItemPair.new({"id": 1001, "amount": 2})])
	if not _build_runtime():
		return
	await get_tree().process_frame

	if not _test_configuration_and_activation():
		return
	if not _test_local_only_before_activation():
		return
	if not _test_local_first_central_gap():
		return
	if not _test_combined_shortage_and_idempotence():
		return
	if not _test_player_consumers():
		return
	if not _test_craft_supply_rules():
		return
	if not await _test_processing_consumer():
		return
	if not await _test_runtime_reserve_and_scheduler():
		return
	if not _test_save_contract():
		return
	if not await _test_supply_signal_coalescing():
		return

	_recipe.catalysts.assign(_original_catalysts)
	print("[WorldTreeTest] WT-031 water network passed")
	get_tree().quit(0)


func _build_runtime() -> bool:
	_registry = FacilityRegistryCtrl.new()
	add_child(_registry)
	_network = WATER_NETWORK_CTRL_SCRIPT.new()
	_network.facility_registry_ctrl = _registry
	add_child(_network)

	var region := TestRegion.new()
	region.region_id = &"water_network_test"
	var root := Node2D.new()
	root.name = "WorldTreeRoot"
	_world_tree_facility = FacilityComp.new()
	_world_tree_facility.name = "FacilityComp"
	_world_tree_facility.facility_id = WATER_NETWORK_CTRL_SCRIPT.WORLD_TREE_FACILITY_ID
	_world_tree_facility.level = 1
	_world_tree_facility.instance_id = &"facility_10000_water_network_test"
	_central_water = ItemContainerComp.new()
	_central_water.name = "WaterContainer"
	_central_water.setup_default_slots(2)
	var world_tree := TestWorldTree.new()
	world_tree.name = "WorldTreeCtrl"
	world_tree.facility_comp = _world_tree_facility
	world_tree.water_container = _central_water
	root.add_child(_world_tree_facility)
	root.add_child(_central_water)
	root.add_child(world_tree)
	region.add_child(root)
	region.add_child(_build_processing_root())
	add_child(region)
	return _expect(_registry.register_region(region).succeeded, "测试世界树应该完成正式注册。")


func _build_processing_root() -> Node2D:
	var root := Node2D.new()
	root.name = "ProcessingRoot"
	var facility := FacilityComp.new()
	facility.facility_id = 11000
	facility.level = 1
	facility.instance_id = &"facility_11000_water_network_test"
	_processing_input = ItemContainerComp.new()
	_processing_input.setup_default_slots(1)
	_processing_catalyst = ItemContainerComp.new()
	_processing_catalyst.setup_default_slots(1)
	var output := ItemContainerComp.new()
	output.setup_default_slots(1)
	_processing = ProcessingComp.new()
	_processing.facility_comp = facility
	_processing.input_container = _processing_input
	_processing.catalyst_container = _processing_catalyst
	_processing.output_container = output
	root.add_child(facility)
	root.add_child(_processing_input)
	root.add_child(_processing_catalyst)
	root.add_child(output)
	root.add_child(_processing)
	return root


func _test_configuration_and_activation() -> bool:
	if not _expect(
		not ConfigDb.facility.has_component(10000, 1, GlobalConfig.CompType.WATER_NETWORK),
		"世界树一级不应具备水网能力。"
	):
		return false
	if not _expect(
		ConfigDb.facility.has_component(10000, 2, GlobalConfig.CompType.WATER_NETWORK),
		"世界树二级应由配置开启水网能力。"
	):
		return false
	if not _expect(not _network.is_network_enabled(), "水网不应在世界树一级提前开启。"):
		return false
	_world_tree_facility.set_level(2)
	return _expect(_network.is_network_enabled(), "世界树升到配置等级后应立即开启水网。")


func _test_local_only_before_activation() -> bool:
	_world_tree_facility.restore_level(1)
	_network._on_load_completed()
	var local := _make_container(3)
	if not _central_water.try_add_item(WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID, 5):
		return _expect(false, "测试中央水槽应该能够加入淡水。")
	var local_plan: SystemResult = _network.build_supply_plan(3, local, {"case": "local_only"})
	if not _expect(local_plan.succeeded and local_plan.changes["plans"].size() == 1, "本地足够时只能建立本地计划。"):
		return false
	if not _commit_and_publish(local_plan.changes["plans"]):
		return false
	if not _expect(local.get_amount(1001) == 0 and _central_water.get_amount(1001) == 5, "本地足够时不能扣中央水。"):
		return false

	local.try_add_item(1001, 1)
	var failed: SystemResult = _network.build_supply_plan(3, local, {"case": "network_disabled"})
	var unchanged := local.get_amount(1001) == 1 and _central_water.get_amount(1001) == 5
	local.free()
	return _expect(not failed.succeeded and unchanged, "水网关闭时本地不足必须零扣除失败。")


func _test_local_first_central_gap() -> bool:
	_world_tree_facility.set_level(2)
	var local := _make_container(1)
	var result: SystemResult = _network.build_supply_plan(3, local, {"case": "central_gap"})
	if not _expect(
		result.succeeded
		and result.changes["local_amount"] == 1
		and result.changes["central_amount"] == 2
		and result.changes["plans"].size() == 2,
		"水网开启后应按本地一份、中央两份建立计划。"
	):
		return false
	if not _commit_and_publish(result.changes["plans"]):
		return false
	var valid := local.get_amount(1001) == 0 and _central_water.get_amount(1001) == 3
	local.free()
	return _expect(valid, "联合提交后本地和中央水量必须守恒。")


func _test_combined_shortage_and_idempotence() -> bool:
	var local := _make_container(1)
	if not _central_water.try_remove_item(1001, 2):
		return _expect(false, "测试应该把中央水量降到一份。")
	var failed: SystemResult = _network.build_supply_plan(3, local, {"case": "combined_shortage"})
	if not _expect(
		not failed.succeeded
		and bool(failed.changes["network_shortage"])
		and local.get_amount(1001) == 1
		and _central_water.get_amount(1001) == 1,
		"两边合计不足时不得扣除任何一边。"
	):
		return false

	local.try_remove_item(1001, 1)
	var result: SystemResult = _network.build_supply_plan(1, local, {"case": "idempotence"})
	var plans := result.changes["plans"] as Array[Dictionary]
	if not _expect(result.succeeded and _commit_and_publish(plans), "中央单份计划应该能够完整提交。"):
		return false
	var entry := plans[0]
	var container := entry["container"] as ItemContainerComp
	var repeated := container.commit_slot_plan(entry["plan"], false)
	var valid := not repeated and _central_water.get_amount(1001) == 0
	local.free()
	return _expect(valid, "同一计划重复提交不能重复扣水。")


func _test_player_consumers() -> bool:
	if not _set_central_water(10):
		return false
	var repair_items := _make_container(1, 2)
	repair_items.try_add_item(1003, 1)
	var repair := FacilityRepairComp.new()
	repair.facility_comp = _world_tree_facility
	repair.bind_water_network(_network)
	var repair_costs: Array[ItemStack] = [ItemStack.new(1001, 3), ItemStack.new(1003, 1)]
	var repair_result := repair._build_repair_cost_plans(repair_items, repair_costs)
	var repair_plans: Array[Dictionary] = []
	repair_plans.assign(repair_result.changes.get("plans", []))
	if not _expect(repair_result.succeeded and _commit_and_publish(repair_plans), "修复水网计划应该完整提交。"):
		return false
	if not _expect(
		repair_items.get_total_amount() == 0 and _central_water.get_amount(1001) == 8,
		"修复应先扣玩家一份淡水，再由中央补足两份。"
	):
		return false

	var nest_items := _make_container(2, 2)
	nest_items.try_add_item(1004, 1)
	var nest := TwigNestCtrl.new()
	nest.facility_comp = _world_tree_facility
	nest.bind_water_network(_network)
	var nest_costs: Array[ItemStack] = [ItemStack.new(1001, 3), ItemStack.new(1004, 1)]
	var nest_result := nest._build_cultivation_plans(nest_items, nest_costs)
	var nest_plans: Array[Dictionary] = []
	nest_plans.assign(nest_result.changes.get("plans", []))
	if not _expect(nest_result.succeeded and _commit_and_publish(nest_plans), "培育水网计划应该完整提交。"):
		return false
	var valid := nest_items.get_total_amount() == 0 and _central_water.get_amount(1001) == 7
	repair_items.free()
	nest_items.free()
	repair.free()
	nest.free()
	return _expect(valid, "培育应先扣玩家两份淡水，再由中央补足一份。")


func _test_processing_consumer() -> bool:
	if not _set_central_water(5):
		return false
	if not _expect(_processing.water_network_ctrl == _network, "注册表应把水网绑定到 ProcessingComp。"):
		return false
	_processing_input.try_add_item(1000, 1)
	_processing_catalyst.try_add_item(1001, 1)
	if not _expect(_processing.set_selected_recipe(1000).succeeded, "水网加工测试应该能够选择配方。"):
		return false
	_processing._run_auto_check()
	await get_tree().process_frame
	await get_tree().process_frame
	return _expect(
		_processing_input.get_amount(1000) == 0
		and _processing_catalyst.get_amount(1001) == 0
		and _central_water.get_amount(1001) == 4,
		"加工一轮应原子扣除 input、本地淡水和中央缺口：state=%d input=%d local=%d central=%d requests=%d。" % [
			_processing.state,
			_processing_input.get_amount(1000),
			_processing_catalyst.get_amount(1001),
			_central_water.get_amount(1001),
			_network.get_waiting_request_count(),
		]
	)


func _test_runtime_reserve_and_scheduler() -> bool:
	if not _set_central_water(5):
		return false
	if not _expect(_network.set_minimum_water_reserve(4).succeeded, "最低保留量应该可以在运行时调整。"):
		return false
	_grant_order.clear()
	if not _register_test_request(&"reserve_a", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 2):
		return false
	await get_tree().process_frame
	if not _expect(
		_grant_order.is_empty()
		and _network.get_request_wait_reason(&"reserve_a") == WATER_NETWORK_CTRL_SCRIPT.WaitReason.RESERVE_LIMIT,
		"最低保留量必须阻止自动请求越过保留边界。"
	):
		return false
	_network.set_minimum_water_reserve(3)
	await get_tree().process_frame
	if not _expect(_grant_order == [&"reserve_a"] and _central_water.get_amount(1001) == 3, "降低保留量应唤醒请求。"):
		return false
	var player_plan: SystemResult = _network.build_supply_plan(1, null, {"case": "reserve_player_bypass"})
	if not _expect(player_plan.succeeded, "玩家主动行为应该可以使用保留水。"):
		return false
	if not _commit_and_publish(player_plan.changes["plans"]):
		return false
	if not _expect(_central_water.get_amount(1001) == 2, "玩家主动供水计划应真实扣除保留水。"):
		return false

	_network.set_minimum_water_reserve(0)
	_network.last_granted_background_consumer_id = &""
	if not _set_central_water(10):
		return false
	_grant_order.clear()
	_register_test_request(&"background_b", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 1)
	_register_test_request(&"background_a", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 1)
	await get_tree().process_frame
	_register_test_request(&"background_a", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 1)
	_register_test_request(&"background_b", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 1)
	await get_tree().process_frame
	if not _expect(
		_grant_order == [&"background_a", &"background_b", &"background_a", &"background_b"],
		"同级请求应该按稳定 ID 连续轮转。"
	):
		return false

	if not _set_central_water(5):
		return false
	_grant_order.clear()
	_register_test_request(&"priority_background", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 1)
	_register_test_request(&"priority_once", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.ONCE_ORDER, 1)
	await get_tree().process_frame
	if not _expect(
		_grant_order == [&"priority_once", &"priority_background"],
		"一次性订单必须先于后台请求获得中央水。"
	):
		return false

	if not _set_central_water(2):
		return false
	_network.last_granted_background_consumer_id = &""
	_grant_order.clear()
	_register_test_request(&"strict_a", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 3)
	_register_test_request(&"strict_b", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 1)
	await get_tree().process_frame
	if not _expect(_grant_order.is_empty(), "轮到的大请求不足时不能跳给同级小请求。"):
		return false
	_central_water.try_add_item(1001, 1)
	await get_tree().process_frame
	if not _expect(_grant_order == [&"strict_a"], "补足中央水后必须先完成被保留轮次。"):
		return false
	_central_water.try_add_item(1001, 1)
	await get_tree().process_frame
	return _expect(_grant_order == [&"strict_a", &"strict_b"], "被阻塞轮次完成后才能继续同级请求。")


func _test_save_contract() -> bool:
	if not _set_central_water(0):
		return false
	_network.set_minimum_water_reserve(4)
	_network.last_granted_once_consumer_id = &"saved_once"
	_network.last_granted_background_consumer_id = &"saved_background"
	_register_test_request(&"transient_request", WATER_NETWORK_CTRL_SCRIPT.RequestPriority.BACKGROUND, 1)
	var data: Dictionary = _network.get_save_data()
	if not _expect(data.size() == 3 and not data.has("requests"), "水网存档不能包含运行时等待队列。"):
		return false
	_network.minimum_water_reserve = 0
	_network.last_granted_once_consumer_id = &""
	_network.last_granted_background_consumer_id = &""
	if not _expect(_network.load_save_data(data).succeeded, "水网存档应该能够严格恢复。"):
		return false
	if not _expect(
		_network.minimum_water_reserve == 4
		and _network.last_granted_once_consumer_id == &"saved_once"
		and _network.last_granted_background_consumer_id == &"saved_background"
		and _network.get_waiting_request_count() == 0,
		"水网恢复必须保留偏好和游标，并丢弃运行时请求。"
	):
		return false
	var invalid := data.duplicate(true)
	invalid["requests"] = []
	return _expect(not _network.can_load_save_data(invalid).succeeded, "水网存档必须拒绝未知字段。")


func _test_craft_supply_rules() -> bool:
	var craft := TwiglingCraftWorkCtrl.new()
	craft.water_network_ctrl = _network
	var twigling := TwiglingCtrl.new()
	var inventory := ItemContainerComp.new()
	inventory.setup_default_slots(1)
	twigling.inventory = inventory
	var catalysts := {"1001": 2}
	var missing := craft._get_missing_supply({}, catalysts, twigling, _processing)
	if not _expect(missing.is_empty(), "水网开启后新制作步骤不能为淡水创建搬运阶段。"):
		return false

	_world_tree_facility.restore_level(1)
	_network._on_load_completed()
	missing = craft._get_missing_supply({}, catalysts, twigling, _processing)
	if not _expect(missing.get("1001", 0) == 2, "水网开启前淡水触媒仍需真实搬运。"):
		return false
	_world_tree_facility.set_level(2)

	inventory.try_add_item(1001, 1)
	var order := TwiglingCraftOrder.new()
	order.catalyst_manifest = catalysts
	craft._deposit_carried_network_water(order, twigling, _processing)
	var valid := inventory.get_amount(1001) == 0 and _processing_catalyst.get_amount(1001) == 1
	_processing_catalyst.try_remove_item(1001, 1)
	craft.free()
	twigling.free()
	inventory.free()
	return _expect(valid, "水网开启后已携带淡水仍应正常投入设施触媒槽。")


func _test_supply_signal_coalescing() -> bool:
	_signal_count = 0
	_network.supply_changed.connect(_on_supply_changed)
	_set_central_water(2)
	_central_water.try_remove_item(1001, 1)
	await get_tree().process_frame
	return _expect(_signal_count == 1, "同帧中央水量变化只能合并为一次供给刷新。")


func _make_container(water_amount: int, slot_count: int = 1) -> ItemContainerComp:
	var container := ItemContainerComp.new()
	container.setup_default_slots(slot_count)
	add_child(container)
	if water_amount > 0:
		container.try_add_item(WATER_NETWORK_CTRL_SCRIPT.WATER_ITEM_ID, water_amount)
	return container


func _set_central_water(amount: int) -> bool:
	var current := _central_water.get_amount(1001)
	if current > 0 and not _central_water.try_remove_item(1001, current):
		return _expect(false, "测试应该能够清空中央淡水。")
	if amount > 0 and not _central_water.try_add_item(1001, amount):
		return _expect(false, "测试应该能够设置中央淡水。")
	return true


func _commit_and_publish(plans: Array[Dictionary]) -> bool:
	for entry: Dictionary in plans:
		var container := entry["container"] as ItemContainerComp
		if not container.commit_slot_plan(entry["plan"], false):
			return _expect(false, "水网计划静默提交失败。")
	for entry: Dictionary in plans:
		var container := entry["container"] as ItemContainerComp
		if not container.publish_slot_plan(entry["plan"]):
			return _expect(false, "水网计划发布失败。")
	return true


func _register_test_request(consumer_id: StringName, priority: int, required_amount: int) -> bool:
	var result: SystemResult = _network.register_automatic_request(
		consumer_id,
		priority,
		required_amount,
		Callable(self, "_commit_test_request").bind(consumer_id, required_amount)
	)
	return _expect(result.succeeded, "测试自动供水请求应该登记成功：%s。" % consumer_id)


func _commit_test_request(generation: int, consumer_id: StringName, required_amount: int) -> SystemResult:
	var result: SystemResult = _network.build_granted_supply_plan(
		consumer_id,
		generation,
		required_amount,
		null,
		{"case": "scheduler_test"}
	)
	if not result.succeeded:
		return result
	var plans: Array[Dictionary] = []
	plans.assign(result.changes.get("plans", []))
	if not _commit_and_publish(plans):
		return SystemResult.failure("测试自动供水计划提交失败。")
	_grant_order.append(consumer_id)
	return SystemResult.success("测试自动供水请求已提交。", {"central_consumed": required_amount})


func _on_supply_changed() -> void:
	_signal_count += 1


func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error(message)
	get_tree().quit(1)
	return false
