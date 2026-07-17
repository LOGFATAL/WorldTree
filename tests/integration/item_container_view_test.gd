extends Node

# 通用物品容器视图的动态格子、刷新与鼠标输入转发集成测试。

# 测试使用的通用容器视图场景。
const ITEM_CONTAINER_VIEW_SCENE: PackedScene = preload("res://scenes/ui/components/item_container_view.tscn")

# 测试期间记录的最后一次输入容器。
var _clicked_container: ItemContainerComp = null

# 测试期间记录的最后一次输入槽位 ID。
var _clicked_slot_id: int = -1

# 测试期间记录的最后一次鼠标按键。
var _clicked_button_index: int = 0

# 测试期间记录的最后一次 Ctrl 状态。
var _clicked_with_ctrl: bool = false

# 测试期间记录的最后一次 Shift 状态。
var _clicked_with_shift: bool = false

# 测试期间收到的槽位输入次数。
var _click_count: int = 0


# 创建容器并验证 ItemContainerView 的刷新、滚动和输入转发链路。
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
	view.slot_clicked.connect(_on_slot_clicked)
	add_child(view)
	view.bind_container(container)

	var slots_scroll := view.get_node("SlotsPanel/SlotsMargin/SlotsScroll") as ScrollContainer
	var slots_grid := view.get_node("SlotsPanel/SlotsMargin/SlotsScroll/SlotsGrid") as GridContainer
	var count_label := view.get_node("Header/CountLabel") as Label
	await get_tree().process_frame
	if not _expect(slots_grid.get_child_count() == 3, "绑定三格容器后应该生成三个格子视图。"):
		return
	if not _expect(count_label.text == "0 / 3", "空容器的格子计数应该是 0 / 3。"):
		return
	if not _expect(slots_scroll.custom_minimum_size.y == 132.0, "两行视图应该保持 132 像素滚动内容高度。"):
		return
	if not _expect(not slots_scroll.get_v_scroll_bar().visible, "三格容器不应该显示纵向滚动条。"):
		return
	if not _expect(not slots_scroll.get_h_scroll_bar().visible, "容器视图必须关闭横向滚动条。"):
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

	var click_event := InputEventMouseButton.new()
	click_event.button_index = MOUSE_BUTTON_LEFT
	click_event.pressed = true
	click_event.ctrl_pressed = true
	click_event.shift_pressed = true
	first_slot._gui_input(click_event)
	if not _expect(_clicked_container == container and _clicked_slot_id == 0, "槽位输入信号应该携带容器与 slot_id。"):
		return
	var modifiers_preserved := _clicked_with_ctrl and _clicked_with_shift
	if not _expect(_clicked_button_index == MOUSE_BUTTON_LEFT and modifiers_preserved, "槽位输入信号应该保留按键和修饰键状态。"):
		return

	var double_click_event := InputEventMouseButton.new()
	double_click_event.button_index = MOUSE_BUTTON_LEFT
	double_click_event.pressed = true
	double_click_event.double_click = true
	first_slot._gui_input(double_click_event)
	if not _expect(_click_count == 2, "快速点击的第二次按下仍应该产生槽位操作。"):
		return

	if not _expect(container.expand_slots(1), "测试容器应该能够扩容一个格子。"):
		return
	if not _expect(slots_grid.get_child_count() == 4, "扩容后应该重建为四个格子视图。"):
		return
	if not _expect(count_label.text == "2 / 4", "扩容后计数应该更新为 2 / 4。"):
		return

	if not _expect(container.expand_slots(16), "测试容器应该能够扩容到二十个格子。"):
		return
	await get_tree().process_frame
	if not _expect(slots_scroll.get_v_scroll_bar().visible, "超过两行后应该显示纵向滚动条。"):
		return

	slots_scroll.scroll_vertical = 68
	var previous_scroll := slots_scroll.scroll_vertical
	if not _expect(container.try_add_item(1000, 1), "滚动位置测试应该能够改变普通槽位内容。"):
		return
	if not _expect(slots_scroll.scroll_vertical == previous_scroll, "普通 slot_changed 不应该改变滚动位置。"):
		return

	if not _expect(container.expand_slots(1), "滚动位置测试应该能够再次扩容。"):
		return
	await get_tree().process_frame
	if not _expect(slots_scroll.scroll_vertical == previous_scroll, "slot_count_changed 重建后应该保留合法滚动位置。"):
		return

	view.bind_container(container)
	await get_tree().process_frame
	if not _expect(slots_scroll.scroll_vertical == 0, "重新绑定容器时应该回到顶部。"):
		return

	view.unbind_container()
	if not _expect(slots_grid.get_child_count() == 0 and count_label.text == "0 / 0", "解绑后应该清空格子与计数。"):
		return
	if not _expect(slots_scroll.scroll_vertical == 0, "解绑后应该清空滚动位置。"):
		return

	print("[WorldTreeTest] item container view passed")
	get_tree().quit(0)


# 记录 ItemContainerView 转发的槽位输入信息。
# container：发出输入的视图所绑定的真实容器。
# slot_id：被点击槽位的稳定 ID。
# button_index：触发输入的鼠标按键。
# ctrl_pressed：触发时是否按住 Ctrl。
# shift_pressed：触发时是否按住 Shift。
func _on_slot_clicked(
	container: ItemContainerComp, slot_id: int, button_index: int, ctrl_pressed: bool, shift_pressed: bool
) -> void:
	_clicked_container = container
	_clicked_slot_id = slot_id
	_clicked_button_index = button_index
	_clicked_with_ctrl = ctrl_pressed
	_clicked_with_shift = shift_pressed
	_click_count += 1


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
