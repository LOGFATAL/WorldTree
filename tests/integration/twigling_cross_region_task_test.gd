extends Node

# WT-042 稳定区域路线、正式 RegionActor 旅行和跨区域搬运专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const STORAGE_CHEST_SCENE := preload("res://scenes/interactables/storage_chest.tscn")
const WAIT_FRAMES := 1800

# 正式 RegionActor 旅行完成次数。
var _travel_completed_count: int = 0


# 从 inactive 巢庭搬运污水到 active 地表箱，并验证唯一正式旅行入口。
# 形参：无。
func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var initialization := host.initialize_new_session(42002)
	if not _expect(initialization.succeeded, "跨区域测试应该初始化新会话：%s" % initialization.message):
		return
	var nest := host.get_registered_region(&"twigling_nest")
	var root := host.get_registered_region(&"root_surface")
	var source := _add_storage_chest(nest, &"facility_11002_wt042_cross", Vector2(352, 400))
	var registry := main.get_node("ServicesRoot/FacilityRegistryCtrl") as FacilityRegistryCtrl
	if not _expect(
		registry.register_facility(nest, source.get_node("FacilityComp") as FacilityComp).succeeded,
		"跨区域动态来源箱应该显式登记。"
	):
		return
	var source_container := source.get_node("StorageContainer") as ItemContainerComp
	var target_container := root.get_node("Interactables/StorageChest01/StorageContainer") as ItemContainerComp
	if not _expect(source_container.try_add_item(1000, 3), "跨区域来源箱应该写入污水。"):
		return
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var twigling := _create_twigling(roster, nest, Vector2(400, 336))
	if not _expect(is_instance_valid(twigling), "跨区域测试应该创建小人。"):
		return
	var route: Array[TravelComp] = host.get_region_route(&"twigling_nest", &"root_surface")
	if not _expect(route.size() == 1, "巢庭到地表应该只有一段正式路线。"):
		return
	if not _expect(route[0].get_stable_instance_id() == &"travel_point_0005", "路线必须选择巢庭正式出口。"):
		return
	host.region_actor_travel_completed.connect(_on_region_actor_travel_completed)
	var request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT,
		_build_endpoint("twigling_nest", "facility_11002_wt042_cross"),
		_build_endpoint("root_surface", "facility_11002_0001"),
		1000,
		2,
		2
	)
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var post_result := task_ctrl.try_post_request(request)
	if not _expect(post_result.succeeded, "跨区域搬运需求应该发布成功：%s" % post_result.message):
		return
	if not await _wait_for_delivery(twigling, source_container, target_container, task_ctrl):
		return
	if not _expect(_travel_completed_count == 1, "跨区域订单应该只提交一次正式区域旅行。"):
		return
	if not _expect(twigling.get_region_id() == &"root_surface", "交货后小人应该属于地表区域。"):
		return
	if not _expect(twigling.is_high_fidelity_active(), "进入玩家当前区域后应该恢复高精度。"):
		return
	if not _expect(twigling.inventory.get_total_amount() == 0, "跨区域交货后小人 Inventory 应该为空。"):
		return
	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-042 cross region task passed")
	get_tree().quit(0)


# 在巢庭动态加入测试来源箱。
# region：巢庭区域；instance_id：测试设施实例 ID；position_value：区域局部坐标。
func _add_storage_chest(region: RegionCtrl, instance_id: StringName, position_value: Vector2) -> Node2D:
	var chest := STORAGE_CHEST_SCENE.instantiate() as Node2D
	(chest.get_node("FacilityComp") as FacilityComp).instance_id = instance_id
	(chest.get_node("NavigationBlockerComp") as NavigationBlockerComp).blocking_enabled = false
	chest.position = position_value
	region.get_node("Interactables").add_child(chest)
	region.region_save_ctrl.facilities.append(chest.get_node("FacilitySaveComp") as FacilitySaveComp)
	return chest


# 在 inactive 巢庭创建一只正式采集型小人。
# roster/region：正式所有者；position_value：区域局部出生位置。
func _create_twigling(roster: TwiglingRosterCtrl, region: RegionCtrl, position_value: Vector2) -> TwiglingCtrl:
	var marker := Marker2D.new()
	marker.name = "CrossRegionTaskSpawn"
	marker.position = position_value
	region.actors.add_child(marker)
	var result := roster.try_create_twigling(30000, marker)
	return result.changes.get("twigling") as TwiglingCtrl if result.succeeded else null


# 建立测试使用的精确设施存储端点。
# region_id/facility_instance_id：稳定区域和设施实例身份。
func _build_endpoint(region_id: String, facility_instance_id: String) -> Dictionary:
	return {"region_id": region_id, "facility_instance_id": facility_instance_id, "storage_key": "storage"}


# 等待跨区域订单完成真实旅行和目标交付。
# twigling：执行者；target：地表目标容器。
func _wait_for_delivery(
	twigling: TwiglingCtrl,
	source: ItemContainerComp,
	target: ItemContainerComp,
	task_ctrl: TwiglingTaskCtrl
) -> bool:
	for _frame: int in WAIT_FRAMES:
		if twigling.get_region_id() == &"root_surface" and target.get_amount(1000) >= 2:
			return true
		await get_tree().process_frame
	var orders := task_ctrl.get_orders()
	var order_text := "none"
	var path_message := "order_missing"
	if not orders.is_empty():
		var order := orders[0] as TwiglingTransferOrder
		order_text = "status=%d phase=%d wait=%d cargo=%d" % [
			order.status, order.phase, order.wait_reason, order.cargo_amount
		]
		var work_point := target.get_parent().get_node("StorageWorkPoint") as WorkPointComp
		var navigation_target := work_point.get_navigation_target(order.order_id)
		path_message = "target_missing"
		if is_instance_valid(navigation_target):
			var path_result := twigling.get_region_ctrl().region_navigation_ctrl.build_path(twigling, navigation_target)
			path_message = "%s actor=%s target=%s" % [
				path_result.message, twigling.global_position, navigation_target.global_position
			]
	var message := "跨区域搬运等待超时：region=%s nav=%d source=%d target=%d %s path=%s" % [
		twigling.get_region_id(),
		twigling.nav_ctrl.get_state(),
		source.get_amount(1000),
		target.get_amount(1000),
		order_text,
		path_message,
	]
	return _expect(false, message)


# 统计由 RegionHostCtrl 正式提交的区域角色旅行。
# _actor/_source/_destination：正式旅行信号参数。
func _on_region_actor_travel_completed(
	_actor: RegionActorCtrl,
	_source: StringName,
	_destination: StringName
) -> void:
	_travel_completed_count += 1


# 验证测试条件，失败时结束当前 Godot 进程。
# condition：必须满足的条件；message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
