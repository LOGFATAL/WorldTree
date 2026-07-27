extends Control
class_name RepairOverlay

# 非模态设施修复视图：显示材料、发起正式 REPAIR 交互并跟随世界锚点。
# 它不直接扣材料、修改设施等级或决定修复事务。

const VIEWPORT_MARGIN: float = WorldOverlayPositioner.VIEWPORT_MARGIN
const ANCHOR_GAP: float = WorldOverlayPositioner.ANCHOR_GAP

# 修复内容的可视面板。
@onready var _repair_panel: PanelContainer = %RepairPanel

# 显示当前设施名称。
@onready var _facility_name_label: Label = %FacilityNameLabel

# 显示当前是否满足修复条件。
@onready var _status_label: Label = %StatusLabel

# 动态承载每一种修复材料行。
@onready var _requirement_list: VBoxContainer = %RequirementList

# 通过正式交互链发起修复的按钮。
@onready var _repair_button: Button = %RepairButton

# 显示最近一次修复请求反馈。
@onready var _feedback_label: Label = %FeedbackLabel

# 当前 Overlay 对应的交互区域。
var _interactable: InteractableComp = null

# 当前 Overlay 展示的修复能力组件。
var _repair_comp: FacilityRepairComp = null

# 当前发起修复并提供背包的玩家。
var _player: PlayerCtrl = null


# 节点就绪时验证控件、连接按钮并保持隐藏。
# 形参：无。
func _ready() -> void:
	assert(_repair_panel != null, "RepairOverlay：缺少 RepairPanel。")
	assert(_facility_name_label != null, "RepairOverlay：缺少 FacilityNameLabel。")
	assert(_status_label != null, "RepairOverlay：缺少 StatusLabel。")
	assert(_requirement_list != null, "RepairOverlay：缺少 RequirementList。")
	assert(_repair_button != null, "RepairOverlay：缺少 RepairButton。")
	assert(_feedback_label != null, "RepairOverlay：缺少 FeedbackLabel。")

	_repair_button.pressed.connect(_on_repair_button_pressed)
	visible = false
	set_process(false)


# 绑定当前破损设施和玩家，并开始显示与刷新。
# interactable：当前最近的修复交互区域。
# repair_comp：交互区域指向的设施修复组件。
# player：当前玩家及其真实背包。
func show_repair(interactable: InteractableComp, repair_comp: FacilityRepairComp, player: PlayerCtrl) -> void:
	assert(interactable != null, "RepairOverlay：不能绑定空 InteractableComp。")
	assert(repair_comp != null, "RepairOverlay：不能绑定空 FacilityRepairComp。")
	assert(player != null and player.item_container != null, "RepairOverlay：缺少有效玩家背包。")

	if _interactable == interactable and _repair_comp == repair_comp and _player == player:
		_refresh()
		visible = true
		set_process(true)
		return

	clear_repair()
	_interactable = interactable
	_repair_comp = repair_comp
	_player = player

	_player.item_container.item_amount_changed.connect(_on_player_item_amount_changed)
	if is_instance_valid(_repair_comp.water_network_ctrl):
		_repair_comp.water_network_ctrl.supply_changed.connect(_refresh)
		_repair_comp.water_network_ctrl.reserve_changed.connect(_on_reserve_changed)
	_interactable.tree_exiting.connect(_on_target_tree_exiting, CONNECT_ONE_SHOT)
	InteractionService.interaction_request_finished.connect(_on_interaction_request_finished)

	_feedback_label.text = ""
	_refresh()
	visible = true
	set_process(true)


# 解绑当前设施和玩家，并隐藏修复视图。
# 形参：无。
func clear_repair() -> void:
	if is_instance_valid(_player) and is_instance_valid(_player.item_container):
		if _player.item_container.item_amount_changed.is_connected(_on_player_item_amount_changed):
			_player.item_container.item_amount_changed.disconnect(_on_player_item_amount_changed)
	if is_instance_valid(_interactable):
		if _interactable.tree_exiting.is_connected(_on_target_tree_exiting):
			_interactable.tree_exiting.disconnect(_on_target_tree_exiting)
	if InteractionService.interaction_request_finished.is_connected(_on_interaction_request_finished):
		InteractionService.interaction_request_finished.disconnect(_on_interaction_request_finished)
	if is_instance_valid(_repair_comp) and is_instance_valid(_repair_comp.water_network_ctrl):
		if _repair_comp.water_network_ctrl.supply_changed.is_connected(_refresh):
			_repair_comp.water_network_ctrl.supply_changed.disconnect(_refresh)
		if _repair_comp.water_network_ctrl.reserve_changed.is_connected(_on_reserve_changed):
			_repair_comp.water_network_ctrl.reserve_changed.disconnect(_on_reserve_changed)

	_interactable = null
	_repair_comp = null
	_player = null
	_feedback_label.text = ""
	_clear_requirement_rows()
	visible = false
	set_process(false)


# 显示期间逐帧把面板放到设施锚点上方并限制在视口内。
# _delta：Godot 传入的帧间隔；当前定位不直接使用。
func _process(_delta: float) -> void:
	if not is_instance_valid(_repair_comp) or not is_instance_valid(_repair_comp.repair_ui_anchor):
		clear_repair()
		return

	WorldOverlayPositioner.update_panel(_repair_panel, _repair_comp.repair_ui_anchor, get_viewport_rect())


# 重新读取设施名称、材料数量和当前修复预检结果。
# 形参：无。
func _refresh() -> void:
	if not is_instance_valid(_repair_comp) or not is_instance_valid(_player):
		return

	var facility := ConfigDb.facility.get_facility(_repair_comp.facility_comp.facility_id)
	_facility_name_label.text = facility.name if facility != null else "破损设施"
	_clear_requirement_rows()

	var central_water_cost := 0
	for cost: ItemStack in _repair_comp.get_repair_costs():
		var current_amount := _player.item_container.get_amount(cost.item_id)
		if cost.item_id == FacilityRepairComp.WATER_ITEM_ID:
			central_water_cost = maxi(cost.amount - current_amount, 0)
		var item_name := ConfigDb.item.get_display_name(cost.item_id)
		if item_name.is_empty():
			item_name = "物品 %d" % cost.item_id

		var row := Label.new()
		row.text = "%s  %d / %d" % [item_name, current_amount, cost.amount]
		_requirement_list.add_child(row)
	if is_instance_valid(_repair_comp.water_network_ctrl) and _repair_comp.water_network_ctrl.is_network_enabled() \
		and _repair_comp.water_network_ctrl.would_breach_minimum_reserve(central_water_cost):
		var warning := Label.new()
		warning.text = "提交后将低于最低保留量"
		_requirement_list.add_child(warning)

	var validation := _repair_comp.can_repair(_player.item_container)
	_status_label.text = "材料已满足" if validation.succeeded else validation.message
	_repair_button.disabled = not validation.succeeded


# 删除当前动态创建的全部材料行。
# 形参：无。
func _clear_requirement_rows() -> void:
	for child: Node in _requirement_list.get_children():
		_requirement_list.remove_child(child)
		child.queue_free()


# 点击修复按钮时通过当前 InteractableComp 发起正式 PRIMARY 请求。
# 形参：无。
func _on_repair_button_pressed() -> void:
	if not is_instance_valid(_interactable) or not is_instance_valid(_player):
		return
	_interactable.request_interaction(_player, GlobalConfig.InteractCmd.PRIMARY)


# 玩家背包物品数量变化时刷新材料行和按钮状态。
# _item_id：发生变化的物品 ID；当前视图统一刷新全部材料。
# _previous_amount：变化前数量；当前视图不直接使用。
# _current_amount：变化后数量；当前视图不直接使用。
func _on_player_item_amount_changed(_item_id: int, _previous_amount: int, _current_amount: int) -> void:
	_refresh()


func _on_reserve_changed(_value: int) -> void:
	_refresh()


# 接收当前修复交互的同步返回结果并显示反馈。
# ctx：刚刚完成 Handler 返回的交互上下文。
# result：当前交互的同步结果。
func _on_interaction_request_finished(ctx: InteractionCtx, result: SystemResult) -> void:
	if ctx.target != _interactable or ctx.act != GlobalConfig.InteractAct.REPAIR:
		return
	_feedback_label.text = result.message
	if is_instance_valid(_repair_comp) and _repair_comp.facility_comp.level == 0:
		_refresh()


# 当前设施退出场景树时立即解绑并隐藏 Overlay。
# 形参：无。
func _on_target_tree_exiting() -> void:
	clear_repair()
