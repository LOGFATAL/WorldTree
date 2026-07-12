extends VBoxContainer
class_name ItemContainerView


# 单个格子被选择时发出。
# container：当前视图绑定的真实物品容器。
# slot_id：被选择格子的稳定 ID。
signal slot_selected(container: ItemContainerComp, slot_id: int)


# 用于动态创建格子视图的场景。
const ITEM_SLOT_VIEW_SCENE: PackedScene = preload(
	"res://scenes/ui/components/item_slot_view.tscn"
)


# Inspector 中配置的容器标题。
@export var title_text: String = "容器"

# Inspector 中配置的每行格子数量。
@export_range(1, 10, 1) var columns: int = 5


# 显示容器标题的节点。
@onready var _title_label: Label = $Header/TitleLabel

# 显示已使用格子数和总格子数的节点。
@onready var _count_label: Label = $Header/CountLabel

# 动态承载所有 ItemSlotView 的网格节点。
@onready var _slots_grid: GridContainer = $SlotsPanel/SlotsMargin/SlotsGrid


# 当前绑定的真实物品容器。
var _container: ItemContainerComp = null

# 当前动态创建的全部格子视图。
var _slot_views: Array[ItemSlotView] = []

# 当前选中的稳定格子 ID；-1 表示没有选择。
var _selected_slot_id: int = -1


# 节点就绪时应用编辑器中的标题和列数。
# 形参：无。
func _ready() -> void:
	_title_label.text = title_text
	_slots_grid.columns = columns
	_count_label.text = "0 / 0"


# 绑定一个真实物品容器并建立信号连接。
# container：需要显示的 ItemContainerComp。
func bind_container(container: ItemContainerComp) -> void:
	assert(is_node_ready(), "ItemContainerView：必须在节点就绪后绑定容器。")
	assert(is_instance_valid(container), "ItemContainerView：不能绑定无效容器。")

	if _container == container:
		_rebuild_slots()
		return

	unbind_container()
	_container = container
	_container.slot_changed.connect(_on_slot_changed)
	_container.slot_count_changed.connect(_on_slot_count_changed)
	_rebuild_slots()


# 解除当前容器连接并清空所有格子视图。
# 形参：无。
func unbind_container() -> void:
	if is_instance_valid(_container):
		if _container.slot_changed.is_connected(_on_slot_changed):
			_container.slot_changed.disconnect(_on_slot_changed)
		if _container.slot_count_changed.is_connected(_on_slot_count_changed):
			_container.slot_count_changed.disconnect(_on_slot_count_changed)

	_container = null
	_selected_slot_id = -1
	_clear_slot_views()
	_count_label.text = "0 / 0"


# 返回当前选中的格子 ID。
# 形参：无。
func get_selected_slot_id() -> int:
	return _selected_slot_id


# 取消当前格子选择。
# 形参：无。
func clear_selection() -> void:
	_selected_slot_id = -1
	for slot_view: ItemSlotView in _slot_views:
		slot_view.set_selected(false)


# 根据当前容器完整重建格子视图。
# 形参：无。
func _rebuild_slots() -> void:
	_clear_slot_views()
	_selected_slot_id = -1

	if not is_instance_valid(_container):
		_refresh_count()
		return

	for slot_id in range(_container.get_slot_count()):
		var slot_view := ITEM_SLOT_VIEW_SCENE.instantiate() as ItemSlotView
		assert(slot_view != null, "ItemContainerView：ItemSlotView 实例化失败。")

		_slots_grid.add_child(slot_view)
		slot_view.setup(slot_id, _container.get_stack(slot_id))
		slot_view.slot_selected.connect(_on_slot_view_selected)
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
func _on_slot_changed(
	slot_id: int,
	_previous_stack: ItemStack,
	current_stack: ItemStack
) -> void:
	assert(slot_id >= 0 and slot_id < _slot_views.size(), "ItemContainerView：收到无效 slot_id。")
	_slot_views[slot_id].refresh(current_stack)
	_refresh_count()


# 容器格子数量改变时完整重建网格。
# _previous_count：变化前的格子数。
# _current_count：变化后的格子数。
func _on_slot_count_changed(_previous_count: int, _current_count: int) -> void:
	_rebuild_slots()


# 处理子 ItemSlotView 发出的选择信号。
# slot_id：被选择格子的稳定 ID。
func _on_slot_view_selected(slot_id: int) -> void:
	assert(slot_id >= 0 and slot_id < _slot_views.size(), "ItemContainerView：选择了无效格子。")
	_selected_slot_id = slot_id

	for slot_view: ItemSlotView in _slot_views:
		slot_view.set_selected(slot_view.slot_id == slot_id)

	slot_selected.emit(_container, slot_id)
