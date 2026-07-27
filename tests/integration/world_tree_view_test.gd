extends Node

# 世界树详情视图的状态刷新、升级按钮和生命周期集成测试。

# 测试使用的正式世界树详情视图场景。
const WORLD_TREE_VIEW_SCENE: PackedScene = preload("res://scenes/ui/facility/world_tree_view.tscn")


class TestWaterNetwork extends Node:
	signal network_state_changed(enabled: bool)
	signal supply_changed()
	signal reserve_changed(value: int)
	signal requests_changed()

	var minimum_water_reserve: int = 0
	var enabled: bool = false
	var waiting_count: int = 0
	var water: ItemContainerComp = null
	var capacity: int = 0

	func is_network_enabled() -> bool:
		return enabled

	func get_central_water_capacity() -> int:
		return capacity

	func get_automatic_available_amount() -> int:
		return maxi(water.get_amount(WorldTreeCtrl.WATER_ITEM_ID) - minimum_water_reserve, 0)

	func get_waiting_request_count() -> int:
		return waiting_count

	func set_minimum_water_reserve(value: int) -> SystemResult:
		minimum_water_reserve = clampi(value, 0, capacity)
		reserve_changed.emit(minimum_water_reserve)
		return SystemResult.success()

	func would_breach_minimum_reserve(central_amount: int) -> bool:
		return central_amount > 0 and water.get_amount(WorldTreeCtrl.WATER_ITEM_ID) - central_amount < minimum_water_reserve

	func cancel_automatic_request(_consumer_id: StringName) -> void:
		pass

	func set_enabled(value: bool) -> void:
		enabled = value
		network_state_changed.emit(enabled)


# 验证世界树详情视图的完整首版交互链路。形参：无。
func _ready() -> void:
	var fixture := _make_fixture()
	var ctrl := fixture.ctrl as WorldTreeCtrl
	var player_items := fixture.player_items as ItemContainerComp
	var water := fixture.water as ItemContainerComp
	var input := fixture.input as ItemContainerComp
	var view := fixture.view as WorldTreeView
	var level_label := view.get_node("StateRow/LevelLabel") as Label
	var pending_label := view.get_node("StateRow/PendingLabel") as Label
	var water_amount_label := view.get_node("WaterHeader/WaterAmountLabel") as Label
	var next_level_label := view.get_node("PageTabs/成长/NextLevelLabel") as Label
	var requirement_list := view.get_node("PageTabs/成长/RequirementList") as VBoxContainer
	var upgrade_button := view.get_node("PageTabs/成长/UpgradeButton") as Button
	var processing_view := view.get_node("PageTabs/净水/ProcessingView") as ProcessingView
	var network_section := view.get_node("WaterNetworkSection") as VBoxContainer
	var reserve_spin := view.get_node("WaterNetworkSection/ReserveRow/ReserveSpinBox") as SpinBox
	var automatic_label := view.get_node("WaterNetworkSection/AvailableRow/AutomaticAvailableLabel") as Label
	var waiting_label := view.get_node("WaterNetworkSection/WaitingRow/WaitingRequestLabel") as Label
	var network := fixture.network as TestWaterNetwork
	var catalyst_section := processing_view.get_node("StorageRow/CatalystSection") as VBoxContainer
	var feedback_messages: Array[String] = []
	view.feedback_requested.connect(func(message: String) -> void: feedback_messages.append(message))

	view.setup(ctrl, player_items)
	if not _expect(level_label.text == "世界树 Lv1", "打开视图后应该显示世界树一级。"):
		return
	if not _expect(water_amount_label.text == "0 / %d" % _get_storage_capacity(1, &"water"), "世界树一级水量应该显示配置容量。"):
		return
	if not _expect(next_level_label.text == "下一等级：Lv2", "一级世界树应该显示下一等级二级。"):
		return
	if not _expect(requirement_list.get_child_count() == 1, "一级升二级应该只显示淡水需求。"):
		return
	if not _expect(upgrade_button.visible and upgrade_button.disabled, "材料不足时升级按钮应该显示但不可用。"):
		return
	if not _expect(not network_section.visible, "水网未解锁时必须隐藏供水设置。"):
		return

	if not _expect(not catalyst_section.visible, "世界树无触媒配方时不应显示触媒区。"):
		return
	var bindings := view.get_container_bindings()
	if not _expect(bindings.size() == 2, "WorldTreeView 应该暴露污水 input 和中央水槽。"):
		return
	var input_binding := _find_binding(bindings, input)
	var water_binding := _find_binding(bindings, water)
	var bindings_valid := input_binding != null and input_binding.allow_take and input_binding.allow_put
	bindings_valid = bindings_valid and water_binding != null and water_binding.allow_take and water_binding.allow_put
	bindings_valid = bindings_valid and input_binding.quick_transfer_target and not water_binding.quick_transfer_target
	if not _expect(bindings_valid, "世界树 input 与 water 应允许存取，且只有 input 是快捷目标。"):
		return

	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 10)
	var expected_water_text := "10 / %d" % _get_storage_capacity(1, &"water")
	if not _expect(water_amount_label.text == expected_water_text, "淡水变化后视图应该立即刷新当前水量。"):
		return
	var requirements_text := _requirements_text(requirement_list)
	if not _expect(requirements_text.contains("淡水") and requirements_text.contains("10 / 10"), "升级需求应该显示世界树淡水的实时数量。"):
		return
	if not _expect(not upgrade_button.disabled, "全部资源满足后升级按钮应该可用。"):
		return

	upgrade_button.pressed.emit()
	if not _expect(ctrl.pending_upgrade_level == 2, "点击升级按钮后应该建立二级 pending。"):
		return
	if not _expect(player_items.get_amount(1003) == 1 and water.get_amount(1001) == 0, "提交升级应该只扣除淡水。"):
		return
	var pending_state_visible := pending_label.text == "将在今晚完成 Lv2" and upgrade_button.disabled
	pending_state_visible = pending_state_visible and upgrade_button.text == "等待夜晚"
	if not _expect(pending_state_visible, "提交后应该显示等待夜晚状态。"):
		return
	if not _expect(feedback_messages.size() == 1 and not feedback_messages[0].is_empty(), "升级按钮应该把执行结果交给公共面板反馈。"):
		return

	ctrl.complete_pending_upgrade()
	network.capacity = _get_storage_capacity(2, &"water")
	network.waiting_count = 2
	network.set_enabled(true)
	if not _expect(level_label.text == "世界树 Lv2", "完成升级后应该刷新世界树等级。"):
		return
	if not _expect(water_amount_label.text == "0 / %d" % _get_storage_capacity(2, &"water"), "完成升级后应该刷新水槽容量。"):
		return
	if not _expect(next_level_label.text == "已达到当前最高等级" and not upgrade_button.visible, "当前最高等级应该隐藏升级按钮。"):
		return
	water.try_add_item(1001, 6)
	reserve_spin.value = 4
	network.requests_changed.emit()
	if not _expect(
		network_section.visible
		and int(reserve_spin.value) == 4
		and automatic_label.text == "2"
		and waiting_label.text == "2",
		"水网汇总应该显示可调保留量、自动可用量和等待数。"
	):
		return

	view.teardown()
	var level_text_after_teardown := level_label.text
	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 1)
	var teardown_disconnected := level_label.text == level_text_after_teardown
	teardown_disconnected = teardown_disconnected and requirement_list.get_child_count() == 0
	if not _expect(teardown_disconnected, "teardown 后视图不能继续监听运行时变化。"):
		return

	fixture.root.free()
	print("[WorldTreeTest] world tree view passed")
	get_tree().quit(0)


# 创建使用正式配置的世界树控制器、玩家背包和详情视图。形参：无。
func _make_fixture() -> Dictionary:
	var root := Node.new()
	root.name = "WorldTreeViewFixture"

	var facility := FacilityComp.new()
	facility.name = "FacilityComp"
	facility.facility_id = WorldTreeCtrl.WORLD_TREE_FACILITY_ID
	facility.level = 1
	facility.instance_id = &"world_tree_view_test_0001"
	root.add_child(facility)

	var water := ItemContainerComp.new()
	water.name = "WaterContainer"
	root.add_child(water)
	var input := ItemContainerComp.new()
	input.name = "InputContainer"
	root.add_child(input)

	var binder := FacilityStorageBinder.new()
	binder.name = "WaterStorageBinder"
	binder.facility_comp = facility
	binder.storage_key = &"water"
	binder.container = water
	root.add_child(binder)
	var input_binder := FacilityStorageBinder.new()
	input_binder.name = "InputStorageBinder"
	input_binder.facility_comp = facility
	input_binder.storage_key = &"input"
	input_binder.container = input
	root.add_child(input_binder)

	var processing := ProcessingComp.new()
	processing.name = "ProcessingComp"
	processing.facility_comp = facility
	processing.input_container = input
	processing.output_container = water
	var network := TestWaterNetwork.new()
	network.water = water
	network.capacity = _get_storage_capacity(1, &"water")
	root.add_child(network)
	processing.water_network_ctrl = network
	root.add_child(processing)

	var ctrl := WorldTreeCtrl.new()
	ctrl.name = "WorldTreeCtrl"
	ctrl.facility_comp = facility
	ctrl.water_container = water
	ctrl.input_container = input
	ctrl.water_storage_binder = binder
	ctrl.input_storage_binder = input_binder
	ctrl.processing_comp = processing
	root.add_child(ctrl)

	var player_items := ItemContainerComp.new()
	player_items.name = "PlayerItems"
	player_items.initial_slot_count = 12
	root.add_child(player_items)

	var view := WORLD_TREE_VIEW_SCENE.instantiate() as WorldTreeView
	root.add_child(view)
	add_child(root)

	return {
		"root": root,
		"ctrl": ctrl,
		"player_items": player_items,
		"water": water,
		"input": input,
		"network": network,
		"view": view,
	}


# 按真实容器查询详情视图提供的绑定。
# bindings：当前全部绑定；container：目标容器。
func _find_binding(bindings: Array[ItemContainerBinding], container: ItemContainerComp) -> ItemContainerBinding:
	for binding: ItemContainerBinding in bindings:
		if binding.container == container:
			return binding
	return null


# 返回世界树指定等级和存储组的单槽配置容量。
# level：设施等级；storage_key：input 或 water。
func _get_storage_capacity(level: int, storage_key: StringName) -> int:
	var slot := ConfigDb.facility.get_storage_slot(WorldTreeCtrl.WORLD_TREE_FACILITY_ID, level, storage_key, 0)
	assert(slot != null, "WorldTreeViewTest：世界树存储配置缺失。")
	return slot.max_stack if slot.max_stack > 0 else ConfigDb.item.get_max_stack(slot.item_ids[0])


# 把当前全部升级需求 Label 拼接成便于断言的文本。
# requirement_list：WorldTreeView 中动态需求列表。
func _requirements_text(requirement_list: VBoxContainer) -> String:
	var lines: Array[String] = []
	for child: Node in requirement_list.get_children():
		var label := child as Label
		if label != null:
			lines.append(label.text)
	return "\n".join(lines)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件；message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
