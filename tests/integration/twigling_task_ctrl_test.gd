extends Node

# WT-040 规则评估、认领、存档恢复、目标竞争、等待和原子交货专项测试。

# 正式 Main 场景。
const MAIN_SCENE := preload("res://scenes/app/main.tscn")

# 测试使用的固定存档槽位。
const TEST_SLOT := 1

# 等待导航和任务状态的最大物理帧数。
const WAIT_FRAMES := 1200

# 恢复后唯一任务控制器。
var _task_ctrl: TwiglingTaskCtrl = null

# 恢复后净水器输入容器。
var _target_container: ItemContainerComp = null

# 是否已经在 TO_TARGET 信号回调中模拟玩家填满目标。
var _target_interference_applied: bool = false

# 任务信号回调中尝试重入取消的结果。
var _reentrant_cancel_result: SystemResult = null


# 建立活动任务快照，换 Main 恢复后验证等待与最终交货。
# 形参：无。
func _ready() -> void:
	SaveService._save_root_path = "user://tests/wt040_twigling_tasks"
	SaveService.clear_slot(TEST_SLOT)
	SaveService.activate_slot(TEST_SLOT, false)
	var source_main := MAIN_SCENE.instantiate()
	add_child(source_main)
	await get_tree().process_frame
	var source_setup := _prepare_source_main(source_main)
	if not source_setup.succeeded:
		_expect(false, source_setup.message)
		return
	var source_save := source_main.get_node("ServicesRoot/MainSaveCtrl") as MainSaveCtrl
	var snapshot_result := source_save.build_gameplay_snapshot()
	if not _expect(snapshot_result.succeeded, "活动搬运任务快照应该能够构建：%s" % snapshot_result.message):
		return
	var snapshot := snapshot_result.changes["snapshot"] as Dictionary
	var saved_orders := (snapshot["twigling_tasks"] as Dictionary)["active_work_orders"] as Array
	if not _expect(saved_orders.size() == 1, "快照必须保存唯一活动搬运订单。"):
		return
	source_main.free()
	await get_tree().process_frame

	var restored_main := MAIN_SCENE.instantiate()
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
	var restored_region := restored_save.region_host_ctrl.initial_region
	_task_ctrl = restored_main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var restored_rule := _add_rule(restored_region)
	if not _expect(_task_ctrl.register_rule(restored_rule).succeeded, "恢复 Main 应该登记相同稳定规则。"):
		return
	if not _expect(restored_save.can_restore_snapshot(snapshot).succeeded, "活动搬运任务应该通过完整恢复预检。"):
		return
	_task_ctrl.task_changed.connect(_on_task_changed)
	if not _expect(restored_save.restore_snapshot(snapshot).succeeded, "活动搬运任务应该完成静默恢复。"):
		return
	_target_container = restored_rule.target_storage_binder.container

	if not await _wait_for_waiting_target_full():
		return
	if not _expect(_target_interference_applied, "测试必须在取货完成后模拟玩家填满目标。"):
		return
	if not _expect(_reentrant_cancel_result != null and not _reentrant_cancel_result.succeeded, "任务信号回调重入必须失败。"):
		return
	var active_order := _task_ctrl.get_orders()[0]
	var restored_twigling := _task_ctrl.twigling_roster_ctrl.get_twigling(active_order.assigned_twigling_id)
	if not _expect(restored_twigling.inventory.get_amount(1000) == 4, "目标满时 cargo 必须保留在嫩枝 Inventory。"):
		return
	if not _expect(_target_container.try_remove_item(1000, 50), "测试应该释放被玩家占用的目标容量。"):
		return
	if not await _wait_for_task_completion():
		return
	if not _expect(_target_container.get_amount(1000) == 4, "容量恢复后订单货物应该完整交付。"):
		return
	if not _expect(restored_twigling.inventory.get_total_amount() == 0, "交货完成后嫩枝 Inventory 应该为空。"):
		return
	if not await _test_target_invalid_drop(restored_region, restored_rule):
		return

	restored_main.free()
	SaveService.clear_active_slot()
	SaveService.clear_slot(TEST_SLOT)
	SaveService._save_root_path = SaveService.DEFAULT_SAVE_ROOT_PATH
	print("[WorldTreeTest] WT-040 twigling task ctrl passed")
	get_tree().quit(0)


# 初始化源 Main、两只竞争嫩枝、固定测试规则和唯一活动订单。
# main：准备构建活动任务快照的正式 Main。
func _prepare_source_main(main: Node) -> SystemResult:
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var initialization := host.initialize_new_session(40040)
	if not initialization.succeeded:
		return initialization
	var region := host.initial_region
	var rule := _add_rule(region)
	var source_container := rule.source_storage_binder.container
	if not source_container.try_add_item(1000, 4):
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
	if not roster.try_create_twigling(30000, second_spawn).succeeded:
		return SystemResult.failure("无法创建第二只任务测试嫩枝。")
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var registration := task_ctrl.register_rule(rule)
	if not registration.succeeded:
		return registration
	var refresh := task_ctrl.refresh_now()
	if not refresh.succeeded or task_ctrl.get_orders().size() != 1:
		return SystemResult.failure("规则应该创建并认领唯一搬运订单。")
	var assigned_count := 0
	for twigling: TwiglingCtrl in roster.get_twiglings():
		if not task_ctrl.get_twigling_task_id(twigling.actor_instance_id).is_empty():
			assigned_count += 1
	if assigned_count != 1:
		return SystemResult.failure("两只嫩枝竞争时只能有一个执行者。")
	return SystemResult.success("源任务 Main 已经准备。")


# 验证目标永久失效且来源装满时只把当前订单 cargo 投放到区域地面。
# region：当前正式区域；rule：刚完成首轮交货的测试规则。
func _test_target_invalid_drop(region: RegionCtrl, rule: TransferRuleComp) -> bool:
	if not _expect(_target_container.try_remove_item(1000, 4), "第二轮测试应该清空净水器输入。"):
		return false
	var source := rule.source_storage_binder.container
	if not _expect(source.try_add_item(1000, 2), "第二轮测试应该准备两份订单来源。"):
		return false
	if not await _wait_for_cargo_phase():
		return false
	var order := _task_ctrl.get_orders()[0]
	var twigling := _task_ctrl.twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not _expect(twigling.inventory.get_amount(1000) == 2, "第二轮 cargo 应该完整进入嫩枝 Inventory。"):
		return false
	var source_capacity := source.get_slot_count() * ConfigDb.item.get_max_stack(1000)
	if not _expect(source.try_add_item(1000, source_capacity), "第二轮测试应该把来源箱子完整填满。"):
		return false
	var drop_ctrl := region.region_drop_ctrl
	var next_drop_index := drop_ctrl.get_next_drop_index()
	var drop_count_before := drop_ctrl.get_drop_count()
	if not _expect(rule.target_storage_binder.facility_comp.restore_level(0), "第二轮测试应该让目标设施失效。"):
		return false
	if not _expect(_task_ctrl.refresh_now().succeeded, "目标失效后应该立即刷新任务恢复流程。"):
		return false
	if not _expect(_task_ctrl.get_orders().is_empty(), "目标和来源都不可用时订单应该取消。"):
		return false
	if not _expect(twigling.inventory.get_total_amount() == 0, "掉地恢复只能移除订单 cargo。"):
		return false
	if not _expect(drop_ctrl.get_drop_count() == drop_count_before + 1, "订单 cargo 应该生成一个区域掉落。"):
		return false
	var drop_id := StringName("%s:%d" % [region.region_id, next_drop_index])
	var drop := drop_ctrl.get_drop(drop_id)
	return _expect(is_instance_valid(drop) and drop.item_id == 1000 and drop.amount == 2, "掉落必须等于订单的两份 cargo。")


# 在正式区域中添加与 WT-041 无关的固定测试规则和两个 Marker2D。
# region：规则、设施端点和测试 WorkPoint 所属区域。
func _add_rule(region: RegionCtrl) -> TransferRuleComp:
	var root := Node2D.new()
	root.name = "Wt040TestRuleRoot"
	var source_point := Marker2D.new()
	source_point.name = "SourceWorkPoint"
	source_point.position = Vector2(640, 688)
	root.add_child(source_point)
	var target_point := Marker2D.new()
	target_point.name = "TargetWorkPoint"
	target_point.position = Vector2(640, 576)
	root.add_child(target_point)
	var rule := TransferRuleComp.new()
	rule.name = "TestWaterTransferRule"
	rule.rule_id = &"test_storage_to_purifier"
	rule.source_storage_binder = region.get_node("Interactables/StorageChest01/StorageBinder")
	rule.source_work_point = source_point
	rule.target_storage_binder = region.get_node("Interactables/SimplePurifier01/InputStorageBinder")
	rule.target_work_point = target_point
	rule.item_id = 1000
	rule.target_amount = 4
	rule.batch_limit = 4
	root.add_child(rule)
	region.add_child(root)
	return rule


# 在区域 Actors 下添加测试出生 Marker2D。
# region：所属区域；marker_name：节点名；position_value：区域局部坐标。
func _add_marker(region: RegionCtrl, marker_name: String, position_value: Vector2) -> Marker2D:
	var marker := Marker2D.new()
	marker.name = marker_name
	marker.position = position_value
	region.actors.add_child(marker)
	return marker


# 在取货阶段变化回调中模拟玩家填满目标，并验证任务锁拒绝重入。
# task_id：发生状态变化的任务 ID。
func _on_task_changed(task_id: StringName) -> void:
	if _target_interference_applied or not is_instance_valid(_target_container):
		return
	var order := _task_ctrl.get_order(task_id)
	if not is_instance_valid(order) or order.phase != TwiglingTransferOrder.Phase.TO_TARGET:
		return
	_target_interference_applied = true
	_reentrant_cancel_result = _task_ctrl.request_cancel_task(task_id)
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
			if order.status == TwiglingTransferOrder.Status.WAITING \
				and order.wait_reason == TwiglingTransferOrder.WaitReason.TARGET_FULL:
				return true
		await get_tree().physics_frame
	return _expect(false, "等待目标满状态超时：%s" % _get_task_diagnostic())


# 返回超时时唯一订单、执行者导航和目标干扰的紧凑诊断。
# 形参：无。
func _get_task_diagnostic() -> Dictionary:
	var result := {"order_count": _task_ctrl.get_orders().size(), "interference": _target_interference_applied}
	if _task_ctrl.get_orders().is_empty():
		return result
	var order := _task_ctrl.get_orders()[0]
	result["status"] = order.status
	result["phase"] = order.phase
	result["wait_reason"] = order.wait_reason
	result["cargo_amount"] = order.cargo_amount
	var twigling := _task_ctrl.twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	result["nav_state"] = twigling.nav_ctrl.get_state() if is_instance_valid(twigling) else -1
	result["position"] = twigling.global_position if is_instance_valid(twigling) else Vector2.ZERO
	return result


# 等待唯一任务完成并从活动索引移除。
# 形参：无。
func _wait_for_task_completion() -> bool:
	for _frame: int in WAIT_FRAMES:
		if _task_ctrl.get_orders().is_empty():
			return true
		await get_tree().physics_frame
	return _expect(false, "等待搬运任务完成超时。")


# 等待第二张订单完成取货并进入 TO_TARGET。
# 形参：无。
func _wait_for_cargo_phase() -> bool:
	for _frame: int in WAIT_FRAMES:
		var orders := _task_ctrl.get_orders()
		if orders.size() == 1 and orders[0].phase == TwiglingTransferOrder.Phase.TO_TARGET:
			return true
		await get_tree().physics_frame
	return _expect(false, "等待第二张订单取货超时。")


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
