extends Node

# WT-042 非当前区域固定步、真实位置和同区域搬运专项测试。

const MAIN_SCENE := preload("res://scenes/app/main.tscn")
const STORAGE_CHEST_SCENE := preload("res://scenes/interactables/storage_chest.tscn")
const WAIT_FRAMES := 1200


# 在 inactive 巢庭发布同区域搬运需求，并等待 TaskCtrl 固定步完成真实交货。
# 形参：无。
func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	await get_tree().process_frame
	var host := main.get_node("WorldRoot/RegionHost") as RegionHostCtrl
	var initialization := host.initialize_new_session(42001)
	if not _expect(initialization.succeeded, "WT-042 测试应该初始化新会话：%s" % initialization.message):
		return
	var nest := host.get_registered_region(&"twigling_nest")
	if not _expect(is_instance_valid(nest) and not nest.is_region_active(), "巢庭应该保持 inactive。"):
		return
	var source := _add_storage_chest(nest, &"facility_11002_wt042_source", Vector2(320, 400))
	var target := _add_storage_chest(nest, &"facility_11002_wt042_target", Vector2(704, 400))
	var registry := main.get_node("ServicesRoot/FacilityRegistryCtrl") as FacilityRegistryCtrl
	if not _expect(
		registry.register_facility(nest, source.get_node("FacilityComp") as FacilityComp).succeeded
		and registry.register_facility(nest, target.get_node("FacilityComp") as FacilityComp).succeeded,
		"inactive 动态储物箱应该显式登记。"
	):
		return
	if not _expect(is_instance_valid(source) and is_instance_valid(target), "测试箱子应该完成动态装配。"):
		return
	var source_container := source.get_node("StorageContainer") as ItemContainerComp
	var target_container := target.get_node("StorageContainer") as ItemContainerComp
	if not _expect(source_container.try_add_item(1000, 4), "测试来源箱应该写入污水。"):
		return
	var roster := main.get_node("ServicesRoot/TwiglingRosterCtrl") as TwiglingRosterCtrl
	var twigling := _create_twigling(roster, nest, Vector2(400, 336))
	if not _expect(is_instance_valid(twigling) and not twigling.is_high_fidelity_active(), "测试小人应该位于 inactive 巢庭。"):
		return
	var start_position := twigling.global_position
	var request := TwiglingTransferRequest.new().setup(
		TwiglingWorkRequest.Mode.ONE_SHOT,
		_build_endpoint("twigling_nest", "facility_11002_wt042_source"),
		_build_endpoint("twigling_nest", "facility_11002_wt042_target"),
		1000,
		2,
		2
	)
	var task_ctrl := main.get_node("ServicesRoot/TwiglingTaskCtrl") as TwiglingTaskCtrl
	var post_result := task_ctrl.try_post_request(request)
	if not _expect(post_result.succeeded, "inactive 搬运需求应该发布成功：%s" % post_result.message):
		return
	if not await _wait_for_amount(target_container, 1000, 2):
		return
	if not _expect(twigling.get_region_id() == &"twigling_nest", "同区域离屏任务不能改变小人区域。"):
		return
	if not _expect(not twigling.global_position.is_equal_approx(start_position), "inactive 固定步必须推进真实位置。"):
		return
	if not _expect(twigling.inventory.get_total_amount() == 0, "离屏交货完成后小人 Inventory 应该为空。"):
		return
	main.queue_free()
	await get_tree().process_frame
	print("[WorldTreeTest] WT-042 inactive task passed")
	get_tree().quit(0)


# 在指定区域动态加入一个不占导航格的正式存储箱。
# region：目标区域；instance_id：测试设施实例 ID；position_value：区域局部坐标。
func _add_storage_chest(region: RegionCtrl, instance_id: StringName, position_value: Vector2) -> Node2D:
	var chest := STORAGE_CHEST_SCENE.instantiate() as Node2D
	(chest.get_node("FacilityComp") as FacilityComp).instance_id = instance_id
	(chest.get_node("NavigationBlockerComp") as NavigationBlockerComp).blocking_enabled = false
	chest.position = position_value
	region.get_node("Interactables").add_child(chest)
	region.region_save_ctrl.facilities.append(chest.get_node("FacilitySaveComp") as FacilitySaveComp)
	return chest


# 在指定区域创建一只正式采集型小人。
# roster/region：正式所有者；position_value：区域局部出生位置。
func _create_twigling(roster: TwiglingRosterCtrl, region: RegionCtrl, position_value: Vector2) -> TwiglingCtrl:
	var marker := Marker2D.new()
	marker.name = "InactiveTaskSpawn"
	marker.position = position_value
	region.actors.add_child(marker)
	var result := roster.try_create_twigling(30000, marker)
	return result.changes.get("twigling") as TwiglingCtrl if result.succeeded else null


# 建立测试使用的精确设施存储端点。
# region_id/facility_instance_id：稳定区域和设施实例身份。
func _build_endpoint(region_id: String, facility_instance_id: String) -> Dictionary:
	return {"region_id": region_id, "facility_instance_id": facility_instance_id, "storage_key": "storage"}


# 等待目标容器达到指定数量。
# container/item_id/amount：目标容器和数量。
func _wait_for_amount(container: ItemContainerComp, item_id: int, amount: int) -> bool:
	for _frame: int in WAIT_FRAMES:
		if container.get_amount(item_id) >= amount:
			return true
		await get_tree().process_frame
	return _expect(false, "inactive 搬运等待超时。")


# 验证测试条件，失败时结束当前 Godot 进程。
# condition：必须满足的条件；message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
