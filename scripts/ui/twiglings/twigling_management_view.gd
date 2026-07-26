extends VBoxContainer
class_name TwiglingManagementView

# 小人名册、筛选和只读资料；不保存第二份领域状态。

signal request_view_requested(request_id: StringName)

@onready var _name_search: LineEdit = %NameSearch
@onready var _work_kind_filter: OptionButton = %WorkKindFilter
@onready var _region_filter: OptionButton = %RegionFilter
@onready var _state_filter: OptionButton = %StateFilter
@onready var _twigling_tree: Tree = %TwiglingTree
@onready var _empty_detail: Label = %EmptyDetail
@onready var _profile_view: TwiglingProfileView = get_node(
	"Split/DetailColumn/DetailScroll/ProfileView"
)
@onready var _view_request_button: Button = %ViewRequestButton

var _task_ctrl: TwiglingTaskCtrl = null
var _roster_ctrl: TwiglingRosterCtrl = null
var _region_host_ctrl: RegionHostCtrl = null
var _craft_work_ctrl: TwiglingCraftWorkCtrl = null
var _selected_twigling_id: StringName = &""
var _refreshing := false


# 绑定 Main 的公开控制器并建立事件刷新。
func setup(
	task_ctrl: TwiglingTaskCtrl,
	roster_ctrl: TwiglingRosterCtrl,
	region_host_ctrl: RegionHostCtrl,
	craft_work_ctrl: TwiglingCraftWorkCtrl
) -> void:
	teardown()
	_task_ctrl = task_ctrl
	_roster_ctrl = roster_ctrl
	_region_host_ctrl = region_host_ctrl
	_craft_work_ctrl = craft_work_ctrl
	_roster_ctrl.twigling_created.connect(_on_twigling_created)
	_roster_ctrl.twigling_removed.connect(_on_twigling_removed)
	_task_ctrl.requests_changed.connect(_on_requests_changed)
	_task_ctrl.request_changed.connect(_on_request_changed)
	_task_ctrl.request_finished.connect(_on_request_finished)
	_task_ctrl.order_changed.connect(_on_order_changed)
	_task_ctrl.order_finished.connect(_on_order_finished)
	_region_host_ctrl.region_actor_travel_completed.connect(_on_actor_travel_completed)
	_craft_work_ctrl.follow_learning_changed.connect(_on_follow_learning_changed)
	_name_search.text_changed.connect(_on_filter_changed)
	_work_kind_filter.item_selected.connect(_on_filter_changed_index)
	_region_filter.item_selected.connect(_on_filter_changed_index)
	_state_filter.item_selected.connect(_on_filter_changed_index)
	_twigling_tree.item_selected.connect(_on_twigling_selected)
	_view_request_button.pressed.connect(_on_view_request_pressed)
	_refresh()


# 解除事件和当前资料容器连接，关闭时清空会话状态。
func teardown() -> void:
	if is_instance_valid(_roster_ctrl):
		if _roster_ctrl.twigling_created.is_connected(_on_twigling_created):
			_roster_ctrl.twigling_created.disconnect(_on_twigling_created)
		if _roster_ctrl.twigling_removed.is_connected(_on_twigling_removed):
			_roster_ctrl.twigling_removed.disconnect(_on_twigling_removed)
	if is_instance_valid(_task_ctrl):
		if _task_ctrl.requests_changed.is_connected(_on_requests_changed):
			_task_ctrl.requests_changed.disconnect(_on_requests_changed)
		if _task_ctrl.request_changed.is_connected(_on_request_changed):
			_task_ctrl.request_changed.disconnect(_on_request_changed)
		if _task_ctrl.request_finished.is_connected(_on_request_finished):
			_task_ctrl.request_finished.disconnect(_on_request_finished)
		if _task_ctrl.order_changed.is_connected(_on_order_changed):
			_task_ctrl.order_changed.disconnect(_on_order_changed)
		if _task_ctrl.order_finished.is_connected(_on_order_finished):
			_task_ctrl.order_finished.disconnect(_on_order_finished)
	if is_instance_valid(_region_host_ctrl) \
		and _region_host_ctrl.region_actor_travel_completed.is_connected(_on_actor_travel_completed):
		_region_host_ctrl.region_actor_travel_completed.disconnect(_on_actor_travel_completed)
	if is_instance_valid(_craft_work_ctrl) \
		and _craft_work_ctrl.follow_learning_changed.is_connected(_on_follow_learning_changed):
		_craft_work_ctrl.follow_learning_changed.disconnect(_on_follow_learning_changed)
	if _name_search.text_changed.is_connected(_on_filter_changed):
		_name_search.text_changed.disconnect(_on_filter_changed)
	if _work_kind_filter.item_selected.is_connected(_on_filter_changed_index):
		_work_kind_filter.item_selected.disconnect(_on_filter_changed_index)
	if _region_filter.item_selected.is_connected(_on_filter_changed_index):
		_region_filter.item_selected.disconnect(_on_filter_changed_index)
	if _state_filter.item_selected.is_connected(_on_filter_changed_index):
		_state_filter.item_selected.disconnect(_on_filter_changed_index)
	if _twigling_tree.item_selected.is_connected(_on_twigling_selected):
		_twigling_tree.item_selected.disconnect(_on_twigling_selected)
	if _view_request_button.pressed.is_connected(_on_view_request_pressed):
		_view_request_button.pressed.disconnect(_on_view_request_pressed)
	_profile_view.teardown()
	_task_ctrl = null
	_roster_ctrl = null
	_region_host_ctrl = null
	_craft_work_ctrl = null
	_selected_twigling_id = &""
	_twigling_tree.clear()


# 返回当前选中小人的活动需求 ID。
func get_selected_request_id() -> StringName:
	if not is_instance_valid(_task_ctrl) or _selected_twigling_id.is_empty():
		return &""
	var activity := _task_ctrl.get_twigling_activity_snapshot(_selected_twigling_id)
	return StringName(String(activity.get("request_id", "")))


func _refresh() -> void:
	if _refreshing or not is_instance_valid(_roster_ctrl):
		return
	_refreshing = true
	var current_work_kind: Variant = _selected_metadata(_work_kind_filter)
	var current_region := str(_selected_metadata(_region_filter))
	var current_state: Variant = _selected_metadata(_state_filter)
	var twiglings := _roster_ctrl.get_twiglings()
	_set_filter_options(twiglings, current_work_kind, current_region, current_state)
	_twigling_tree.clear()
	var root := _twigling_tree.create_item()
	var visible_twiglings: Array[TwiglingCtrl] = []
	for twigling: TwiglingCtrl in twiglings:
		if _matches_filters(twigling):
			visible_twiglings.append(twigling)
	visible_twiglings.sort_custom(_twigling_precedes)
	for twigling: TwiglingCtrl in visible_twiglings:
		var item := _twigling_tree.create_item(root)
		var type_info := ConfigDb.twigling.get_type(twigling.type_id)
		var display_name := type_info.name if type_info != null else String(twigling.actor_instance_id)
		var activity := _task_ctrl.get_twigling_activity_snapshot(twigling.actor_instance_id)
		item.set_text(0, "%s · %s · Lv%d · %s" % [
			display_name, TwiglingUiText.work_kind_text(twigling.get_work_kind()), twigling.get_level(),
			TwiglingUiText.activity_state_text(int(activity["main_state"]))
		])
		item.set_tooltip_text(0, String(twigling.actor_instance_id))
		item.set_metadata(0, String(twigling.actor_instance_id))
		if twigling.actor_instance_id == _selected_twigling_id:
			item.select(0)
	if visible_twiglings.is_empty():
		_selected_twigling_id = &""
		_show_selected(null)
	elif _roster_ctrl.get_twigling(_selected_twigling_id) == null \
		or not _matches_filters(_roster_ctrl.get_twigling(_selected_twigling_id)):
		_selected_twigling_id = StringName(visible_twiglings[0].actor_instance_id)
		_show_selected(visible_twiglings[0])
	else:
		_show_selected(_roster_ctrl.get_twigling(_selected_twigling_id))
	_refreshing = false


func _set_filter_options(
	twiglings: Array[TwiglingCtrl], current_work_kind: Variant, current_region: String, current_state: Variant
) -> void:
	_set_option_values(_work_kind_filter, _unique_work_kinds(twiglings), current_work_kind)
	_set_option_values(_region_filter, _unique_regions(twiglings), current_region)
	_set_option_values(_state_filter, [
		TwiglingTaskCtrl.ActivityMainState.IDLE, TwiglingTaskCtrl.ActivityMainState.FOLLOW_LEARNING,
		TwiglingTaskCtrl.ActivityMainState.WORKING, TwiglingTaskCtrl.ActivityMainState.WAITING,
		TwiglingTaskCtrl.ActivityMainState.WINDING_DOWN,
	], current_state)


func _set_option_values(option: OptionButton, values: Array, current: Variant) -> void:
	option.clear()
	option.add_item("全部")
	option.set_item_metadata(0, null)
	for value: Variant in values:
		option.add_item(_filter_value_text(option, value))
		option.set_item_metadata(option.item_count - 1, value)
	var selected := 0
	for index in range(option.item_count):
		if option.get_item_metadata(index) == current:
			selected = index
	option.select(selected)


func _filter_value_text(option: OptionButton, value: Variant) -> String:
	if option == _work_kind_filter or option == _state_filter:
		return TwiglingUiText.work_kind_text(int(value)) \
			if option == _work_kind_filter else TwiglingUiText.activity_state_text(int(value))
	return String(value)


func _matches_filters(twigling: TwiglingCtrl) -> bool:
	if not is_instance_valid(twigling):
		return false
	var query := _name_search.text.strip_edges().to_lower()
	var type_info := ConfigDb.twigling.get_type(twigling.type_id)
	var display_name := type_info.name.to_lower() if type_info != null else ""
	if not query.is_empty() and query not in display_name and query not in String(twigling.actor_instance_id).to_lower():
		return false
	var work_kind: Variant = _selected_metadata(_work_kind_filter)
	if work_kind != null and int(work_kind) != twigling.get_work_kind():
		return false
	var region_id: Variant = _selected_metadata(_region_filter)
	if region_id != null and String(region_id) != String(twigling.get_region_id()):
		return false
	var state: Variant = _selected_metadata(_state_filter)
	if state != null:
		var activity := _task_ctrl.get_twigling_activity_snapshot(twigling.actor_instance_id)
		if int(activity["main_state"]) != int(state):
			return false
	return true


func _selected_metadata(option: OptionButton) -> Variant:
	return option.get_item_metadata(option.selected) if option.selected >= 0 else null


func _unique_work_kinds(twiglings: Array[TwiglingCtrl]) -> Array:
	var values: Array[int] = []
	for twigling: TwiglingCtrl in twiglings:
		if not values.has(twigling.get_work_kind()):
			values.append(twigling.get_work_kind())
	values.sort()
	return values


func _unique_regions(twiglings: Array[TwiglingCtrl]) -> Array:
	var values: Array[String] = []
	for twigling: TwiglingCtrl in twiglings:
		var region_id := String(twigling.get_region_id())
		if not values.has(region_id):
			values.append(region_id)
	values.sort()
	return values


func _twigling_precedes(left: TwiglingCtrl, right: TwiglingCtrl) -> bool:
	if left.get_work_kind() != right.get_work_kind():
		return left.get_work_kind() < right.get_work_kind()
	var left_info := ConfigDb.twigling.get_type(left.type_id)
	var right_info := ConfigDb.twigling.get_type(right.type_id)
	var left_name := left_info.name if left_info != null else String(left.actor_instance_id)
	var right_name := right_info.name if right_info != null else String(right.actor_instance_id)
	if left_name != right_name:
		return left_name < right_name
	return String(left.actor_instance_id) < String(right.actor_instance_id)


func _show_selected(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling):
		_empty_detail.visible = true
		_profile_view.visible = false
		_view_request_button.disabled = true
		return
	_empty_detail.visible = false
	_profile_view.visible = true
	_profile_view.setup(twigling, _task_ctrl, _craft_work_ctrl)
	_view_request_button.disabled = get_selected_request_id().is_empty()



func _on_twigling_selected() -> void:
	var item := _twigling_tree.get_selected()
	if item == null:
		return
	_selected_twigling_id = StringName(String(item.get_metadata(0)))
	_show_selected(_roster_ctrl.get_twigling(_selected_twigling_id))


func _on_view_request_pressed() -> void:
	var request_id := get_selected_request_id()
	if not request_id.is_empty():
		request_view_requested.emit(request_id)


func _on_filter_changed(_value: String) -> void:
	_refresh()


func _on_filter_changed_index(_index: int) -> void:
	_refresh()


func _on_twigling_created(_twigling: TwiglingCtrl) -> void:
	_refresh()


func _on_twigling_removed(_twigling_id: StringName) -> void:
	_refresh()


func _on_requests_changed() -> void:
	_refresh()


func _on_request_changed(_request_id: StringName) -> void:
	_refresh()


func _on_request_finished(_request_id: StringName, _cancelled: bool) -> void:
	_refresh()


func _on_order_changed(_order_id: StringName) -> void:
	_refresh()


func _on_order_finished(_order_id: StringName, _outcome: int) -> void:
	_refresh()


func _on_actor_travel_completed(_actor: RegionActorCtrl, _source: StringName, _destination: StringName) -> void:
	_refresh()


func _on_follow_learning_changed(_twigling_id: StringName, _active: bool) -> void:
	_refresh()
