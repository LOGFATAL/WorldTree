extends WorkRequestEditorView
class_name CraftRequestEditorView

@onready var _one_shot_button: Button = %OneShotButton
@onready var _standing_button: Button = %StandingButton
@onready var _target_option: OptionButton = %TargetOption
@onready var _auto_recipe_button: Button = %AutoRecipeButton
@onready var _specific_recipe_button: Button = %SpecificRecipeButton
@onready var _recipe_option: OptionButton = %RecipeOption
@onready var _ingredient_option: OptionButton = %IngredientOption
@onready var _catalyst_section: VBoxContainer = %CatalystSection
@onready var _catalyst_option: OptionButton = %CatalystOption
@onready var _facility_option: OptionButton = %FacilityOption
@onready var _destination_option: OptionButton = %DestinationOption
@onready var _amount_spin: SpinBox = %AmountSpin
@onready var _batch_spin: SpinBox = %BatchSpin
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
	var recipe_group := ButtonGroup.new()
	_auto_recipe_button.button_group = recipe_group
	_specific_recipe_button.button_group = recipe_group
	var assignee_group := ButtonGroup.new()
	_any_button.button_group = assignee_group
	_specific_button.button_group = assignee_group
	for button: Button in [
		_one_shot_button, _standing_button, _auto_recipe_button, _specific_recipe_button,
		_any_button, _specific_button,
	]:
		button.toggled.connect(_on_segment_toggled)
	for option: OptionButton in [
		_target_option, _recipe_option, _ingredient_option, _catalyst_option,
		_facility_option, _destination_option,
	]:
		option.item_selected.connect(_on_option_selected.bind(option))
	for spin: SpinBox in [_amount_spin, _batch_spin, _worker_spin]:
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
	_populate_items(int(request_snapshot.get("target_item_id", 0)))
	var recipe_mode := int(request_snapshot.get("final_recipe_mode", TwiglingCraftRequest.SelectorMode.AUTO))
	_auto_recipe_button.button_pressed = recipe_mode == TwiglingCraftRequest.SelectorMode.AUTO
	_specific_recipe_button.button_pressed = recipe_mode == TwiglingCraftRequest.SelectorMode.SPECIFIC
	_populate_recipes(int(request_snapshot.get("final_recipe_id", 0)))
	_populate_storage_option(
		_ingredient_option,
		TwiglingCraftWorkCtrl.StorageAccess.PICKUP,
		request_snapshot.get("ingredient_default_selector", {"mode": TwiglingCraftRequest.SelectorMode.AUTO})
	)
	_populate_storage_option(
		_catalyst_option,
		TwiglingCraftWorkCtrl.StorageAccess.PICKUP,
		request_snapshot.get("catalyst_default_selector", {"mode": TwiglingCraftRequest.SelectorMode.AUTO})
	)
	_populate_facilities(request_snapshot.get("facility_default_selector", {}))
	_populate_storage_option(
		_destination_option,
		TwiglingCraftWorkCtrl.StorageAccess.DELIVERY,
		request_snapshot.get("destination_default_selector", {"mode": TwiglingCraftRequest.SelectorMode.AUTO})
	)
	_amount_spin.value = _get_snapshot_amount(request_snapshot)
	_batch_spin.value = maxi(int(request_snapshot.get("batch_limit", 1)), 1)
	_worker_spin.value = maxi(int(request_snapshot.get("worker_limit", 1)), 1)
	var assignee_mode := int(request_snapshot.get("assignee_mode", TwiglingWorkRequest.AssigneeMode.ANY))
	_any_button.button_pressed = assignee_mode == TwiglingWorkRequest.AssigneeMode.ANY
	_specific_button.button_pressed = assignee_mode == TwiglingWorkRequest.AssigneeMode.SPECIFIC
	_populate_twiglings(request_snapshot.get("assignee_ids", []))
	_update_visibility()
	_submit_button.text = "保存" if is_edit else "发布"
	_submit_button.disabled = false
	_loading = false
	_set_dirty(false)


func build_candidate() -> SystemResult:
	if _expired:
		return SystemResult.failure("需求已经被外部修改，请取消编辑后重新打开。")
	if _target_option.item_count == 0 or _destination_option.item_count == 0:
		return SystemResult.failure("制作需求缺少目标物品或仓库候选。")
	var assignee_ids: Array[StringName] = []
	if _specific_button.button_pressed:
		for index: int in _twigling_list.get_selected_items():
			assignee_ids.append(StringName(_twigling_list.get_item_metadata(index)))
	var mode := TwiglingWorkRequest.Mode.STANDING \
		if _standing_button.button_pressed else TwiglingWorkRequest.Mode.ONE_SHOT
	var assignee_mode := TwiglingWorkRequest.AssigneeMode.SPECIFIC \
		if _specific_button.button_pressed else TwiglingWorkRequest.AssigneeMode.ANY
	var recipe_mode := TwiglingCraftRequest.SelectorMode.SPECIFIC \
		if _specific_recipe_button.button_pressed else TwiglingCraftRequest.SelectorMode.AUTO
	var recipe_id := int(_recipe_option.get_item_metadata(_recipe_option.selected)) \
		if recipe_mode == TwiglingCraftRequest.SelectorMode.SPECIFIC and _recipe_option.item_count > 0 else 0
	var candidate := TwiglingCraftRequest.new().setup(
		mode,
		int(_target_option.get_item_metadata(_target_option.selected)),
		int(_amount_spin.value),
		recipe_mode,
		recipe_id,
		int(_batch_spin.value),
		int(_worker_spin.value),
		assignee_mode,
		assignee_ids
	)
	candidate.ingredient_default_selector = _selected_metadata(_ingredient_option)
	candidate.catalyst_default_selector = _selected_metadata(_catalyst_option)
	candidate.facility_default_selector = _selected_metadata(_facility_option)
	candidate.destination_default_selector = _selected_metadata(_destination_option)
	var validation := candidate.validate_request(false)
	return SystemResult.success("制作需求草稿有效。", {"request": candidate}) if validation.succeeded else validation


func mark_expired() -> void:
	super.mark_expired()
	_submit_button.disabled = true


func _on_segment_toggled(pressed: bool) -> void:
	if not pressed:
		return
	_update_visibility()
	_mark_changed()


func _on_option_selected(_index: int, option: OptionButton) -> void:
	if option == _target_option:
		_populate_recipes(0)
		_populate_facilities({})
	_update_visibility()
	_mark_changed()


func _on_spin_changed(_value: float) -> void:
	_mark_changed()


func _on_twigling_selected(_index: int, _selected: bool) -> void:
	_mark_changed()


func _mark_changed() -> void:
	if not _loading:
		_set_dirty(true)


func _update_visibility() -> void:
	_recipe_option.visible = _specific_recipe_button.button_pressed
	_twigling_list.visible = _specific_button.button_pressed
	_catalyst_section.visible = _selected_chain_has_catalyst()


func _populate_items(selected_id: int) -> void:
	_target_option.clear()
	var selected_index := 0
	for candidate: Dictionary in _task_ctrl.get_item_candidates():
		var item_id := int(candidate["item_id"])
		_target_option.add_item(String(candidate["label"]))
		_target_option.set_item_metadata(_target_option.item_count - 1, item_id)
		if item_id == selected_id:
			selected_index = _target_option.item_count - 1
	if _target_option.item_count > 0:
		_target_option.select(selected_index)


func _populate_recipes(selected_id: int) -> void:
	_recipe_option.clear()
	if _target_option.item_count == 0:
		return
	var target_id := int(_target_option.get_item_metadata(_target_option.selected))
	var selected_index := 0
	for candidate: Dictionary in _task_ctrl.get_craft_recipe_candidates(target_id):
		_recipe_option.add_item(String(candidate["label"]))
		_recipe_option.set_item_metadata(_recipe_option.item_count - 1, candidate["recipe_id"])
		if int(candidate["recipe_id"]) == selected_id:
			selected_index = _recipe_option.item_count - 1
	if _recipe_option.item_count > 0:
		_recipe_option.select(selected_index)


func _populate_storage_option(option: OptionButton, access: int, selected_value: Variant) -> void:
	option.clear()
	option.add_item("自动选择")
	option.set_item_metadata(0, {"mode": TwiglingCraftRequest.SelectorMode.AUTO})
	var selected := selected_value as Dictionary if selected_value is Dictionary else {}
	var selected_index := 0
	for candidate: Dictionary in _task_ctrl.get_craft_storage_candidates(access):
		var selector := (candidate["endpoint"] as Dictionary).duplicate(true)
		selector["mode"] = TwiglingCraftRequest.SelectorMode.SPECIFIC
		option.add_item(String(candidate["label"]))
		option.set_item_metadata(option.item_count - 1, selector)
		if selector == selected:
			selected_index = option.item_count - 1
	if not selected.is_empty() and selected.get("mode") == TwiglingCraftRequest.SelectorMode.SPECIFIC \
		and selected_index == 0:
		option.add_item("[失效] 指定端点")
		option.set_item_metadata(option.item_count - 1, selected.duplicate(true))
		selected_index = option.item_count - 1
	option.select(selected_index)


func _populate_facilities(selected_value: Variant) -> void:
	_facility_option.clear()
	_facility_option.add_item("自动选择")
	_facility_option.set_item_metadata(0, {"mode": TwiglingCraftRequest.SelectorMode.AUTO})
	var selected := selected_value as Dictionary if selected_value is Dictionary else {}
	var recipe_id := 0
	if _specific_recipe_button.button_pressed and _recipe_option.item_count > 0:
		recipe_id = int(_recipe_option.get_item_metadata(_recipe_option.selected))
	var selected_index := 0
	for candidate: Dictionary in _task_ctrl.get_craft_facility_candidates(recipe_id):
		var selector := candidate["facility"] as Dictionary
		_facility_option.add_item(String(candidate["label"]))
		_facility_option.set_item_metadata(_facility_option.item_count - 1, selector.duplicate(true))
		if selector == selected:
			selected_index = _facility_option.item_count - 1
	if not selected.is_empty() and selected.get("mode") == TwiglingCraftRequest.SelectorMode.SPECIFIC \
		and selected_index == 0:
		_facility_option.add_item("[失效] 指定设施")
		_facility_option.set_item_metadata(_facility_option.item_count - 1, selected.duplicate(true))
		selected_index = _facility_option.item_count - 1
	_facility_option.select(selected_index)


func _populate_twiglings(selected_ids_value: Variant) -> void:
	_twigling_list.clear()
	var selected_ids: Array = selected_ids_value if selected_ids_value is Array else []
	for candidate: Dictionary in _task_ctrl.get_twigling_candidates(GlobalConfig.WorkKind.CRAFT):
		var instance_id := String(candidate["instance_id"])
		_twigling_list.add_item(String(candidate["label"]))
		var index := _twigling_list.item_count - 1
		_twigling_list.set_item_metadata(index, instance_id)
		if instance_id in selected_ids:
			_twigling_list.select(index, false)


func _selected_chain_has_catalyst() -> bool:
	if _target_option.item_count == 0:
		return false
	if _specific_recipe_button.button_pressed and _recipe_option.item_count > 0:
		var recipe_id := int(_recipe_option.get_item_metadata(_recipe_option.selected))
		return not ConfigDb.recipe.get_cycle_catalysts(recipe_id).is_empty()
	var target_id := int(_target_option.get_item_metadata(_target_option.selected))
	for candidate: Dictionary in _task_ctrl.get_craft_recipe_candidates(target_id):
		if not ConfigDb.recipe.get_cycle_catalysts(int(candidate["recipe_id"])).is_empty():
			return true
	return false


func _selected_metadata(option: OptionButton) -> Dictionary:
	return (option.get_item_metadata(option.selected) as Dictionary).duplicate(true)


func _get_snapshot_amount(snapshot: Dictionary) -> int:
	if snapshot.is_empty():
		return 1
	return maxi(int(snapshot.get("requested_amount", 0)), 1) \
		if int(snapshot.get("mode", 0)) == TwiglingWorkRequest.Mode.ONE_SHOT \
		else maxi(int(snapshot.get("maintain_amount", 0)), 1)
