extends Button
class_name ItemSlotView


# 玩家选择当前格子时发出。
# slot_id：格子在所属 ItemContainerComp 中的稳定 ID。
signal slot_selected(slot_id: int)


# 显示物品图标的节点；当前没有正式图标资源。
@onready var _item_icon: TextureRect = $ItemIcon

# 没有正式图标时显示物品名称的节点。
@onready var _item_name_label: Label = $ItemNameLabel

# 显示当前堆叠数量的节点。
@onready var _amount_label: Label = $AmountLabel

# 当前视图绑定的稳定格子 ID；-1 表示尚未绑定。
var slot_id: int = -1


# 节点就绪时建立点击连接并显示空槽状态。
# 形参：无。
func _ready() -> void:
	toggle_mode = true
	pressed.connect(_on_pressed)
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


# 设置当前格子的选中显示状态。
# selected：true 表示选中，false 表示取消选中。
func set_selected(selected: bool) -> void:
	button_pressed = selected


# 清空显示内容，但保留已经绑定的 slot_id。
# 形参：无。
func _show_empty() -> void:
	_item_icon.texture = null
	_item_icon.visible = false
	_item_name_label.text = ""
	_item_name_label.visible = true
	_amount_label.text = ""
	tooltip_text = "空槽位"


# 根 Button 被点击时把当前 slot_id 交给上层容器视图。
# 形参：无。
func _on_pressed() -> void:
	if slot_id < 0:
		return
	slot_selected.emit(slot_id)
