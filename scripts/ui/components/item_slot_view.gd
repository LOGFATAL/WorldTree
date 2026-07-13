extends Button
class_name ItemSlotView


# 当前槽位收到鼠标输入时发出。
# slot_id：槽位在所属容器中的稳定 ID。
# button_index：触发输入的鼠标按键。
# ctrl_pressed：触发时是否按住 Ctrl。
# shift_pressed：触发时是否按住 Shift。
signal slot_clicked(
	slot_id: int,
	button_index: int,
	ctrl_pressed: bool,
	shift_pressed: bool
)


# 显示物品图标的节点；当前没有正式图标资源。
@onready var _item_icon: TextureRect = $ItemIcon

# 没有正式图标时显示物品名称的节点。
@onready var _item_name_label: Label = $ItemNameLabel

# 显示当前堆叠数量的节点。
@onready var _amount_label: Label = $AmountLabel

# 当前视图绑定的稳定格子 ID；-1 表示尚未绑定。
var slot_id: int = -1


# 节点就绪时显示空槽状态。
# 形参：无。
func _ready() -> void:
	_show_empty()


# 首次绑定一个运行时格子。
# slot_id_value：格子在容器中的稳定 ID。
# stack：格子当前保存的物品；null 表示空槽。
func setup(slot_id_value: int, stack: ItemStack) -> void:
	assert(slot_id_value >= 0, "ItemSlotView：slot_id 不能小于零。")
	slot_id = slot_id_value
	refresh(stack)


# 根据最新物品堆刷新显示，不改变当前 slot_id。
# stack：格子最新的物品数据；null 表示空槽。
func refresh(stack: ItemStack) -> void:
	if stack == null:
		_show_empty()
		return

	assert(stack.is_valid(), "ItemSlotView：不能显示无效物品堆。")
	var display_name := ConfigDb.item.get_display_name(stack.item_id)
	assert(not display_name.is_empty(), "ItemSlotView：物品缺少显示名称。")

	_item_icon.texture = null
	_item_icon.visible = false
	_item_name_label.text = display_name
	_item_name_label.visible = true
	_amount_label.text = str(stack.amount)
	tooltip_text = "%s × %d" % [display_name, stack.amount]


# 清空显示内容，但保留已经绑定的 slot_id。
# 形参：无。
func _show_empty() -> void:
	_item_icon.texture = null
	_item_icon.visible = false
	_item_name_label.text = ""
	_item_name_label.visible = true
	_amount_label.text = ""
	tooltip_text = "空槽位"


# 接收当前槽位范围内的鼠标输入，并上报按键和修饰键状态。
# event：Godot 传入的当前 GUI 输入事件。
func _gui_input(event: InputEvent) -> void:
	var mouse_event := event as InputEventMouseButton
	if mouse_event == null or not mouse_event.pressed:
		return
	if mouse_event.double_click:
		return
	if mouse_event.button_index != MOUSE_BUTTON_LEFT and mouse_event.button_index != MOUSE_BUTTON_RIGHT:
		return
	if slot_id < 0:
		return

	slot_clicked.emit(
		slot_id,
		mouse_event.button_index,
		mouse_event.ctrl_pressed,
		mouse_event.shift_pressed
	)
	accept_event()
