extends Node

# 通用物品容器视图的动态格子、刷新与选择信号集成测试。

# 测试使用的通用容器视图场景。
const ITEM_CONTAINER_VIEW_SCENE: PackedScene = preload("res://scenes/ui/components/item_container_view.tscn")

# 测试期间记录的最后一次选择容器。
var _selected_container: ItemContainerComp = null

# 测试期间记录的最后一次选择格子 ID。
var _selected_slot_id: int = -1


# 创建三格容器并验证 ItemContainerView 的完整刷新链路。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在容器视图测试前完成加载。"):
		return

	var container := ItemContainerComp.new()
	container.initial_slot_count = 3
	add_child(container)

	var view := ITEM_CONTAINER_VIEW_SCENE.instantiate() as ItemContainerView
	if not _expect(view != null, "ItemContainerView 场景应该能够实例化。"):
		return
	view.slot_selected.connect(_on_slot_selected)
	add_child(view)
	view.bind_container(container)

	var slots_grid := view.get_node("SlotsPanel/SlotsMargin/SlotsGrid") as GridContainer
	var count_label := view.get_node("Header/CountLabel") as Label
	if not _expect(slots_grid.get_child_count() == 3, "绑定三格容器后应该生成三个格子视图。"):
		return
	if not _expect(count_label.text == "0 / 3", "空容器的格子计数应该是 0 / 3。"):
		return

	if not _expect(container.try_add_item(1000, 50), "测试容器应该能够加入 50 份污水。"):
		return
	var first_slot := slots_grid.get_child(0) as ItemSlotView
	var second_slot := slots_grid.get_child(1) as ItemSlotView
	if not _expect(first_slot.get_node("ItemNameLabel").text == "污水", "第一格应该显示污水名称。"):
		return
	if not _expect(first_slot.get_node("AmountLabel").text == "40", "第一格应该显示满堆数量 40。"):
		return
	if not _expect(second_slot.get_node("AmountLabel").text == "10", "第二格应该显示剩余数量 10。"):
		return
	if not _expect(count_label.text == "2 / 3", "使用两个格子后计数应该是 2 / 3。"):
		return

	first_slot.pressed.emit()
	if not _expect(view.get_selected_slot_id() == 0, "点击第一格后视图应该保存 slot_id 0。"):
		return
	if not _expect(_selected_container == container and _selected_slot_id == 0, "选择信号应该携带容器与 slot_id。"):
		return

	if not _expect(container.expand_slots(1), "测试容器应该能够扩容一个格子。"):
		return
	if not _expect(slots_grid.get_child_count() == 4, "扩容后应该重建为四个格子视图。"):
		return
	if not _expect(count_label.text == "2 / 4", "扩容后计数应该更新为 2 / 4。"):
		return

	view.unbind_container()
	if not _expect(slots_grid.get_child_count() == 0 and count_label.text == "0 / 0", "解绑后应该清空格子与计数。"):
		return

	print("[WorldTreeTest] item container view passed")
	get_tree().quit(0)


# 记录 ItemContainerView 发出的选择信息。
# container：发出选择的视图所绑定的真实容器。
# slot_id：被选择格子的稳定 ID。
func _on_slot_selected(container: ItemContainerComp, slot_id: int) -> void:
	_selected_container = container
	_selected_slot_id = slot_id


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
