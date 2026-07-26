extends VBoxContainer
class_name TwiglingProfileView

# 小人公共只读资料：管理页和近距离详情共用，不拥有任何领域状态。

@onready var _identity_label: Label = %IdentityLabel
@onready var _capability_label: Label = %CapabilityLabel
@onready var _region_label: Label = %RegionLabel
@onready var _progression_label: Label = %ProgressionLabel
@onready var _progress_bar: ProgressBar = %ProgressBar
@onready var _activity_label: Label = %ActivityLabel
@onready var _request_label: Label = %RequestLabel
@onready var _order_label: Label = %OrderLabel
@onready var _recipe_section: VBoxContainer = %RecipeSection
@onready var _recipe_list: ItemList = %RecipeList
@onready var _inventory_view: ItemContainerView = %InventoryView

var _twigling: TwiglingCtrl = null
var _task_ctrl: TwiglingTaskCtrl = null
var _craft_work_ctrl: TwiglingCraftWorkCtrl = null


# 绑定一只小人的公开资料和只读背包。
func setup(twigling: TwiglingCtrl, task_ctrl: TwiglingTaskCtrl, craft_work_ctrl: TwiglingCraftWorkCtrl) -> void:
	teardown()
	if not is_instance_valid(twigling):
		return
	_twigling = twigling
	_task_ctrl = task_ctrl
	_craft_work_ctrl = craft_work_ctrl
	_twigling.progression_changed.connect(_on_progression_changed)
	_twigling.recipe_learned.connect(_on_recipe_learned)
	if is_instance_valid(_craft_work_ctrl):
		_craft_work_ctrl.follow_learning_changed.connect(_on_follow_learning_changed)
	_inventory_view.bind_container(_twigling.inventory)
	_refresh()


# 解除所有小人和容器信号连接。
func teardown() -> void:
	if is_instance_valid(_twigling):
		if _twigling.progression_changed.is_connected(_on_progression_changed):
			_twigling.progression_changed.disconnect(_on_progression_changed)
		if _twigling.recipe_learned.is_connected(_on_recipe_learned):
			_twigling.recipe_learned.disconnect(_on_recipe_learned)
	if is_instance_valid(_craft_work_ctrl) \
		and _craft_work_ctrl.follow_learning_changed.is_connected(_on_follow_learning_changed):
		_craft_work_ctrl.follow_learning_changed.disconnect(_on_follow_learning_changed)
	_inventory_view.unbind_container()
	_twigling = null
	_task_ctrl = null
	_craft_work_ctrl = null


# 根据当前公开领域查询刷新全部资料。
func refresh() -> void:
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(_twigling):
		_identity_label.text = "未选择小人"
		return
	var type_info := ConfigDb.twigling.get_type(_twigling.type_id)
	var display_name := type_info.name if type_info != null else String(_twigling.actor_instance_id)
	var work_kind := _twigling.get_work_kind()
	_identity_label.text = "%s · %s · %s" % [
		display_name, TwiglingUiText.work_kind_text(work_kind), _twigling.actor_instance_id
	]
	_capability_label.text = "能力：搬运、%s" % TwiglingUiText.work_kind_text(work_kind)
	_region_label.text = "所在区域：%s" % _twigling.get_region_id()
	var level := _twigling.get_level()
	if _twigling.is_max_level():
		_progression_label.text = "等级：Lv%d / 已满级" % level
		_progress_bar.visible = false
	else:
		var required_exp := _twigling.get_required_exp()
		_progression_label.text = "等级：Lv%d · 经验 %d / %d" % [level, _twigling.get_current_exp(), required_exp]
		_progress_bar.visible = required_exp > 0
		_progress_bar.value = 100.0 * float(_twigling.get_current_exp()) / float(required_exp) if required_exp > 0 else 0.0
	_recipe_section.visible = work_kind == GlobalConfig.WorkKind.CRAFT
	_recipe_list.clear()
	if _recipe_section.visible:
		for recipe_id: int in _twigling.get_learned_recipe_ids():
			var recipe := ConfigDb.recipe.get_recipe(recipe_id)
			var label := recipe.desc if recipe != null and not recipe.desc.is_empty() else "配方 %d" % recipe_id
			_recipe_list.add_item(label)
		if _recipe_list.item_count == 0:
			_recipe_list.add_item("尚未学会配方")
	_refresh_activity()


func _refresh_activity() -> void:
	if not is_instance_valid(_task_ctrl) or not is_instance_valid(_twigling):
		_activity_label.text = "主要状态：未知状态"
		_request_label.text = "所属任务：无"
		_order_label.text = "当前行动：无"
		return
	var activity := _task_ctrl.get_twigling_activity_snapshot(_twigling.actor_instance_id)
	_activity_label.text = "主要状态：%s" % TwiglingUiText.activity_state_text(int(activity["main_state"]))
	var request_id := StringName(String(activity["request_id"]))
	if request_id.is_empty():
		_request_label.text = "所属任务：无"
		_order_label.text = "当前行动：无"
		return
	var request_snapshot := _task_ctrl.get_request_snapshot(request_id)
	var order_kind := int(activity["order_kind"])
	var progress := "%d / %d" % [int(activity["progress_current"]), int(activity["progress_target"])]
	_request_label.text = "所属任务：%s · %s" % [TwiglingUiText.order_kind_text(order_kind), progress]
	var phase := TwiglingUiText.phase_text(order_kind, int(activity["order_phase"]))
	var wait_reason := TwiglingUiText.wait_reason_text(order_kind, int(activity["wait_reason"]))
	var detail := phase if wait_reason.is_empty() else "%s（%s）" % [phase, wait_reason]
	_order_label.text = "当前行动：%s · %s" % [detail, String(activity["order_id"])]
	if request_snapshot.is_empty():
		_request_label.text = "所属任务：已结束"


func _on_progression_changed(_previous: int, _current: int, _exp: int, _required: int) -> void:
	_refresh()


func _on_recipe_learned(_recipe_id: int) -> void:
	_refresh()


func _on_follow_learning_changed(twigling_id: StringName, _active: bool) -> void:
	if is_instance_valid(_twigling) and twigling_id == _twigling.actor_instance_id:
		_refresh_activity()
