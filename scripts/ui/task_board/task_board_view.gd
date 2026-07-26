extends Control
class_name TaskBoardView

# 当前脏草稿需要由宿主显示放弃确认。
signal discard_confirmation_requested

@export var transfer_editor_scene: PackedScene = null
@export var harvest_editor_scene: PackedScene = null
@export var craft_editor_scene: PackedScene = null

@onready var _filter_tabs: TabBar = %FilterTabs
@onready var _new_button: Button = %NewButton
@onready var _harvest_button: Button = %HarvestButton
@onready var _craft_button: Button = %CraftButton
@onready var _request_tree: Tree = %RequestTree
@onready var _empty_detail: Label = %EmptyDetail
@onready var _detail_box: VBoxContainer = %DetailBox
@onready var _summary_label: Label = %SummaryLabel
@onready var _progress_label: Label = %ProgressLabel
@onready var _state_label: Label = %StateLabel
@onready var _pause_button: Button = %PauseButton
@onready var _resume_button: Button = %ResumeButton
@onready var _edit_button: Button = %EditButton
@onready var _delete_button: Button = %DeleteButton
@onready var _editor_host: MarginContainer = %RequestEditorHost
@onready var _feedback_label: Label = %FeedbackLabel

# 当前唯一任务查询与命令入口。
var _task_ctrl: TwiglingTaskCtrl = null

# 当前列表选择的稳定需求 ID。
var _selected_request_id: StringName = &""

# 当前动态创建的具体需求编辑器。
var _editor: WorkRequestEditorView = null

# 用户确认放弃草稿后执行的待定切换动作。
var _pending_discard_action: Callable = Callable()


# 节点就绪时配置稳定列表列和全部命令回调。
# 形参：无。
func _ready() -> void:
	assert(transfer_editor_scene != null, "TaskBoardView：缺少 TransferRequestEditorView 场景。")
	assert(harvest_editor_scene != null, "TaskBoardView：缺少 HarvestRequestEditorView 场景。")
	assert(craft_editor_scene != null, "TaskBoardView：缺少 CraftRequestEditorView 场景。")
	_request_tree.columns = 5
	_request_tree.set_column_title(0, "类型")
	_request_tree.set_column_title(1, "模式")
	_request_tree.set_column_title(2, "摘要")
	_request_tree.set_column_title(3, "进度")
	_request_tree.set_column_title(4, "状态")
	_request_tree.column_titles_visible = true
	_request_tree.hide_root = true
	_filter_tabs.tab_changed.connect(_on_filter_changed)
	_new_button.pressed.connect(_on_new_pressed)
	_harvest_button.pressed.connect(_on_harvest_new_pressed)
	_craft_button.pressed.connect(_on_craft_new_pressed)
	_request_tree.item_selected.connect(_on_request_selected)
	_pause_button.pressed.connect(func() -> void: _execute_lifecycle_command(&"pause"))
	_resume_button.pressed.connect(func() -> void: _execute_lifecycle_command(&"resume"))
	_edit_button.pressed.connect(_on_edit_pressed)
	_delete_button.pressed.connect(func() -> void: _execute_lifecycle_command(&"delete"))
	_show_empty_detail()


# 绑定唯一 TwiglingTaskCtrl 并开始接收高层快照刷新。
# task_ctrl：Main 中的唯一任务控制器。
func setup(task_ctrl: TwiglingTaskCtrl) -> void:
	assert(is_instance_valid(task_ctrl), "TaskBoardView：缺少 TwiglingTaskCtrl。")
	teardown()
	_task_ctrl = task_ctrl
	_task_ctrl.requests_changed.connect(_on_requests_changed)
	_refresh()


# 断开领域信号并清理选择、编辑器和本地反馈。
# 形参：无。
func teardown() -> void:
	if is_instance_valid(_task_ctrl) and _task_ctrl.requests_changed.is_connected(_on_requests_changed):
		_task_ctrl.requests_changed.disconnect(_on_requests_changed)
	_close_editor()
	_task_ctrl = null
	_selected_request_id = &""
	_pending_discard_action = Callable()
	if is_instance_valid(_request_tree):
		_request_tree.clear()
	if is_instance_valid(_feedback_label):
		_feedback_label.text = ""


# 返回当前是否存在未保存草稿。
# 形参：无。
func has_dirty_draft() -> bool:
	return is_instance_valid(_editor) and _editor.has_dirty_draft()


# 只读切换到指定需求，供小人管理页的“查看对应任务”使用。
# request_id：仍存在的活动需求 ID。
func select_request(request_id: StringName) -> bool:
	if not is_instance_valid(_task_ctrl) or _task_ctrl.get_request_snapshot(request_id).is_empty():
		return false
	_select_request(request_id)
	return true


# 确认放弃草稿并执行此前被阻止的切换动作。
# 形参：无。
func confirm_discard_action() -> void:
	if not _pending_discard_action.is_valid():
		return
	var action := _pending_discard_action
	_pending_discard_action = Callable()
	_close_editor()
	action.call()


# 取消放弃草稿，保持编辑器和当前选择。
# 形参：无。
func cancel_discard_action() -> void:
	_pending_discard_action = Callable()
	_refresh()


# 强制丢弃当前草稿，供面板关闭或世界目标失效时清理。
# 形参：无。
func discard_draft() -> void:
	_pending_discard_action = Callable()
	_close_editor()


# 高层领域刷新后重新查询完整快照，并保护正在编辑的脏草稿。
# 形参：无。
func _on_requests_changed() -> void:
	if is_instance_valid(_editor) and _editor.is_editing_existing():
		var latest := _task_ctrl.get_request_snapshot(_editor.get_edit_request_id())
		if latest.is_empty() or not _editor.is_source_current(latest):
			_editor.mark_expired()
			_feedback_label.text = "需求已被外部修改，请取消编辑后重新打开。"
	_refresh()


# 按当前筛选重建 Tree 和详情；不会覆盖现有编辑器控件。
# 形参：无。
func _refresh() -> void:
	if not is_instance_valid(_task_ctrl):
		return
	var snapshots := _task_ctrl.get_request_snapshots()
	_request_tree.clear()
	var root := _request_tree.create_item()
	var selected_item: TreeItem = null
	for snapshot: Dictionary in snapshots:
		if not _matches_filter(snapshot):
			continue
		var item := _request_tree.create_item(root)
		var request_id := StringName(snapshot["request_id"])
		item.set_metadata(0, request_id)
		item.set_text(0, _order_kind_text(int(snapshot["order_kind"])))
		item.set_text(1, _mode_text(int(snapshot["mode"])))
		item.set_text(2, _summary_text(snapshot))
		item.set_tooltip_text(2, item.get_text(2))
		item.set_text(3, _progress_text(snapshot))
		item.set_text(4, _state_text(snapshot))
		if request_id == _selected_request_id:
			selected_item = item
	if selected_item != null:
		selected_item.select(0)
		_show_detail(_task_ctrl.get_request_snapshot(_selected_request_id))
	elif not _selected_request_id.is_empty():
		_selected_request_id = &""
		if not has_dirty_draft():
			_close_editor()
		_show_empty_detail()
	else:
		_show_empty_detail()


# 筛选变化只重建左侧列表，不丢弃右侧草稿。
# _tab：当前筛选索引。
func _on_filter_changed(_tab: int) -> void:
	_refresh()


# 选择另一需求时先保护脏草稿，再切换详情。
# 形参：无。
func _on_request_selected() -> void:
	var item := _request_tree.get_selected()
	if item == null:
		return
	var request_id := StringName(item.get_metadata(0))
	if request_id == _selected_request_id:
		return
	_request_discard_then(_select_request.bind(request_id))


# 新建按钮打开首个搬运需求编辑器。
# 形参：无。
func _on_new_pressed() -> void:
	_request_discard_then(_open_editor.bind({}))


# 新建一份采集需求。
func _on_harvest_new_pressed() -> void:
	_request_discard_then(_open_harvest_editor)


# 新建一份制作需求。
# 形参：无。
func _on_craft_new_pressed() -> void:
	_request_discard_then(_open_craft_editor)


# 编辑按钮只为最新 PAUSED 快照打开编辑器。
# 形参：无。
func _on_edit_pressed() -> void:
	var snapshot := _task_ctrl.get_request_snapshot(_selected_request_id)
	if snapshot.is_empty() or int(snapshot["lifecycle"]) != TwiglingWorkRequest.Lifecycle.PAUSED:
		_feedback_label.text = "只有已暂停需求可以编辑。"
		return
	var editor_scene := _get_editor_scene(int(snapshot["order_kind"]))
	_request_discard_then(_open_editor_for_scene.bind(snapshot, editor_scene))


# 根据按钮命令调用 TwiglingTaskCtrl 的唯一公开生命周期 API。
# command：pause、resume 或 delete。
func _execute_lifecycle_command(command: StringName) -> void:
	if _selected_request_id.is_empty():
		return
	var result := SystemResult.failure("未知任务命令。")
	match command:
		&"pause":
			result = _task_ctrl.request_pause(_selected_request_id)
		&"resume":
			result = _task_ctrl.request_resume(_selected_request_id)
		&"delete":
			result = _task_ctrl.request_cancel(_selected_request_id)
	_feedback_label.text = result.message
	_refresh()


# 提交具体编辑器候选，发布或更新失败时保留全部控件。
# 形参：无。
func _on_editor_submit_requested() -> void:
	if not is_instance_valid(_editor):
		return
	var candidate_result := _editor.build_candidate()
	if not candidate_result.succeeded:
		_feedback_label.text = candidate_result.message
		return
	var candidate := candidate_result.changes["request"] as RefCounted
	var result := _task_ctrl.try_update_request(_editor.get_edit_request_id(), candidate) \
		if _editor.is_editing_existing() else _task_ctrl.try_post_request(candidate)
	_feedback_label.text = result.message
	if not result.succeeded:
		return
	_editor.accept_submit_success()
	if result.changes.has("request_id"):
		_selected_request_id = result.changes["request_id"] as StringName
	_close_editor()
	_refresh()


# 取消编辑时同样遵守脏草稿确认。
# 形参：无。
func _on_editor_cancel_requested() -> void:
	_request_discard_then(_close_editor)


# 若存在脏草稿则把动作交给宿主确认，否则立即执行。
# action：确认放弃后需要执行的无参 Callable。
func _request_discard_then(action: Callable) -> void:
	if has_dirty_draft():
		_pending_discard_action = action
		discard_confirmation_requested.emit()
		_refresh()
		return
	_close_editor()
	action.call()


# 切换当前稳定选择并显示最新详情。
# request_id：新选择的需求 ID。
func _select_request(request_id: StringName) -> void:
	_selected_request_id = request_id
	_show_detail(_task_ctrl.get_request_snapshot(request_id))
	_refresh()


# 创建具体搬运编辑器并装载当前快照。
# snapshot：新建空字典或 PAUSED 需求快照。
func _open_editor(snapshot: Dictionary) -> void:
	_open_editor_for_scene(snapshot, transfer_editor_scene)


func _open_harvest_editor() -> void:
	_open_editor_for_scene({}, harvest_editor_scene)


func _open_craft_editor() -> void:
	_open_editor_for_scene({}, craft_editor_scene)


func _open_editor_for_scene(snapshot: Dictionary, editor_scene: PackedScene) -> void:
	_close_editor()
	var instance := editor_scene.instantiate()
	var editor := instance as WorkRequestEditorView
	assert(editor != null, "TaskBoardView：编辑器场景根节点必须继承 WorkRequestEditorView。")
	_editor_host.add_child(editor)
	_editor = editor
	_editor.submit_requested.connect(_on_editor_submit_requested)
	_editor.cancel_requested.connect(_on_editor_cancel_requested)
	_editor.setup(_task_ctrl, snapshot)
	_editor_host.show()
	_detail_box.hide()
	_empty_detail.hide()


# 清理动态编辑器并恢复详情区域。
# 形参：无。
func _close_editor() -> void:
	if is_instance_valid(_editor):
		_editor.teardown()
		_editor.queue_free()
	_editor = null
	if is_instance_valid(_editor_host):
		_editor_host.hide()
	if is_instance_valid(_task_ctrl) and not _selected_request_id.is_empty():
		_show_detail(_task_ctrl.get_request_snapshot(_selected_request_id))


# 根据当前快照更新右侧详情和生命周期按钮。
# snapshot：当前选中需求的只读快照。
func _show_detail(snapshot: Dictionary) -> void:
	if snapshot.is_empty():
		_show_empty_detail()
		return
	_empty_detail.hide()
	_detail_box.show()
	_summary_label.text = _summary_text(snapshot)
	_progress_label.text = _progress_text(snapshot)
	_state_label.text = _state_text(snapshot)
	var lifecycle := int(snapshot["lifecycle"])
	_pause_button.visible = lifecycle == TwiglingWorkRequest.Lifecycle.ACTIVE
	_resume_button.visible = lifecycle == TwiglingWorkRequest.Lifecycle.PAUSED
	_edit_button.visible = lifecycle == TwiglingWorkRequest.Lifecycle.PAUSED
	_delete_button.visible = lifecycle != TwiglingWorkRequest.Lifecycle.CANCELLING


# 显示未选择需求的空详情状态。
# 形参：无。
func _show_empty_detail() -> void:
	if is_instance_valid(_detail_box):
		_detail_box.hide()
	if is_instance_valid(_empty_detail):
		_empty_detail.show()


# 判断快照是否属于当前全部、一次性或长期筛选。
# snapshot：活动需求快照。
func _matches_filter(snapshot: Dictionary) -> bool:
	return _filter_tabs.current_tab == 0 or int(snapshot["mode"]) == _filter_tabs.current_tab - 1


# 返回需求模式显示文本。
# mode：TwiglingWorkRequest.Mode。
func _mode_text(mode: int) -> String:
	return "一次性" if mode == TwiglingWorkRequest.Mode.ONE_SHOT else "长期"


# 构造物品和精确端点的稳定摘要。
# snapshot：搬运需求快照。
func _summary_text(snapshot: Dictionary) -> String:
	if int(snapshot["order_kind"]) == TwiglingWorkOrder.OrderKind.CRAFT:
		var item_name := ConfigDb.item.get_display_name(int(snapshot["target_item_id"]))
		return "制作 %s" % item_name
	if int(snapshot["order_kind"]) == TwiglingWorkOrder.OrderKind.HARVEST:
		var target := snapshot["destination_selector"] as Dictionary
		return "资源 %d -> %s" % [int(snapshot["resource_point_id"]), target.get("facility_instance_id", "?")]
	var item_name := ConfigDb.item.get_display_name(int(snapshot["item_id"]))
	var source := snapshot["source_selector"] as Dictionary
	var target := snapshot["destination_selector"] as Dictionary
	return "%s：%s -> %s" % [item_name, source.get("facility_instance_id", "?"), target.get("facility_instance_id", "?")]


# 返回一次性完成进度或长期目标保持量。
# snapshot：搬运需求快照。
func _progress_text(snapshot: Dictionary) -> String:
	if int(snapshot["order_kind"]) == TwiglingWorkOrder.OrderKind.CRAFT:
		if int(snapshot["mode"]) == TwiglingWorkRequest.Mode.ONE_SHOT:
			return "%d / %d" % [snapshot["produced_amount"], snapshot["requested_amount"]]
		return "保持 %d" % int(snapshot["maintain_amount"])
	if int(snapshot["order_kind"]) == TwiglingWorkOrder.OrderKind.HARVEST:
		if int(snapshot["mode"]) == TwiglingWorkRequest.Mode.ONE_SHOT:
			return "%d / %d" % [snapshot["delivered_amount"], snapshot["requested_amount"]]
		return "保持 %d" % int(snapshot["maintain_amount"])
	if int(snapshot["mode"]) == TwiglingWorkRequest.Mode.ONE_SHOT:
		return "%d / %d" % [snapshot["delivered_amount"], snapshot["requested_amount"]]
	return "保持 %d" % int(snapshot["maintain_amount"])


# 返回生命周期和阻塞派生状态显示文本。
# snapshot：活动需求快照。
func _state_text(snapshot: Dictionary) -> String:
	match int(snapshot["lifecycle"]):
		TwiglingWorkRequest.Lifecycle.PAUSING:
			return "暂停中"
		TwiglingWorkRequest.Lifecycle.PAUSED:
			return "已暂停"
		TwiglingWorkRequest.Lifecycle.CANCELLING:
			return "删除中"
	return "阻塞" if bool(snapshot["blocked"]) else "运行中"


func _order_kind_text(order_kind: int) -> String:
	match order_kind:
		TwiglingWorkOrder.OrderKind.HARVEST:
			return "采集"
		TwiglingWorkOrder.OrderKind.CRAFT:
			return "制作"
	return "搬运"


func _get_editor_scene(order_kind: int) -> PackedScene:
	match order_kind:
		TwiglingWorkOrder.OrderKind.HARVEST:
			return harvest_editor_scene
		TwiglingWorkOrder.OrderKind.CRAFT:
			return craft_editor_scene
	return transfer_editor_scene
