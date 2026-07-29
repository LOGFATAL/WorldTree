extends Node

# WT-083 Request/Order 发布、调度、存档恢复、安全交货和目标失效专项测试。

# 正式 Main 场景。
const MAIN_SCENE := preload("res://scenes/app/main.tscn")

# 搬运专项使用的通用加工设施，不属于正式地表内容。
const TEST_PROCESSING_FACILITY_SCENE := preload("res://scenes/interactables/simple_purifier.tscn")

# 测试使用的固定存档槽位。
const TEST_SLOT := 1

# 等待导航和任务状态的最大物理帧数。
const WAIT_FRAMES := 1200

# 恢复后唯一任务控制器。
var _task_ctrl: TwiglingTaskCtrl = null

# 恢复后净水器输入容器。
var _target_container: ItemContainerComp = null

# 恢复后存储箱容器。
var _source_container: ItemContainerComp = null

# 当前测试需求 ID。
var _request_id: StringName = &""

# 是否已经在订单进入 TO_TARGET 时模拟玩家填满目标。
var _target_interference_applied := false

# 领域锁回调中的暂停结果。
var _reentrant_pause_result: SystemResult = null

# 更新幂等性测试观察到的需求变化信号次数。
var _request_changed_count: int = 0


# 建立活动任务快照，恢复后验证目标满等待、原子交货和目标失效掉落。
# 形参：无。
func _ready() -> void:
	SaveService._save_root_path = "user://tests/wt083_twigling_tasks"
	SaveService.clear_slot(TEST_SLOT)
	SaveService.activate_slot(TEST_SLOT, false)
	var source_main := MAIN_SCENE.instantiate()
	_install_test_processing_facility(source_main)
	add_child(source_main)
	await get_tree().process_frame
	var source_setup := _prepare_source_main(source_main)
	if not _expect(source_setup.succeeded, source_setup.message):
		return
	var source_save := source_main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "活动小人任务快照应该能够构建：%s" % snapshot_result.message):
		return
	var snapshot := snapshot_result.changes["snapshot"] as Dictionary
	var task_data := snapshot["twigling_tasks"] as Dictionary
	var task_keys := ["next_request_index", "next_order_index", "requests", "active_orders", "handoffs"]
	if not _expect(task_data.has_all(task_keys), "任务快照字段不完整。"):
		return
	if not _expect((task_data["requests"] as Array).size() == 1, "快照必须保存唯一工作需求。"):
		return
	if not _expect((task_data["active_orders"] as Array).size() == 1, "快照必须保存唯一活动搬运订单。"):
		return
	var saved_order := (task_data["active_orders"] as Array)[0] as Dictionary
	if not _expect(String(saved_order["order_id"]).begins_with("twigling_work_order_"), "订单必须使用独立稳定 ID。"):
		return
	if not _expect(
		_test_over_reserved_snapshot(source_main, snapshot),
		"联合来源承诺超过候选库存的任务存档必须失败。"
	):
		return
	source_main.queue_free()
	await get_tree().process_frame

	var restored_main := MAIN_SCENE.instantiate()
	_install_test_processing_facility(restored_main)
	add_child(restored_main)
	await get_tree().process_frame
	var restored_save := restored_main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var session := snapshot["session"] as Dictionary
	if not _expect(
		restored_save.region_host_ctrl.prepare_visited_regions(session["visited_region_ids"]).succeeded,
		"任务恢复测试应该准备已访问区域。"
	):
		return
	if not _expect(
		restored_save.region_host_ctrl.prepare_resource_restore(int(session["world_seed"])).succeeded,
		"任务恢复测试应该准备资源种子。"
	):
		return
	_task_ctrl = restored_main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	_target_container = restored_main.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/Interactables/SimplePurifier01/InputContainer"
	) as ItemContainerComp
	_source_container = restored_main.get_node(
		"WorldRoot/RegionHost/RootSurfaceFormal/Interactables/StorageChest01/StorageContainer"
	) as ItemContainerComp
	_task_ctrl.order_changed.connect(_on_order_changed)
	if not _expect(restored_save.can_restore_snapshot(snapshot).succeeded, "活动任务应该通过完整恢复预检。"):
		return
	if not _expect(restored_save.restore_snapshot(snapshot).succeeded, "活动任务应该完成静默恢复。"):
		return

	if not await _wait_for_waiting_target_full():
		return
	if not _expect(_target_interference_applied, "测试必须在取货完成后模拟目标竞争。"):
		return
	var active_orders := _task_ctrl.get_orders()
	if not _expect(active_orders.size() == 1, "目标满时应该保留唯一活动订单。"):
		return
	var restored_twigling := _task_ctrl.twigling_roster_ctrl.get_twigling(active_orders[0].assigned_twigling_id)
	if not _expect(restored_twigling.inventory.get_amount(1000) == 4, "目标满时 cargo 必须保留在嫩枝 Inventory。"):
		return
	if not _expect(_task_ctrl.request_pause(_request_id).succeeded, "目标满时应该能够请求安全暂停。"):
		return
	if not await _wait_for_task_completion():
		return
	var paused_request := _task_ctrl.get_request(_request_id)
	if not _expect(
		is_instance_valid(paused_request) and paused_request.lifecycle == TwiglingWorkRequest.Lifecycle.PAUSED,
		"携货订单退回后需求必须进入 PAUSED。"
	):
		return
	if not _expect(restored_twigling.inventory.get_total_amount() == 0, "安全暂停后嫩枝 Inventory 应该为空。"):
		return
	if not _expect(_source_container.get_amount(1000) == 4, "安全暂停应该把 cargo 完整退回来源。"):
		return
	if not _expect(_target_container.try_remove_item(1000, 50), "测试应该释放目标容量。"):
		return
	if not _expect(_task_ctrl.request_resume(_request_id).succeeded, "PAUSED 需求应该能够恢复。"):
		return
	_task_ctrl.refresh_now()
	if not await _wait_for_task_completion():
		return
	if not _expect(_target_container.get_amount(1000) == 4, "容量恢复后订单货物应该完整交付。"):
		return
	if not _expect(restored_twigling.inventory.get_total_amount() == 0, "交货完成后嫩枝 Inventory 应该为空。"):
		return
	if not await _test_target_invalid_drop(restored_twigling):
		return

	restored_main.queue_free()
	await get_tree().process_frame
	SaveService.clear_active_slot()
	SaveService.clear_slot(TEST_SLOT)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-083 twigling task ctrl passed")
	get_tree().quit(0)


# 初始化正式 Main、两只竞争嫩枝、来源物品和一份长期搬运需求。
# main：准备构建活动任务快照的正式 Main。
func _prepare_source_main(main: Node) -> SystemResult:
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var initialization := host.initialize_new_session(40040)
	if not initialization.succeeded:
		return initialization
	var weather_ctrl := main.get_node("ServicesRoot/WeatherCtrl") as WeatherCtrl
	assert(weather_ctrl.initialize_new_game(40040).succeeded, "TwiglingTaskCtrlTest：天气初始化失败。")
	var main_save := main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	main_save.set_session_visible(true)
	var region := host.initial_region
	var source := region.get_node("Interactables/StorageChest01/StorageContainer") as ItemContainerComp
	if not source.try_add_item(1000, 12):
		return SystemResult.failure("源箱子无法加入测试污水。")
	var nest_repair := region.get_node("Interactables/TwigNest01/FacilityRepairComp") as FacilityRepairComp
	var player := main.get_node("WorldRoot/ActorsRoot/Player") as PlayerCtrl
	if not player.item_container.try_add_items(nest_repair.get_repair_costs()):
		return SystemResult.failure("无法准备巢庭修复材料。")
	if not nest_repair.try_repair(player.item_container).succeeded:
		return SystemResult.failure("无法为任务名册测试修复巢庭。")
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var first_spawn := _add_marker(region, "TaskSpawnA", Vector2(720, 680))
	var second_spawn := _add_marker(region, "TaskSpawnB", Vector2(800, 680))
	if not roster.try_create_twigling(30000, first_spawn).succeeded:
		return SystemResult.failure("无法创建第一只任务测试嫩枝。")
	if not roster.try_create_twigling(30001, second_spawn).succeeded:
		return SystemResult.failure("无法创建第二只任务测试嫩枝。")
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var source_endpoint := _build_endpoint("root_surface", "facility_11002_0001", "storage")
	var target_endpoint := _build_endpoint("root_surface", "facility_11000_0001", "input")
	var contract_result := _test_request_and_scheduling_contracts(
		task_ctrl, roster, source, source_endpoint, target_endpoint
	)
	if not contract_result.succeeded:
		return contract_result
	var request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.STANDING,
		source_endpoint,
		target_endpoint,
		1000,
		4,
		4,
		1
	)
	var post_result := task_ctrl.try_post_request(request)
	if not post_result.succeeded:
		return post_result
	_request_id = post_result.changes["request_id"] as StringName
	var refresh := task_ctrl.refresh_now()
	if not refresh.succeeded or task_ctrl.get_orders().size() != 1:
		return SystemResult.failure("长期搬运需求应该创建并认领唯一订单。")
	var assigned_count := 0
	for twigling: TwiglingCtrl in roster.get_twiglings():
		if not task_ctrl.get_twigling_order_id(twigling.actor_instance_id).is_empty():
			assigned_count += 1
	if assigned_count != 1:
		return SystemResult.failure("两只嫩枝竞争时只能有一个执行者。")
	return SystemResult.success("源任务 Main 已经准备。")


# 验证暂停编辑、幂等更新、双工种搬运、长期公平轮转和一次性安全抢占。
# task_ctrl/roster/source/source_endpoint/target_endpoint：当前正式 Main 测试依赖。
func _test_request_and_scheduling_contracts(
	task_ctrl: TwiglingTaskCtrl,
	roster: TwiglingRosterCtrl,
	source: ItemContainerComp,
	source_endpoint: Dictionary,
	target_endpoint: Dictionary
) -> SystemResult:
	task_ctrl.request_changed.connect(_on_request_changed)
	var output_endpoint := _build_endpoint("root_surface", "facility_11000_0001", "output")
	var forbidden_delivery := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, output_endpoint, 1000, 1, 1
	)
	if task_ctrl.try_post_request(forbidden_delivery).succeeded:
		return SystemResult.failure("加工 output 不应该允许作为搬运 delivery 目标。")
	var allowed_pickup := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, output_endpoint, target_endpoint, 1000, 1, 1
	)
	var allowed_pickup_post := task_ctrl.try_post_request(allowed_pickup)
	if not allowed_pickup_post.succeeded:
		return SystemResult.failure("加工 output 应该允许作为搬运 pickup 来源。")
	var allowed_pickup_id := allowed_pickup_post.changes["request_id"] as StringName
	if not task_ctrl.request_cancel(allowed_pickup_id).succeeded:
		return SystemResult.failure("权限测试需求应该能够清理。")
	var editable := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, target_endpoint, 1000, 4, 8
	)
	var post_editable := task_ctrl.try_post_request(editable)
	if not post_editable.succeeded:
		return post_editable
	var editable_id := post_editable.changes["request_id"] as StringName
	if not task_ctrl.request_pause(editable_id).succeeded:
		return SystemResult.failure("无活动订单的一次性需求应该立即暂停。")
	var current := task_ctrl.get_request(editable_id) as TwiglingTransferRequest
	current.source_selector = _build_endpoint("root_surface", "facility_missing_0001", "storage")
	var keep_invalid_endpoint := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT,
		current.source_selector,
		target_endpoint,
		1000,
		4,
		8
	)
	if not task_ctrl.try_update_request(editable_id, keep_invalid_endpoint).succeeded:
		return SystemResult.failure("保留失效精确端点时，暂停需求仍应该允许保存其他字段。")
	var restore_endpoint := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, target_endpoint, 1000, 4, 8
	)
	if not task_ctrl.try_update_request(editable_id, restore_endpoint).succeeded:
		return SystemResult.failure("替换失效端点时应该重新执行新端点预检。")
	current = task_ctrl.get_request(editable_id) as TwiglingTransferRequest
	current.delivered_amount = 4
	var invalid_amount := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, target_endpoint, 1000, 4, 3
	)
	if task_ctrl.try_update_request(editable_id, invalid_amount).succeeded:
		return SystemResult.failure("一次性需求新总量不能低于已完成量。")
	var invalid_item := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, target_endpoint, 1001, 4, 10
	)
	if task_ctrl.try_update_request(editable_id, invalid_item).succeeded:
		return SystemResult.failure("已有完成进度后不能改变目标物品。")
	var replacement := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, target_endpoint, 1000, 4, 10
	)
	if not task_ctrl.try_update_request(editable_id, replacement).succeeded:
		return SystemResult.failure("合法 PAUSED 更新应该成功。")
	var signal_count_after_update := _request_changed_count
	if not task_ctrl.try_update_request(editable_id, replacement).succeeded:
		return SystemResult.failure("完全相同的重复更新应该成功。")
	if _request_changed_count != signal_count_after_update:
		return SystemResult.failure("完全相同的重复更新不能再次发送 request_changed。")
	current = task_ctrl.get_request(editable_id) as TwiglingTransferRequest
	if current.delivered_amount != 4 or current.requested_amount != 10:
		return SystemResult.failure("需求更新必须保留已完成进度并应用新总量。")
	if not task_ctrl.request_cancel(editable_id).succeeded or task_ctrl.get_request(editable_id) != null:
		return SystemResult.failure("PAUSED 工作需求应该能够立即删除。")

	var twiglings := roster.get_twiglings()
	var gather_id := twiglings[0].actor_instance_id
	var craft_id := twiglings[1].actor_instance_id
	var capped := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT,
		source_endpoint,
		target_endpoint,
		1000,
		4,
		6,
		3,
		TwiglingWorkRequest.AssigneeMode.SPECIFIC,
		[gather_id]
	)
	var capped_post := task_ctrl.try_post_request(capped)
	if not capped_post.succeeded or not task_ctrl.refresh_now().succeeded or not task_ctrl.refresh_now().succeeded:
		return SystemResult.failure("一次性承诺上限测试需求应该能够连续调度。")
	var capped_id := capped_post.changes["request_id"] as StringName
	var capped_order_count := 0
	var capped_commitment := 0
	for order: TwiglingTransferOrder in task_ctrl.get_orders():
		if order.request_id == capped_id:
			capped_order_count += 1
			capped_commitment += order.get_unfinished_commitment_amount()
			var has_ticket: bool = task_ctrl.transfer_work_ctrl.has_order_work_point_ticket(order.order_id)
			if order.status == TwiglingWorkOrder.Status.PENDING and has_ticket:
				return SystemResult.failure("PENDING 订单不得持有 WorkPoint 软票据。")
			if order.status == TwiglingWorkOrder.Status.ACTIVE and not has_ticket:
				return SystemResult.failure("ACTIVE 订单必须与执行者原子取得 WorkPoint 软票据。")
	if capped_order_count != 2 or capped_commitment != 6:
		return SystemResult.failure("ACTIVE 与 PENDING 订单的总承诺必须精确限制为一次性目标量。")
	if not task_ctrl.request_cancel(capped_id).succeeded or not task_ctrl.get_orders().is_empty():
		return SystemResult.failure("取消需求必须释放全部未完成承诺。")
	if not _test_invalid_progress_commitment_snapshot(task_ctrl, source_endpoint, target_endpoint):
		return SystemResult.failure("完成量与活动承诺超过目标的存档必须失败。")

	var first_standing := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.STANDING, source_endpoint, target_endpoint, 1000, 4, 8
	)
	var second_standing := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.STANDING,
		source_endpoint,
		target_endpoint,
		1000,
		4,
		12,
		1,
		TwiglingWorkRequest.AssigneeMode.SPECIFIC,
		[craft_id]
	)
	var first_post := task_ctrl.try_post_request(first_standing)
	var second_post := task_ctrl.try_post_request(second_standing)
	if not first_post.succeeded or not second_post.succeeded or not task_ctrl.refresh_now().succeeded:
		return SystemResult.failure("两份长期需求应该能够发布和调度。")
	if task_ctrl.get_orders().size() != 2:
		return SystemResult.failure("长期需求公平首轮应该各获得一张订单。")
	var assigned_ids: Dictionary[StringName, bool] = {}
	for order: TwiglingTransferOrder in task_ctrl.get_orders():
		assigned_ids[order.assigned_twigling_id] = true
	if not assigned_ids.has(gather_id) or not assigned_ids.has(craft_id):
		return SystemResult.failure("任意工种都应该能够领取 TRANSFER 订单。")
	var one_shot := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, target_endpoint, 1000, 4, 4
	)
	var one_shot_post := task_ctrl.try_post_request(one_shot)
	if not one_shot_post.succeeded or not task_ctrl.refresh_now().succeeded:
		return SystemResult.failure("一次性需求应该能够加入长期调度。")
	var one_shot_id := one_shot_post.changes["request_id"] as StringName
	var one_shot_assigned := false
	for order: TwiglingTransferOrder in task_ctrl.get_orders():
		if order.request_id == one_shot_id and not order.assigned_twigling_id.is_empty():
			one_shot_assigned = true
	if not one_shot_assigned:
		return SystemResult.failure("未取货长期订单应该立即让位给一次性需求。")
	var request_ids: Array[StringName] = [
		first_post.changes["request_id"] as StringName,
		second_post.changes["request_id"] as StringName,
		one_shot_id,
	]
	for request_id: StringName in request_ids:
		if not task_ctrl.request_cancel(request_id).succeeded:
			return SystemResult.failure("调度合同测试需求清理失败。")
	if not task_ctrl.get_orders().is_empty():
		return SystemResult.failure("未取货测试订单删除后必须全部释放。")
	if not source.try_remove_item(1000, 8):
		return SystemResult.failure("无法恢复正式搬运回归所需的四份来源物品。")
	var wide_request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, target_endpoint, 1000, 1, 1
	)
	wide_request.assign_identity(&"twigling_work_request_1000000", 1000000)
	wide_request.lifecycle = TwiglingWorkRequest.Lifecycle.PAUSED
	var wide_data := {
		"next_request_index": 1000001,
		"next_order_index": 1,
		"requests": [wide_request.get_save_data()],
		"active_orders": [],
		"handoffs": [],
	}
	if not task_ctrl.can_load_save_data(wide_data).succeeded:
		return SystemResult.failure("无固定宽度的七位需求 ID 应该通过存档预检。")
	return SystemResult.success("需求和调度合同有效。")


# 构造已完成量与 PENDING 订单承诺共同超过目标的候选任务分区。
# task_ctrl/source_endpoint/target_endpoint：当前正式端点和存档验证入口。
func _test_invalid_progress_commitment_snapshot(
	task_ctrl: TwiglingTaskCtrl,
	source_endpoint: Dictionary,
	target_endpoint: Dictionary
) -> bool:
	var request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT, source_endpoint, target_endpoint, 1000, 4, 6
	)
	request.assign_identity(&"twigling_work_request_1000000", 1000000)
	request.delivered_amount = 4
	var order := TwiglingTransferOrder.new().setup(
		&"twigling_work_order_1000000",
		request.request_id,
		1000000,
		source_endpoint,
		target_endpoint,
		1000,
		3
	)
	var data := {
		"next_request_index": 1000001,
		"next_order_index": 1000001,
		"requests": [request.get_save_data()],
		"active_orders": [order.get_save_data()],
		"handoffs": [],
	}
	return not task_ctrl.can_load_save_data(data).succeeded


# 统计需求变化信号，验证幂等更新不会重复发布。
# _request_id_value：发生变化的需求 ID。
func _on_request_changed(_request_id_value: StringName) -> void:
	_request_changed_count += 1


# 构造两张订单共同超额承诺来源物品的候选任务分区。
# main：当前正式 Main；snapshot：已经通过正常构建的完整快照。
func _test_over_reserved_snapshot(main: Node, snapshot: Dictionary) -> bool:
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var task_data := (snapshot["twigling_tasks"] as Dictionary).duplicate(true)
	var requests := task_data["requests"] as Array
	var orders := task_data["active_orders"] as Array
	var first_request := requests[0] as Dictionary
	first_request["worker_limit"] = 2
	var first_order := orders[0] as Dictionary
	var second_order := first_order.duplicate(true)
	second_order["order_id"] = "twigling_work_order_1000000"
	second_order["created_index"] = 1000000
	var units := (snapshot["twiglings"] as Dictionary)["units"] as Dictionary
	for raw_twigling_id: Variant in units:
		if String(raw_twigling_id) != String(first_order["assigned_twigling_id"]):
			second_order["assigned_twigling_id"] = String(raw_twigling_id)
			break
	orders.append(second_order)
	task_data["next_order_index"] = 1000001
	var result := task_ctrl.can_load_save_data(task_data, snapshot["twiglings"], snapshot["regions"])
	return not result.succeeded


# 目标无效、来源装满时只把当前订单 cargo 投放到区域地面。
# twigling：第二轮订单的执行者。
func _test_target_invalid_drop(twigling: TwiglingCtrl) -> bool:
	if not _target_container.try_remove_item(1000, 4):
		return _expect(false, "第二轮测试应该清空净水器输入。")
	if not _source_container.try_add_item(1000, 2):
		return _expect(false, "第二轮测试应该准备两份订单来源。")
	_task_ctrl.refresh_now()
	if not await _wait_for_cargo_phase():
		return false
	var order := _task_ctrl.get_orders()[0]
	if not _expect(twigling.inventory.get_amount(1000) == 2, "第二轮 cargo 应该完整进入嫩枝 Inventory。"):
		return false
	_fill_container(_source_container, 1000)
	var region := twigling.get_region_ctrl()
	var drop_ctrl := region.region_drop_ctrl
	var drop_count_before := drop_ctrl.get_drop_count()
	var target_facility := region.get_node("Interactables/SimplePurifier01/FacilityComp") as FacilityComp
	if not _expect(target_facility.restore_level(0), "第二轮测试应该让目标设施失效。"):
		return false
	if twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"TEST_TARGET_INVALID")
	await get_tree().physics_frame
	_task_ctrl.refresh_now()
	if not await _wait_for_task_completion():
		return false
	if not _expect(twigling.inventory.get_total_amount() == 0, "掉地恢复只能移除订单 cargo。"):
		return false
	if not _expect(drop_ctrl.get_drop_count() == drop_count_before + 1, "订单 cargo 应该生成一个区域掉落。"):
		return false
	return true


# 在候选 Main 入树前安装并登记搬运测试专用设施。
# main：尚未加入 SceneTree 的 Main 实例。
func _install_test_processing_facility(main: Node) -> void:
	var region := main.get_node("WorldRoot/RegionHost/RootSurfaceFormal") as RegionCtrl
	var facility := TEST_PROCESSING_FACILITY_SCENE.instantiate() as Node2D
	facility.name = "SimplePurifier01"
	facility.position = Vector2(640, 512)
	region.get_node("Interactables").add_child(facility)
	region.region_save_ctrl.facilities.append(facility.get_node("FacilitySaveComp") as FacilitySaveComp)


# 在区域 Actors 下添加测试出生 Marker2D。
# region：所属区域；marker_name：节点名；position_value：区域局部坐标。
func _add_marker(region: RegionCtrl, marker_name: String, position_value: Vector2) -> Marker2D:
	var marker := Marker2D.new()
	marker.name = marker_name
	marker.position = position_value
	region.actors.add_child(marker)
	return marker


# 构造稳定设施存储端点。
# region_id/facility_id/storage_key：端点三个稳定字符串字段。
func _build_endpoint(region_id: String, facility_id: String, storage_key: String) -> Dictionary:
	return {"region_id": region_id, "facility_instance_id": facility_id, "storage_key": storage_key}


# 在订单进入目标阶段时模拟目标被玩家填满，并验证领域锁拒绝回调重入。
# order_id：发生变化的稳定订单 ID。
func _on_order_changed(order_id: StringName) -> void:
	if _target_interference_applied or not is_instance_valid(_target_container):
		return
	var order := _task_ctrl.get_order(order_id) as TwiglingTransferOrder
	if not is_instance_valid(order) or order.phase != TwiglingTransferOrder.Phase.TO_TARGET:
		return
	_target_interference_applied = true
	_reentrant_pause_result = _task_ctrl.request_pause(order.request_id)
	if not _target_container.try_add_item(1000, 50):
		push_error("[WorldTreeTest] 无法模拟玩家填满净水器输入。")
		get_tree().quit(1)


# 等待唯一订单进入 WAITING/TARGET_FULL。
# 形参：无。
func _wait_for_waiting_target_full() -> bool:
	for _frame: int in WAIT_FRAMES:
		var orders := _task_ctrl.get_orders()
		if orders.size() == 1:
			var order := orders[0]
			if order.status == TwiglingWorkOrder.Status.WAITING \
				and order.wait_reason == TwiglingTransferOrder.WaitReason.TARGET_FULL:
				return _expect(
					_reentrant_pause_result != null and not _reentrant_pause_result.succeeded,
					"任务领域信号回调重入必须失败。"
				)
		await get_tree().physics_frame
	return _expect(false, "等待目标满状态超时：%s" % _get_task_diagnostic())


# 等待当前订单集合清空；长期需求在目标达到维持量后不会立即生成新订单。
# 形参：无。
func _wait_for_task_completion() -> bool:
	for _frame: int in WAIT_FRAMES:
		if _task_ctrl.get_orders().is_empty():
			return true
		await get_tree().physics_frame
	return _expect(false, "等待搬运任务完成超时。")


# 等待第二张订单取货并进入 TO_TARGET。
# 形参：无。
func _wait_for_cargo_phase() -> bool:
	for _frame: int in WAIT_FRAMES:
		var orders := _task_ctrl.get_orders()
		if orders.size() == 1 and orders[0].phase == TwiglingTransferOrder.Phase.TO_TARGET:
			return true
		await get_tree().physics_frame
	return _expect(false, "等待第二张订单取货超时。")


# 将指定容器填满，确保后续回退只能走掉落分支。
# container/item_id：准备填充的容器和物品 ID。
func _fill_container(container: ItemContainerComp, item_id: int) -> void:
	var guard := 0
	while container.can_add_item(item_id, 1) and guard < 10000:
		if not container.try_add_item(item_id, 1):
			break
		guard += 1


# 返回唯一订单、执行者和阶段的紧凑诊断。
# 形参：无。
func _get_task_diagnostic() -> Dictionary:
	var result := {"order_count": _task_ctrl.get_orders().size()}
	if _task_ctrl.get_orders().is_empty():
		return result
	var order := _task_ctrl.get_orders()[0]
	result["status"] = order.status
	result["phase"] = order.phase
	result["wait_reason"] = order.wait_reason
	result["cargo_amount"] = order.cargo_amount
	var twigling := _task_ctrl.twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if is_instance_valid(twigling):
		result["nav_state"] = twigling.nav_ctrl.get_state()
		result["position"] = twigling.global_position
	return result


# 验证测试条件，失败时清理 SaveService 并结束进程。
# condition：必须满足的条件；message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	SaveService.clear_active_slot()
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	get_tree().quit(1)
	return false
