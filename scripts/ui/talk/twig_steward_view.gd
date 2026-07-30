extends TalkView
class_name TwigStewardView

# 枝管家专属 TALK 内容：显示巢庭状态和成本，并把培育命令转交给 TwigNestCtrl。

# 首页菜单。
@onready var _menu_view: VBoxContainer = %MenuView

# 培育详情页。
@onready var _cultivation_view: VBoxContainer = %CultivationView

# 只承载继续/返回命令的聊天页。
@onready var _chat_view: VBoxContainer = %ChatView

# 打开小人管理窗口的按钮。
@onready var _management_button: Button = %ManagementButton

# 进入聊天页并请求下一句的按钮。
@onready var _chat_button: Button = %ChatButton

# 在聊天页继续请求下一句的按钮。
@onready var _continue_button: Button = %ContinueButton

# 从聊天页返回服务菜单的按钮。
@onready var _chat_back_button: Button = %ChatBackButton

# 进入培育详情页的按钮。
@onready var _open_cultivation_button: Button = %OpenCultivationButton

# 离开 TALK 的按钮。
@onready var _leave_button: Button = %LeaveButton

# 返回首页的按钮。
@onready var _back_button: Button = %BackButton

# 提交付费培育的按钮。
@onready var _cultivate_button: Button = %CultivateButton

# 显示名册占用和巢庭容量。
@onready var _capacity_label: Label = %CapacityLabel

# 显示首次出生和当前 pending 状态。
@onready var _pending_label: Label = %PendingLabel

# 显示当前默认培育类型。
@onready var _type_label: Label = %TypeLabel

# 动态显示每项成本拥有量与需求量。
@onready var _cost_list: VBoxContainer = %CostList

# 显示本次命令结果。
@onready var _feedback_label: Label = %FeedbackLabel

# 当前业务目标。
var _steward: TwigStewardCtrl = null

# 当前巢庭领域所有者。
var _nest: TwigNestCtrl = null

# 当前玩家。
var _player: PlayerCtrl = null


# 绑定枝管家、玩家和所有实时刷新信号。
# talk_target：必须是已经绑定巢庭的 TwigStewardCtrl。
# player：当前交谈玩家。
func setup(talk_target: Node, player: PlayerCtrl) -> void:
	_steward = talk_target as TwigStewardCtrl
	_player = player
	assert(is_instance_valid(_steward), "TwigStewardView：talk_target 必须是 TwigStewardCtrl。")
	assert(is_instance_valid(_player), "TwigStewardView：缺少 PlayerCtrl。")
	_nest = _steward.get_twig_nest_ctrl()
	assert(is_instance_valid(_nest), "TwigStewardView：枝管家尚未绑定巢庭。")

	_open_cultivation_button.pressed.connect(_on_open_cultivation_pressed)
	_management_button.pressed.connect(_on_management_pressed)
	_chat_button.pressed.connect(_on_chat_pressed)
	_continue_button.pressed.connect(_on_continue_pressed)
	_chat_back_button.pressed.connect(_on_chat_back_pressed)
	_leave_button.pressed.connect(_on_leave_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_cultivate_button.pressed.connect(_on_cultivate_pressed)
	_nest.nest_state_changed.connect(_refresh)
	_nest.tree_exiting.connect(_on_domain_target_exiting, CONNECT_ONE_SHOT)
	_nest.roster_ctrl.twigling_created.connect(_on_twigling_created)
	_nest.facility_comp.level_changed.connect(_on_level_changed)
	_player.item_container.item_amount_changed.connect(_on_item_amount_changed)
	_nest.world_tree_ctrl.water_container.item_amount_changed.connect(_on_item_amount_changed)
	if is_instance_valid(_nest.water_network_ctrl):
		_nest.water_network_ctrl.reserve_changed.connect(_on_reserve_changed)
	_menu_view.show()
	_cultivation_view.hide()
	_chat_view.hide()
	_feedback_label.text = ""
	_refresh()

# 断开全部运行时信号并清理目标引用，不改变巢庭领域状态。
# 形参：无。
func teardown() -> void:
	if is_instance_valid(_nest):
		if _nest.tree_exiting.is_connected(_on_domain_target_exiting):
			_nest.tree_exiting.disconnect(_on_domain_target_exiting)
		if _nest.nest_state_changed.is_connected(_refresh):
			_nest.nest_state_changed.disconnect(_refresh)
		if is_instance_valid(_nest.roster_ctrl) and _nest.roster_ctrl.twigling_created.is_connected(_on_twigling_created):
			_nest.roster_ctrl.twigling_created.disconnect(_on_twigling_created)
		if is_instance_valid(_nest.facility_comp) and _nest.facility_comp.level_changed.is_connected(_on_level_changed):
			_nest.facility_comp.level_changed.disconnect(_on_level_changed)
		if is_instance_valid(_nest.world_tree_ctrl) and is_instance_valid(_nest.world_tree_ctrl.water_container):
			var water_signal := _nest.world_tree_ctrl.water_container.item_amount_changed
			if water_signal.is_connected(_on_item_amount_changed):
				water_signal.disconnect(_on_item_amount_changed)
		if is_instance_valid(_nest.water_network_ctrl):
			if _nest.water_network_ctrl.reserve_changed.is_connected(_on_reserve_changed):
				_nest.water_network_ctrl.reserve_changed.disconnect(_on_reserve_changed)
	if is_instance_valid(_player) and is_instance_valid(_player.item_container):
		if _player.item_container.item_amount_changed.is_connected(_on_item_amount_changed):
			_player.item_container.item_amount_changed.disconnect(_on_item_amount_changed)
	_steward = null
	_nest = null
	_player = null


# 刷新容量、pending、类型、成本和培育按钮状态。
# 形参：无。
func _refresh() -> void:
	if not is_instance_valid(_nest) or not is_instance_valid(_player):
		return
	_capacity_label.text = "小人：%d / %d" % [_nest.get_occupied_count(), _nest.get_capacity()]
	_pending_label.text = _get_pending_text()
	var type_id := _nest.get_default_type_id()
	var type_info := ConfigDb.twigling.get_type(type_id)
	_type_label.text = "培育类型：%s" % (type_info.name if type_info != null else "不可用")
	_rebuild_cost_list()
	_cultivate_button.disabled = not _nest.can_submit_cultivation(_player.item_container).succeeded


# 重建当前配置成本的拥有量与需求量列表。
# 形参：无。
func _rebuild_cost_list() -> void:
	for child: Node in _cost_list.get_children():
		child.queue_free()
	var central_water_cost := 0
	for cost: ItemStack in _nest.get_current_cultivation_costs():
		var owned := _nest.get_available_water(_player.item_container)
		if cost.item_id != TwigNestCtrl.WATER_ITEM_ID:
			owned = _player.item_container.get_amount(cost.item_id)
		else:
			central_water_cost = maxi(cost.amount - _player.item_container.get_amount(cost.item_id), 0)
		var label := Label.new()
		label.text = "%s：%d / %d" % [ConfigDb.item.get_display_name(cost.item_id), owned, cost.amount]
		_cost_list.add_child(label)
	if is_instance_valid(_nest.water_network_ctrl) and _nest.water_network_ctrl.is_network_enabled() \
		and _nest.water_network_ctrl.would_breach_minimum_reserve(central_water_cost):
		var warning := Label.new()
		warning.text = "提交后将低于最低保留量"
		_cost_list.add_child(warning)


# 返回当前首次出生和 pending 的玩家可读文本。
# 形参：无。
func _get_pending_text() -> String:
	match _nest.get_pending_kind():
		TwigNestCtrl.PendingKind.FIRST_FREE:
			return "首次培育将在下一个夜晚完成"
		TwigNestCtrl.PendingKind.PAID:
			return "已有培育等待夜晚完成"
		_:
			return "当前没有等待中的培育"


# 打开培育详情页。
# 形参：无。
func _on_open_cultivation_pressed() -> void:
	_menu_view.hide()
	_cultivation_view.show()
	_refresh()


# 请求公共 TALK 外壳同步交接到小人管理窗口。
func _on_management_pressed() -> void:
	twigling_management_requested.emit(_steward)


# 进入聊天页并请求结算下一句配置对白。
func _on_chat_pressed() -> void:
	_menu_view.hide()
	_cultivation_view.hide()
	_chat_view.show()
	next_dialog_requested.emit()


# 在聊天页继续请求下一句配置对白。
func _on_continue_pressed() -> void:
	next_dialog_requested.emit()


# 返回服务菜单，不请求对白也不推进进度。
func _on_chat_back_pressed() -> void:
	_chat_view.hide()
	_menu_view.show()


# 请求公共 TALK 外壳关闭。
# 形参：无。
func _on_leave_pressed() -> void:
	close_requested.emit()


# 返回枝管家首页菜单。
# 形参：无。
func _on_back_pressed() -> void:
	_cultivation_view.hide()
	_menu_view.show()


# 把一次培育请求转交给巢庭并显示结果。
# 形参：无。
func _on_cultivate_pressed() -> void:
	var result := _nest.try_submit_cultivation(_player.item_container)
	_feedback_label.text = result.message
	_refresh()


# 任意相关物品数量变化后刷新当前详情。
# _item_id：变化的物品 ID；当前全部统一刷新。
# _previous：变化前数量。
# _current：变化后数量。
func _on_item_amount_changed(_item_id: int, _previous: int, _current: int) -> void:
	_refresh()


func _on_reserve_changed(_value: int) -> void:
	_refresh()


# 名册创建嫩枝后刷新容量。
# _twigling：刚完成创建的小人。
func _on_twigling_created(_twigling: TwiglingCtrl) -> void:
	_refresh()


# 巢庭设施等级变化后刷新容量和可用状态。
# _previous：变化前等级。
# _current：变化后等级。
func _on_level_changed(_previous: int, _current: int) -> void:
	_refresh()


# 巢庭领域目标失效时请求公共 TALK 外壳安全关闭。
# 形参：无。
func _on_domain_target_exiting() -> void:
	close_requested.emit()
