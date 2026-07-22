extends WorkRequestEditorView
class_name HarvestRequestEditorView

@onready var _one_shot_button: Button = %OneShotButton
@onready var _standing_button: Button = %StandingButton
@onready var _region_option: OptionButton = %RegionOption
@onready var _resource_option: OptionButton = %ResourceOption
@onready var _progress_option: OptionButton = %ProgressOption
@onready var _target_option: OptionButton = %TargetOption
@onready var _amount_spin: SpinBox = %AmountSpin
@onready var _worker_spin: SpinBox = %WorkerSpin
@onready var _any_button: Button = %AnyButton
@onready var _specific_button: Button = %SpecificButton
@onready var _twigling_list: ItemList = %TwiglingList
@onready var _submit_button: Button = %SubmitButton
@onready var _cancel_button: Button = %CancelButton

var _loading: bool = false


func _ready() -> void:
	var mode_group := ButtonGroup.new()
	_one_shot_button.button_group = mode_group
	_standing_button.button_group = mode_group
	var assignee_group := ButtonGroup.new()
	_any_button.button_group = assignee_group
	_specific_button.button_group = assignee_group
	for button: Button in [_one_shot_button, _standing_button, _any_button, _specific_button]:
		button.toggled.connect(_on_control_changed)
	for option: OptionButton in [_region_option, _resource_option, _progress_option, _target_option]:
		option.item_selected.connect(_on_option_selected.bind(option))
	for spin: SpinBox in [_amount_spin, _worker_spin]:
		spin.value_changed.connect(_on_spin_changed)
	_twigling_list.multi_selected.connect(_on_twigling_selected)
	_submit_button.pressed.connect(func() -> void: submit_requested.emit())
	_cancel_button.pressed.connect(func() -> void: cancel_requested.emit())


func setup(task_ctrl: TwiglingTaskCtrl, request_snapshot: Dictionary = {}) -> void:
	super.setup(task_ctrl, request_snapshot)
	_loading = true
	var is_edit := not request_snapshot.is_empty()
	var mode := int(request_snapshot.get("mode", TwiglingWorkRequest.Mode.ONE_SHOT))
	_one_shot_button.button_pressed = mode == TwiglingWorkRequest.Mode.ONE_SHOT
	_standing_button.button_pressed = mode == TwiglingWorkRequest.Mode.STANDING
	_one_shot_button.disabled = is_edit
	_standing_button.disabled = is_edit
	_populate_region_option(task_ctrl.get_harvest_region_candidates(), request_snapshot.get("source_region_id", ""))
	_populate_resource_option(task_ctrl.get_resource_point_candidates(), int(request_snapshot.get("resource_point_id", 0)))
	_populate_progress_option(
		int(request_snapshot.get("resource_point_id", 0)), int(request_snapshot.get("progress_item_id", 0))
	)
	_populate_endpoint_option(
		_target_option, task_ctrl.get_transfer_delivery_candidates(), request_snapshot.get("destination_selector", {})
	)
	_amount_spin.value = _get_snapshot_amount(request_snapshot)
	_worker_spin.value = maxi(int(request_snapshot.get("worker_limit", 1)), 1)
	var assignee_mode := int(request_snapshot.get("assignee_mode", TwiglingWorkRequest.AssigneeMode.ANY))
	_any_button.button_pressed = assignee_mode == TwiglingWorkRequest.AssigneeMode.ANY
	_specific_button.button_pressed = assignee_mode == TwiglingWorkRequest.AssigneeMode.SPECIFIC
	_populate_twiglings(
		task_ctrl.get_twigling_candidates(GlobalConfig.WorkKind.GATHER), request_snapshot.get("assignee_ids", [])
	)
	_update_assignee_visibility()
	_submit_button.text = "保存" if is_edit else "发布"
	_submit_button.disabled = false
	_loading = false
	_set_dirty(false)


func build_candidate() -> SystemResult:
	if _expired:
		return SystemResult.failure("需求已经被外部修改，请取消编辑后重新打开。")
	if _region_option.item_count == 0 or _resource_option.item_count == 0 or _progress_option.item_count == 0 \
		or _target_option.item_count == 0:
		return SystemResult.failure("采集需求缺少有效区域、资源、产物或目标候选。")
	var region_id := StringName(_region_option.get_item_metadata(_region_option.selected))
	var resource_id := int(_resource_option.get_item_metadata(_resource_option.selected))
	var progress_item_id := int(_progress_option.get_item_metadata(_progress_option.selected))
	var target := _target_option.get_item_metadata(_target_option.selected) as Dictionary
	var assignee_ids: Array[StringName] = []
	if _specific_button.button_pressed:
		for index: int in _twigling_list.get_selected_items():
			assignee_ids.append(StringName(_twigling_list.get_item_metadata(index)))
	var mode := TwiglingWorkRequest.Mode.STANDING if _standing_button.button_pressed else TwiglingWorkRequest.Mode.ONE_SHOT
	var assignee_mode := TwiglingWorkRequest.AssigneeMode.SPECIFIC \
		if _specific_button.button_pressed else TwiglingWorkRequest.AssigneeMode.ANY
	var candidate := TwiglingHarvestRequest.new().setup(
		mode, region_id, resource_id, progress_item_id, target, int(_amount_spin.value), int(_worker_spin.value),
		assignee_mode, assignee_ids
	)
	var validation := candidate.validate_request(false)
	return SystemResult.success("采集需求草稿有效。", {"request": candidate}) if validation.succeeded else validation


func mark_expired() -> void:
	super.mark_expired()
	_submit_button.disabled = true


func _on_control_changed(pressed: bool) -> void:
	if pressed:
		_update_assignee_visibility()
		_mark_changed()


func _on_option_selected(_index: int, option: OptionButton) -> void:
	if option == _resource_option:
		_populate_progress_option(int(_resource_option.get_item_metadata(_resource_option.selected)), 0)
	_mark_changed()


func _on_spin_changed(_value: float) -> void:
	_mark_changed()


func _on_twigling_selected(_index: int, _selected: bool) -> void:
	_mark_changed()


func _mark_changed() -> void:
	if not _loading:
		_set_dirty(true)


func _update_assignee_visibility() -> void:
	_twigling_list.visible = _specific_button.button_pressed


func _populate_region_option(candidates: Array[Dictionary], selected_region: Variant) -> void:
	_region_option.clear()
	var selected_index := 0
	for candidate: Dictionary in candidates:
		_region_option.add_item(String(candidate["label"]))
		_region_option.set_item_metadata(_region_option.item_count - 1, candidate["region_id"])
		if String(candidate["region_id"]) == String(selected_region):
			selected_index = _region_option.item_count - 1
	if _region_option.item_count > 0:
		_region_option.select(selected_index)


func _populate_resource_option(candidates: Array[Dictionary], selected_id: int) -> void:
	_resource_option.clear()
	var selected_index := 0
	for candidate: Dictionary in candidates:
		_resource_option.add_item(String(candidate["label"]))
		_resource_option.set_item_metadata(_resource_option.item_count - 1, candidate["resource_point_id"])
		if int(candidate["resource_point_id"]) == selected_id:
			selected_index = _resource_option.item_count - 1
	if _resource_option.item_count > 0:
		_resource_option.select(selected_index)


func _populate_progress_option(resource_id: int, selected_id: int) -> void:
	_progress_option.clear()
	var info := ConfigDb.resource_point.get_point(resource_id)
	if info == null:
		return
	var selected_index := 0
	for output: GlobalConfig.ItemPair in info.outputs:
		_progress_option.add_item(ConfigDb.item.get_display_name(output.id))
		_progress_option.set_item_metadata(_progress_option.item_count - 1, output.id)
		if output.id == selected_id:
			selected_index = _progress_option.item_count - 1
	if _progress_option.item_count > 0:
		_progress_option.select(selected_index)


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


func _get_snapshot_amount(snapshot: Dictionary) -> int:
	if snapshot.is_empty():
		return 1
	return maxi(int(snapshot.get("requested_amount", 0)), 1) \
		if int(snapshot.get("mode", 0)) == TwiglingWorkRequest.Mode.ONE_SHOT \
		else maxi(int(snapshot.get("maintain_amount", 0)), 1)


func _endpoint_key(endpoint: Dictionary) -> String:
	return "%s / %s / %s" % [
		endpoint.get("region_id", ""), endpoint.get("facility_instance_id", ""), endpoint.get("storage_key", "")
	]
