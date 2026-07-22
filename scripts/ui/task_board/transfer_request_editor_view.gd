extends WorkRequestEditorView
class_name TransferRequestEditorView

@onready var _one_shot_button: Button = %OneShotButton
@onready var _standing_button: Button = %StandingButton
@onready var _source_option: OptionButton = %SourceOption
@onready var _target_option: OptionButton = %TargetOption
@onready var _item_option: OptionButton = %ItemOption
@onready var _amount_spin: SpinBox = %AmountSpin
@onready var _batch_spin: SpinBox = %BatchSpin
@onready var _worker_spin: SpinBox = %WorkerSpin
@onready var _any_button: Button = %AnyButton
@onready var _specific_button: Button = %SpecificButton
@onready var _twigling_list: ItemList = %TwiglingList
@onready var _submit_button: Button = %SubmitButton
@onready var _cancel_button: Button = %CancelButton

# 控件批量装载期间不把程序设置误判为玩家修改。
var _loading: bool = false


# 节点就绪时建立两个互斥分段组并连接全部编辑信号。
# 形参：无。
func _ready() -> void:
	var mode_group := ButtonGroup.new()
	_one_shot_button.button_group = mode_group
	_standing_button.button_group = mode_group
	var assignee_group := ButtonGroup.new()
	_any_button.button_group = assignee_group
	_specific_button.button_group = assignee_group
	for button: Button in [_one_shot_button, _standing_button, _any_button, _specific_button]:
		button.toggled.connect(_on_control_changed)
	for option: OptionButton in [_source_option, _target_option, _item_option]:
		option.item_selected.connect(_on_option_selected)
	for spin: SpinBox in [_amount_spin, _batch_spin, _worker_spin]:
		spin.value_changed.connect(_on_spin_changed)
	_twigling_list.multi_selected.connect(_on_twigling_selected)
	_submit_button.pressed.connect(func() -> void: submit_requested.emit())
	_cancel_button.pressed.connect(func() -> void: cancel_requested.emit())


# 装载新建默认值或已有 PAUSED 需求快照及当前稳定候选目录。
# task_ctrl/request_snapshot：公共编辑器合同输入。
func setup(task_ctrl: TwiglingTaskCtrl, request_snapshot: Dictionary = {}) -> void:
	super.setup(task_ctrl, request_snapshot)
	_loading = true
	var is_edit := not request_snapshot.is_empty()
	var mode := int(request_snapshot.get("mode", TwiglingWorkRequest.Mode.ONE_SHOT))
	_one_shot_button.button_pressed = mode == TwiglingWorkRequest.Mode.ONE_SHOT
	_standing_button.button_pressed = mode == TwiglingWorkRequest.Mode.STANDING
	_one_shot_button.disabled = is_edit
	_standing_button.disabled = is_edit
	_populate_endpoint_option(
		_source_option, task_ctrl.get_transfer_pickup_candidates(), request_snapshot.get("source_selector", {})
	)
	_populate_endpoint_option(
		_target_option, task_ctrl.get_transfer_delivery_candidates(), request_snapshot.get("destination_selector", {})
	)
	_populate_item_option(task_ctrl.get_item_candidates(), int(request_snapshot.get("item_id", 0)))
	_amount_spin.value = _get_snapshot_amount(request_snapshot)
	_batch_spin.value = maxi(int(request_snapshot.get("batch_limit", 1)), 1)
	_worker_spin.value = maxi(int(request_snapshot.get("worker_limit", 1)), 1)
	var assignee_mode := int(request_snapshot.get("assignee_mode", TwiglingWorkRequest.AssigneeMode.ANY))
	_any_button.button_pressed = assignee_mode == TwiglingWorkRequest.AssigneeMode.ANY
	_specific_button.button_pressed = assignee_mode == TwiglingWorkRequest.AssigneeMode.SPECIFIC
	_populate_twiglings(task_ctrl.get_twigling_candidates(), request_snapshot.get("assignee_ids", []))
	_update_assignee_visibility()
	_submit_button.text = "保存" if is_edit else "发布"
	_submit_button.disabled = false
	_loading = false
	_set_dirty(false)


# 构建当前控件对应的搬运需求候选，字段级失败不修改领域状态。
# 形参：无。
func build_candidate() -> SystemResult:
	if _expired:
		return SystemResult.failure("需求已经被外部修改，请取消编辑后重新打开。")
	if _source_option.item_count == 0 or _target_option.item_count == 0 or _item_option.item_count == 0:
		return SystemResult.failure("搬运需求缺少可用端点或物品候选。")
	var source := _source_option.get_item_metadata(_source_option.selected) as Dictionary
	var target := _target_option.get_item_metadata(_target_option.selected) as Dictionary
	var item_id := int(_item_option.get_item_metadata(_item_option.selected))
	var assignee_ids: Array[StringName] = []
	if _specific_button.button_pressed:
		for index: int in _twigling_list.get_selected_items():
			assignee_ids.append(StringName(_twigling_list.get_item_metadata(index)))
	var mode := TwiglingWorkRequest.Mode.STANDING if _standing_button.button_pressed else TwiglingWorkRequest.Mode.ONE_SHOT
	var assignee_mode := TwiglingWorkRequest.AssigneeMode.SPECIFIC \
		if _specific_button.button_pressed else TwiglingWorkRequest.AssigneeMode.ANY
	var candidate := TwiglingTransferRequest.new().setup(
		mode,
		source,
		target,
		item_id,
		int(_batch_spin.value),
		int(_amount_spin.value),
		int(_worker_spin.value),
		assignee_mode,
		assignee_ids
	)
	var validation := candidate.validate_request(false)
	return SystemResult.success("搬运需求草稿有效。", {"request": candidate}) if validation.succeeded else validation


# 标记外部修改并禁用保存，避免覆盖更新后的领域对象。
# 形参：无。
func mark_expired() -> void:
	super.mark_expired()
	_submit_button.disabled = true


# 玩家修改任一分段按钮时更新可见性和脏状态。
# pressed：按钮新的切换状态，仅按下分支需要处理。
func _on_control_changed(pressed: bool) -> void:
	if not pressed:
		return
	_update_assignee_visibility()
	_mark_changed()


# OptionButton 选择变化时标记草稿。
# _index：新的选项索引。
func _on_option_selected(_index: int) -> void:
	_mark_changed()


# SpinBox 数量变化时标记草稿。
# _value：新的数值。
func _on_spin_changed(_value: float) -> void:
	_mark_changed()


# 指定小人多选变化时标记草稿。
# _index/_selected：发生变化的条目和状态。
func _on_twigling_selected(_index: int, _selected: bool) -> void:
	_mark_changed()


# 在非装载阶段记录一次真实控件变化。
# 形参：无。
func _mark_changed() -> void:
	if not _loading:
		_set_dirty(true)


# 根据分配方式显示或隐藏指定小人列表。
# 形参：无。
func _update_assignee_visibility() -> void:
	_twigling_list.visible = _specific_button.button_pressed


# 填充稳定端点选项，并为编辑中的失效端点保留明确条目。
# option/candidates/selected_value：目标控件、当前候选和快照中的稳定端点。
func _populate_endpoint_option(option: OptionButton, candidates: Array[Dictionary], selected_value: Variant) -> void:
	option.clear()
	var selected_endpoint := selected_value as Dictionary if selected_value is Dictionary else {}
	var selected_index := -1
	for candidate: Dictionary in candidates:
		var endpoint := (candidate["endpoint"] as Dictionary).duplicate(true)
		option.add_item(String(candidate["label"]))
		option.set_item_metadata(option.item_count - 1, endpoint)
		if endpoint == selected_endpoint:
			selected_index = option.item_count - 1
	if not selected_endpoint.is_empty() and selected_index < 0:
		option.add_item("[失效] %s" % _endpoint_key(selected_endpoint))
		option.set_item_metadata(option.item_count - 1, selected_endpoint.duplicate(true))
		selected_index = option.item_count - 1
	if option.item_count > 0:
		option.select(maxi(selected_index, 0))


# 填充完整物品目录，并选择快照中的 item_id。
# candidates/selected_item_id：完整配置候选和当前物品。
func _populate_item_option(candidates: Array[Dictionary], selected_item_id: int) -> void:
	_item_option.clear()
	var selected_index := 0
	for candidate: Dictionary in candidates:
		var item_id := int(candidate["item_id"])
		_item_option.add_item(String(candidate["label"]))
		_item_option.set_item_metadata(_item_option.item_count - 1, item_id)
		if item_id == selected_item_id:
			selected_index = _item_option.item_count - 1
	if _item_option.item_count > 0:
		_item_option.select(selected_index)


# 填充稳定小人目录并恢复指定集合选择。
# candidates/selected_ids_value：当前名册和快照中的稳定 ID 数组。
func _populate_twiglings(candidates: Array[Dictionary], selected_ids_value: Variant) -> void:
	_twigling_list.clear()
	var selected_ids: Array = selected_ids_value if selected_ids_value is Array else []
	for candidate: Dictionary in candidates:
		var instance_id := String(candidate["instance_id"])
		_twigling_list.add_item(String(candidate["label"]))
		var index := _twigling_list.item_count - 1
		_twigling_list.set_item_metadata(index, instance_id)
		if instance_id in selected_ids:
			_twigling_list.select(index, false)


# 按需求模式读取当前快照的总量或维持量，新建时默认为 1。
# snapshot：新建空字典或已有需求快照。
func _get_snapshot_amount(snapshot: Dictionary) -> int:
	if snapshot.is_empty():
		return 1
	return maxi(int(snapshot.get("requested_amount", 0)), 1) \
		if int(snapshot.get("mode", 0)) == TwiglingWorkRequest.Mode.ONE_SHOT \
		else maxi(int(snapshot.get("maintain_amount", 0)), 1)


# 把稳定端点转换为紧凑显示键。
# endpoint：region_id/facility_instance_id/storage_key 三元组。
func _endpoint_key(endpoint: Dictionary) -> String:
	return "%s / %s / %s" % [
		endpoint.get("region_id", ""),
		endpoint.get("facility_instance_id", ""),
		endpoint.get("storage_key", ""),
	]
