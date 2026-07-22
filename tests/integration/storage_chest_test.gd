extends Node

# 正式储物箱的配置、视觉、地图装配、滚动和多实例独立性集成测试。

# 测试使用的正式储物箱场景。
const STORAGE_CHEST_SCENE: PackedScene = preload("res://scenes/interactables/storage_chest.tscn")

# 正式地表区域场景。
const ROOT_SURFACE_SCENE: PackedScene = preload("res://scenes/world/root_surface/root_surface_formal.tscn")

# 正式储物详情视图场景。
const STORAGE_VIEW_SCENE: PackedScene = preload("res://scenes/ui/facility/storage_view.tscn")

# 正式储物箱应该加载的公共储物详情场景路径。
const STORAGE_VIEW_PATH: String = "res://scenes/ui/facility/storage_view.tscn"

# 当前设施目录中个人储物根囊的稳定 ID。
const STORAGE_FACILITY_ID: int = 11002


# 验证正式储物箱的配置、静态场景、地图登记和运行时第二实例合同。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在储物箱测试前完成加载。"):
		return
	if not _test_config_contract():
		return

	var chest := STORAGE_CHEST_SCENE.instantiate() as Node2D
	if not _expect(chest != null and chest.name == &"StorageChest", "正式储物箱场景应该以 StorageChest Node2D 为根。"):
		return
	if not _test_visual_and_collision(chest):
		chest.free()
		return
	if not _test_facility_components(chest):
		chest.free()
		return
	chest.free()

	if not _test_formal_region_contract():
		return
	if not await _test_runtime_instances_and_scrolling():
		return

	print("[WorldTreeTest] storage chest passed")
	get_tree().quit(0)


# 验证目录、storage 槽位和 OPEN 交互配置能够驱动正式箱子。
# 形参：无。
func _test_config_contract() -> bool:
	if not _expect(ConfigDb.facility.get_facility(STORAGE_FACILITY_ID) != null, "设施目录应该包含正式储物箱身份。"):
		return false

	var slot_infos := ConfigDb.facility.get_storage_slots(STORAGE_FACILITY_ID, 1, &"storage")
	if not _expect(not slot_infos.is_empty(), "正式储物箱 Lv1 应该具有 storage 槽位配置。"):
		return false
	for slot_index in slot_infos.size():
		if not _expect(slot_infos[slot_index].slot_id == slot_index, "储物箱 slot_id 应该从 0 开始连续排列。"):
			return false

	var interact_info := ConfigDb.interaction.get_interact_info(
		STORAGE_FACILITY_ID,
		&"main",
		GlobalConfig.InteractCmd.PRIMARY
	)
	var has_open := interact_info != null and interact_info.action == GlobalConfig.InteractAct.OPEN
	return _expect(has_open and not interact_info.prompt.is_empty(), "正式储物箱应该配置 main/PRIMARY/OPEN 和提示。")


# 验证 32x32 底部中心视觉和相互独立的实体、交互碰撞。
# chest：尚未进入场景树的正式储物箱实例。
func _test_visual_and_collision(chest: Node2D) -> bool:
	var sprite := chest.get_node("PlaceholderSprite") as Sprite2D
	if not _expect(sprite != null and sprite.texture != null, "储物箱应该具有占位视觉。"):
		return false
	if not _expect(sprite.texture.get_size() == Vector2(32, 32), "储物箱占位图应该是 32x32。"):
		return false
	if not _expect(sprite.offset == Vector2(0, -16), "储物箱视觉应该使用底部中心 offset。"):
		return false

	var solid_body := chest.get_node("SolidBody") as StaticBody2D
	var body_shape := chest.get_node("SolidBody/BodyShape") as CollisionShape2D
	var interactable := chest.get_node("MainInteractable") as InteractableComp
	var interaction_shape := chest.get_node("MainInteractable/InteractionShape") as CollisionShape2D
	if not _expect(solid_body != null and body_shape.shape is RectangleShape2D, "储物箱应该具有独立实体碰撞。"):
		return false
	if not _expect(interactable != null and interaction_shape.shape is CircleShape2D, "储物箱应该具有独立交互范围。"):
		return false
	if not _expect((body_shape.shape as RectangleShape2D).size == Vector2(24, 12), "储物箱实体碰撞应该约为 24x12。"):
		return false
	return _expect((interaction_shape.shape as CircleShape2D).radius == 36.0, "储物箱交互半径应该为 36。")


# 验证设施身份、单容器 Binder、公共详情和存档引用。
# chest：尚未进入场景树的正式储物箱实例。
func _test_facility_components(chest: Node2D) -> bool:
	var facility := chest.get_node("FacilityComp") as FacilityComp
	var container := chest.get_node("StorageContainer") as ItemContainerComp
	var binder := chest.get_node("StorageBinder") as FacilityStorageBinder
	var work_point := chest.get_node("StorageWorkPoint") as WorkPointComp
	var ui_comp := chest.get_node("FacilityUiComp") as FacilityUiComp
	var save_comp := chest.get_node("FacilitySaveComp") as FacilitySaveComp
	var interactable := chest.get_node("MainInteractable") as InteractableComp
	if not _expect(facility.facility_id == STORAGE_FACILITY_ID and facility.level == 1, "储物箱应该使用目录身份并从 Lv1 开始。"):
		return false
	if not _expect(facility.instance_id == &"facility_11002_0001", "首个储物箱应该具有稳定实例 ID。"):
		return false
	if not _expect(binder.storage_key == &"storage" and binder.container == container, "StorageBinder 应该绑定唯一 storage 容器。"):
		return false
	if not _expect(binder.facility_comp == facility, "StorageBinder 应该属于同一 FacilityComp。"):
		return false
	if not _expect(binder.work_point == work_point and binder.can_serve_transfer(), "StorageBinder 应显式引用 WorkPoint。"):
		return false
	if not _expect(work_point.access_capacity == 2 and work_point.waiting_capacity == 2, "储物箱应提供双工位队列。"):
		return false
	if not _expect(ui_comp.detail_target == binder, "FacilityUiComp 应该把 StorageBinder 作为详情目标。"):
		return false
	if not _expect(ui_comp.detail_scene.resource_path == STORAGE_VIEW_PATH, "FacilityUiComp 应该加载 StorageView。"):
		return false
	if not _expect(save_comp.storage_binders == [binder] and save_comp.processing_comp == null, "存档组件应该只登记 storage。"):
		return false
	if not _expect(interactable.source_comp == facility and interactable.action_target == ui_comp, "主交互应该路由到公共设施 UI。"):
		return false
	if not _expect(chest.get_node_or_null("ProcessingComp") == null, "普通储物箱不应该包含 ProcessingComp。"):
		return false
	return _expect(chest.get_node_or_null("FacilityRepairComp") == null, "首版储物箱不应该包含 FacilityRepairComp。")


# 验证首个箱子的地图位置、存档登记和区域内设施 instance_id 唯一性。
# 形参：无。
func _test_formal_region_contract() -> bool:
	var region := ROOT_SURFACE_SCENE.instantiate() as RegionCtrl
	if not _expect(region != null, "正式地表应该能够实例化。"):
		return false

	var chest := region.get_node_or_null("Interactables/StorageChest01") as Node2D
	if not _expect(chest != null and chest.position == Vector2(640, 640), "正式地表应该在约定位置放置 StorageChest01。"):
		region.free()
		return false

	var chest_save := chest.get_node("FacilitySaveComp") as FacilitySaveComp
	var region_save := region.get_node("RegionSaveCtrl") as RegionSaveCtrl
	if not _expect(region_save.facilities.has(chest_save), "StorageChest01 必须显式登记到 RegionSaveCtrl。"):
		region.free()
		return false

	var instance_ids: Dictionary[StringName, bool] = {}
	for facility: FacilitySaveComp in region_save.facilities:
		var instance_id := facility.get_facility_instance_id()
		if not _expect(not instance_id.is_empty() and not instance_ids.has(instance_id), "区域设施 instance_id 必须非空且唯一。"):
			region.free()
			return false
		instance_ids[instance_id] = true

	region.free()
	return true


# 验证两个同类型箱子按当前配置初始化、独立保存物品，并让超量槽位在 StorageView 中滚动。
# 形参：无。
func _test_runtime_instances_and_scrolling() -> bool:
	var first := STORAGE_CHEST_SCENE.instantiate() as Node2D
	var second := STORAGE_CHEST_SCENE.instantiate() as Node2D
	(second.get_node("FacilityComp") as FacilityComp).instance_id = &"facility_11002_0002"
	add_child(first)
	add_child(second)

	var configured_slots := ConfigDb.facility.get_storage_slots(STORAGE_FACILITY_ID, 1, &"storage")
	var first_container := first.get_node("StorageContainer") as ItemContainerComp
	var second_container := second.get_node("StorageContainer") as ItemContainerComp
	if not _expect(first_container.get_slot_count() == configured_slots.size(), "首个箱子应该应用当前配置槽位数。"):
		first.free()
		second.free()
		return false
	if not _expect(second_container.get_slot_count() == configured_slots.size(), "第二个箱子应该复用当前配置槽位数。"):
		first.free()
		second.free()
		return false
	if not _expect(first_container.try_add_item(1000, 3), "首个箱子应该能够存入配置允许的物品。"):
		first.free()
		second.free()
		return false
	if not _expect(second_container.get_total_amount() == 0, "同类型第二个箱子必须保持独立库存。"):
		first.free()
		second.free()
		return false

	var view := STORAGE_VIEW_SCENE.instantiate() as StorageView
	add_child(view)
	view.setup(first.get_node("StorageBinder"), null)
	await get_tree().process_frame
	var slots_scroll := view.get_node("StorageContainerView/SlotsPanel/SlotsMargin/SlotsScroll") as ScrollContainer
	var slots_grid := slots_scroll.get_node("SlotsGrid") as GridContainer
	if not _expect(slots_grid.get_child_count() == configured_slots.size(), "StorageView 应该显示当前配置的全部槽位。"):
		view.free()
		first.free()
		second.free()
		return false
	var should_scroll := configured_slots.size() > 18
	if not _expect(slots_scroll.get_v_scroll_bar().visible == should_scroll, "StorageView 应按三行可见高度决定纵向滚动。"):
		view.free()
		first.free()
		second.free()
		return false

	view.teardown()
	view.free()
	first.free()
	second.free()
	return true


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
