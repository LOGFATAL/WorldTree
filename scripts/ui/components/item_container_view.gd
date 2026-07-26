extends VBoxContainer
class_name ItemContainerView

# 通用物品容器视图：显示动态槽位、数量统计，并在固定可见行数内提供纵向滚动。


# 容器中的槽位收到鼠标输入时发出。
# container：当前视图绑定的真实物品容器。
# slot_id：被点击槽位的稳定 ID。
# button_index：触发输入的鼠标按键。
# ctrl_pressed：触发时是否按住 Ctrl。
# shift_pressed：触发时是否按住 Shift。
signal slot_clicked(
	container: ItemContainerComp, slot_id: int, button_index: int, ctrl_pressed: bool, shift_pressed: bool
)


# 用于动态创建格子视图的场景。
const ITEM_SLOT_VIEW_SCENE: PackedScene = preload("res://scenes/ui/components/item_slot_view.tscn")

# 单个物品槽的稳定高度，与 ItemSlotView 场景的最小高度一致。
const SLOT_HEIGHT: float = 64.0

# 相邻物品槽之间的稳定纵向间距，与 SlotsGrid 场景配置一致。
const SLOT_VERTICAL_SEPARATION: float = 4.0


# Inspector 中配置的容器标题。
@export var title_text: String = "容器"

# Inspector 中配置的每行格子数量。
@export_range(1, 10, 1) var columns: int = 5

# Inspector 中配置的稳定可见行数；它只控制视图高度，不限制容器容量。
@export_range(1, 20, 1) var visible_rows: int = 2

# 只读资料页使用的显示模式；只禁用槽位输入，不改变真实容器。
@export var read_only: bool = false


# 显示容器标题的节点。
@onready var _title_label: Label = $Header/TitleLabel

# 显示已使用格子数和总格子数的节点。
@onready var _count_label: Label = $Header/CountLabel

# 只允许纵向滚动的槽位滚动区域。
@onready var _slots_scroll: ScrollContainer = $SlotsPanel/SlotsMargin/SlotsScroll

# 动态承载所有 ItemSlotView 的网格节点。
@onready var _slots_grid: GridContainer = $SlotsPanel/SlotsMargin/SlotsScroll/SlotsGrid


# 当前绑定的真实物品容器。
var _container: ItemContainerComp = null

# 当前动态创建的全部格子视图。
var _slot_views: Array[ItemSlotView] = []

# 当前绑定生命周期版本，用于丢弃解绑或重绑前排队的滚动恢复。
var _binding_version: int = 0


# 节点就绪时应用编辑器中的标题、列数和稳定可见高度。
# 形参：无。
func _ready() -> void:
	_title_label.text = title_text
	_slots_grid.columns = columns
	_apply_visible_height()
	_count_label.text = "0 / 0"


# 绑定一个真实物品容器并建立信号连接。
# container：需要显示的 ItemContainerComp。
func bind_container(container: ItemContainerComp) -> void:
	assert(is_node_ready(), "ItemContainerView：必须在节点就绪后绑定容器。")
	assert(is_instance_valid(container), "ItemContainerView：不能绑定无效容器。")

	unbind_container()
	_binding_version += 1
	_container = container
	_container.slot_changed.connect(_on_slot_changed)
	_container.slot_count_changed.connect(_on_slot_count_changed)
	_rebuild_slots()
	_queue_scroll_position(0)


# 解除当前容器连接并清空所有格子视图。
# 形参：无。
func unbind_container() -> void:
	_binding_version += 1
	if is_instance_valid(_container):
		if _container.slot_changed.is_connected(_on_slot_changed):
			_container.slot_changed.disconnect(_on_slot_changed)
		if _container.slot_count_changed.is_connected(_on_slot_count_changed):
			_container.slot_count_changed.disconnect(_on_slot_count_changed)

	_container = null
	_clear_slot_views()
	_count_label.text = "0 / 0"
	_slots_scroll.scroll_vertical = 0


# 根据可见行数设置滚动内容的稳定高度。
# 形参：无。
func _apply_visible_height() -> void:
	var separation_count := maxi(visible_rows - 1, 0)
	_slots_scroll.custom_minimum_size.y = visible_rows * SLOT_HEIGHT + separation_count * SLOT_VERTICAL_SEPARATION


# 根据当前容器完整重建格子视图。
# 形参：无。
func _rebuild_slots() -> void:
	_clear_slot_views()

	if not is_instance_valid(_container):
		_refresh_count()
		return

	for slot_id in range(_container.get_slot_count()):
		var slot_view := ITEM_SLOT_VIEW_SCENE.instantiate() as ItemSlotView
		assert(slot_view != null, "ItemContainerView：ItemSlotView 实例化失败。")

		_slots_grid.add_child(slot_view)
		slot_view.setup(slot_id, _container.get_stack(slot_id))
		if read_only:
			slot_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot_view.focus_mode = Control.FOCUS_NONE
		slot_view.slot_clicked.connect(_on_slot_view_clicked)
		_slot_views.append(slot_view)

	_refresh_count()


# 从场景树移除并释放全部动态格子视图。
# 形参：无。
func _clear_slot_views() -> void:
	for slot_view: ItemSlotView in _slot_views:
		if not is_instance_valid(slot_view):
			continue
		if slot_view.get_parent() == _slots_grid:
			_slots_grid.remove_child(slot_view)
		slot_view.queue_free()

	_slot_views.clear()


# 刷新“已使用格子数 / 总格子数”文本。
# 形参：无。
func _refresh_count() -> void:
	if not is_instance_valid(_container):
		_count_label.text = "0 / 0"
		return

	var total_count := _container.get_slot_count()
	var used_count := 0
	for slot_id in range(total_count):
		if _container.get_stack(slot_id) != null:
			used_count += 1

	_count_label.text = "%d / %d" % [used_count, total_count]


# 单个运行时格子变化时只刷新对应视图。
# slot_id：发生变化的稳定格子 ID。
# _previous_stack：变化前的数据，本视图不需要使用。
# current_stack：变化后的最新数据。
func _on_slot_changed(slot_id: int, _previous_stack: ItemStack, current_stack: ItemStack) -> void:
	assert(slot_id >= 0 and slot_id < _slot_views.size(), "ItemContainerView：收到无效 slot_id。")
	_slot_views[slot_id].refresh(current_stack)
	_refresh_count()


# 容器格子数量改变时完整重建网格。
# _previous_count：变化前的格子数。
# _current_count：变化后的格子数。
func _on_slot_count_changed(_previous_count: int, _current_count: int) -> void:
	var previous_scroll := _slots_scroll.scroll_vertical
	_rebuild_slots()
	_queue_scroll_position(previous_scroll)


# 在控件完成最小尺寸重算后恢复滚动位置，并由新范围夹紧结果。
# value：准备恢复的纵向滚动值。
func _queue_scroll_position(value: int) -> void:
	var binding_version := _binding_version
	_restore_scroll_position.call_deferred(value, binding_version)


# 应用仍属于当前绑定生命周期的滚动位置。
# value：准备恢复的纵向滚动值。
# binding_version：排队时记录的绑定生命周期版本。
func _restore_scroll_position(value: int, binding_version: int) -> void:
	if binding_version != _binding_version or not is_instance_valid(_container):
		return

	var scroll_bar := _slots_scroll.get_v_scroll_bar()
	var maximum_scroll := maxi(0, int(scroll_bar.max_value - scroll_bar.page))
	_slots_scroll.scroll_vertical = clampi(value, 0, maximum_scroll)


# 把子槽位的鼠标输入补充所属容器后继续交给上层控制器。
# slot_id：被点击槽位的稳定 ID。
# button_index：触发输入的鼠标按键。
# ctrl_pressed：触发时是否按住 Ctrl。
# shift_pressed：触发时是否按住 Shift。
func _on_slot_view_clicked(slot_id: int, button_index: int, ctrl_pressed: bool, shift_pressed: bool) -> void:
	if read_only:
		return
	assert(slot_id >= 0 and slot_id < _slot_views.size(), "ItemContainerView：点击了无效槽位。")
	assert(is_instance_valid(_container), "ItemContainerView：槽位输入缺少有效容器。")

	slot_clicked.emit(_container, slot_id, button_index, ctrl_pressed, shift_pressed)
