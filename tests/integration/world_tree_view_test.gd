extends Node

# 世界树详情视图的状态刷新、升级按钮和生命周期集成测试。

# 测试使用的正式世界树详情视图场景。
const WORLD_TREE_VIEW_SCENE: PackedScene = preload("res://scenes/ui/facility/world_tree_view.tscn")


# 验证世界树详情视图的完整首版交互链路。形参：无。
func _ready() -> void:
	var fixture := _make_fixture()
	var controller := fixture.controller as WorldTreeController
	var player_items := fixture.player_items as ItemContainerComp
	var water := fixture.water as ItemContainerComp
	var view := fixture.view as WorldTreeView
	var level_label := view.get_node("StateRow/LevelLabel") as Label
	var pending_label := view.get_node("StateRow/PendingLabel") as Label
	var water_amount_label := view.get_node("WaterHeader/WaterAmountLabel") as Label
	var next_level_label := view.get_node("NextLevelLabel") as Label
	var requirement_list := view.get_node("RequirementList") as VBoxContainer
	var upgrade_button := view.get_node("UpgradeButton") as Button
	var feedback_messages: Array[String] = []
	view.feedback_requested.connect(func(message: String) -> void: feedback_messages.append(message))

	view.setup(controller, player_items)
	if not _expect(level_label.text == "世界树 Lv1", "打开视图后应该显示世界树一级。"):
		return
	if not _expect(water_amount_label.text == "0 / 40", "世界树一级水量应该显示为 0 / 40。"):
		return
	if not _expect(next_level_label.text == "下一等级：Lv2", "一级世界树应该显示下一等级二级。"):
		return
	if not _expect(requirement_list.get_child_count() == 2, "一级升二级应该显示两种升级需求。"):
		return
	if not _expect(upgrade_button.visible and upgrade_button.disabled, "材料不足时升级按钮应该显示但不可用。"):
		return

	var bindings := view.get_container_bindings()
	if not _expect(bindings.size() == 1, "WorldTreeView 应该只暴露中央淡水槽。"):
		return
	var binding := bindings[0]
	if not _expect(binding.container == water and binding.allow_take and binding.allow_put and binding.quick_deposit_target, "世界树水槽应该允许存取并作为快捷投入目标。"):
		return

	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 10)
	if not _expect(water_amount_label.text == "10 / 40", "淡水变化后视图应该立即刷新当前水量。"):
		return
	if not _expect(_requirements_text(requirement_list).contains("1 / 1") and _requirements_text(requirement_list).contains("10 / 10"), "升级需求应该显示玩家材料和世界树淡水的实时数量。"):
		return
	if not _expect(not upgrade_button.disabled, "全部资源满足后升级按钮应该可用。"):
		return

	upgrade_button.pressed.emit()
	if not _expect(controller.pending_upgrade_level == 2, "点击升级按钮后应该建立二级 pending。"):
		return
	if not _expect(player_items.get_amount(1003) == 0 and water.get_amount(1001) == 0, "提交升级应该立即扣除生命芽和淡水。"):
		return
	if not _expect(pending_label.text == "将在今晚完成 Lv2" and upgrade_button.disabled and upgrade_button.text == "等待夜晚", "提交后应该显示等待夜晚状态。"):
		return
	if not _expect(feedback_messages.size() == 1 and not feedback_messages[0].is_empty(), "升级按钮应该把执行结果交给公共面板反馈。"):
		return

	controller.complete_pending_upgrade()
	if not _expect(level_label.text == "世界树 Lv2" and water_amount_label.text == "0 / 80", "完成升级后应该刷新等级和八十容量。"):
		return
	if not _expect(next_level_label.text == "已达到当前最高等级" and not upgrade_button.visible, "当前最高等级应该隐藏升级按钮。"):
		return

	view.teardown()
	var level_text_after_teardown := level_label.text
	player_items.try_add_item(1003, 1)
	water.try_add_item(1001, 1)
	if not _expect(level_label.text == level_text_after_teardown and requirement_list.get_child_count() == 0, "teardown 后视图不能继续监听运行时变化。"):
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
	facility.facility_id = WorldTreeController.WORLD_TREE_FACILITY_ID
	facility.level = 1
	facility.instance_id = &"world_tree_view_test_0001"
	root.add_child(facility)

	var water := ItemContainerComp.new()
	water.name = "WaterContainer"
	root.add_child(water)

	var binder := FacilityStorageBinder.new()
	binder.name = "WaterStorageBinder"
	binder.facility_comp = facility
	binder.storage_key = &"water"
	binder.container = water
	root.add_child(binder)

	var controller := WorldTreeController.new()
	controller.name = "WorldTreeController"
	controller.facility_comp = facility
	controller.water_container = water
	controller.water_storage_binder = binder
	root.add_child(controller)

	var player_items := ItemContainerComp.new()
	player_items.name = "PlayerItems"
	player_items.initial_slot_count = 12
	root.add_child(player_items)

	var view := WORLD_TREE_VIEW_SCENE.instantiate() as WorldTreeView
	root.add_child(view)
	add_child(root)

	return {
		"root": root,
		"controller": controller,
		"player_items": player_items,
		"water": water,
		"view": view,
	}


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
