extends FacilityDetailView
class_name WorldTreeView

# 显示世界树当前等级。
@onready var _level_label: Label = %LevelLabel

# 显示等待夜晚完成的升级状态。
@onready var _pending_label: Label = %PendingLabel

# 显示中央淡水当前数量和容量。
@onready var _water_amount_label: Label = %WaterAmountLabel

# 直接复用通用加工视图显示净水配方、污水输入和中央水槽 output。
@onready var _processing_view: ProcessingView = %ProcessingView

# 显示下一目标等级或最高等级状态。
@onready var _next_level_label: Label = %NextLevelLabel

# 动态承载升级材料需求 Label。
@onready var _requirement_list: VBoxContainer = %RequirementList

# 提交世界树升级。
@onready var _upgrade_button: Button = %UpgradeButton

# 当前视图绑定的世界树控制器。
var _ctrl: WorldTreeCtrl = null

# 当前玩家的真实背包。
var _player_container: ItemContainerComp = null

# 暴露给公共设施面板的污水 input 和中央水槽绑定。
var _container_bindings: Array[ItemContainerBinding] = []


# 节点就绪时验证场景中的必要控件。形参：无。
func _ready() -> void:
	assert(_level_label != null, "WorldTreeView：缺少 LevelLabel。")
	assert(_pending_label != null, "WorldTreeView：缺少 PendingLabel。")
	assert(_water_amount_label != null, "WorldTreeView：缺少 WaterAmountLabel。")
	assert(_processing_view != null, "WorldTreeView：缺少 ProcessingView。")
	assert(_next_level_label != null, "WorldTreeView：缺少 NextLevelLabel。")
	assert(_requirement_list != null, "WorldTreeView：缺少 RequirementList。")
	assert(_upgrade_button != null, "WorldTreeView：缺少 UpgradeButton。")


# 打开设施面板时绑定世界树控制器、玩家背包和中央水槽。
# detail_target：FacilityUiComp 提供的 WorldTreeCtrl。
# player_container：当前玩家的真实背包。
func setup(detail_target: Node, player_container: ItemContainerComp) -> void:
	assert(is_node_ready(), "WorldTreeView：必须在节点就绪后执行 setup。")
	assert(_ctrl == null, "WorldTreeView：重复执行了 setup。")

	var ctrl := detail_target as WorldTreeCtrl
	assert(ctrl != null, "WorldTreeView：detail_target 必须是 WorldTreeCtrl。")
	assert(is_instance_valid(player_container), "WorldTreeView：缺少玩家背包。")

	_ctrl = ctrl
	_player_container = player_container
	_processing_view.setup(_ctrl.processing_comp, _player_container)
	_processing_view.feedback_requested.connect(_on_processing_feedback_requested)
	_container_bindings.assign(_processing_view.get_container_bindings())

	_connect_signals()
	_refresh()


# 关闭面板时断开信号、解绑水槽并清理运行时引用。形参：无。
func teardown() -> void:
	_disconnect_signals()
	if _processing_view.feedback_requested.is_connected(_on_processing_feedback_requested):
		_processing_view.feedback_requested.disconnect(_on_processing_feedback_requested)
	_processing_view.teardown()
	_clear_requirements()
	_container_bindings.clear()
	_ctrl = null
	_player_container = null


# 返回公共设施面板可以操作的世界树净水容器绑定。形参：无。
func get_container_bindings() -> Array[ItemContainerBinding]:
	assert(_ctrl != null, "WorldTreeView：必须先执行 setup。")
	return _container_bindings


# 连接玩家背包、水槽、控制器和按钮信号。形参：无。
func _connect_signals() -> void:
	_player_container.item_amount_changed.connect(_on_item_amount_changed)
	_ctrl.water_container.item_amount_changed.connect(_on_item_amount_changed)
	_ctrl.upgrade_submitted.connect(_on_upgrade_submitted)
	_ctrl.upgrade_completed.connect(_on_upgrade_completed)
	_upgrade_button.pressed.connect(_on_upgrade_button_pressed)


# 断开当前视图建立的全部运行时信号。形参：无。
func _disconnect_signals() -> void:
	if is_instance_valid(_player_container):
		if _player_container.item_amount_changed.is_connected(_on_item_amount_changed):
			_player_container.item_amount_changed.disconnect(_on_item_amount_changed)

	if is_instance_valid(_ctrl):
		if _ctrl.water_container.item_amount_changed.is_connected(_on_item_amount_changed):
			_ctrl.water_container.item_amount_changed.disconnect(_on_item_amount_changed)
		if _ctrl.upgrade_submitted.is_connected(_on_upgrade_submitted):
			_ctrl.upgrade_submitted.disconnect(_on_upgrade_submitted)
		if _ctrl.upgrade_completed.is_connected(_on_upgrade_completed):
			_ctrl.upgrade_completed.disconnect(_on_upgrade_completed)

	if _upgrade_button.pressed.is_connected(_on_upgrade_button_pressed):
		_upgrade_button.pressed.disconnect(_on_upgrade_button_pressed)


# 根据世界树和玩家的真实状态完整刷新界面。形参：无。
func _refresh() -> void:
	if not is_instance_valid(_ctrl) or not is_instance_valid(_player_container):
		return

	_level_label.text = "世界树 Lv%d" % _ctrl.get_current_level()
	_water_amount_label.text = "%d / %d" % [
		_ctrl.water_container.get_amount(WorldTreeCtrl.WATER_ITEM_ID),
		_get_water_capacity()
	]
	_clear_requirements()

	if _ctrl.has_pending_upgrade():
		_pending_label.text = "将在今晚完成 Lv%d" % _ctrl.pending_upgrade_level
		_next_level_label.text = "升级已经提交"
		_upgrade_button.visible = true
		_upgrade_button.disabled = true
		_upgrade_button.text = "等待夜晚"
		return

	var info := _ctrl.get_next_upgrade_info()
	if info == null:
		_pending_label.text = ""
		_next_level_label.text = "已达到当前最高等级"
		_upgrade_button.visible = false
		return

	_pending_label.text = ""
	_next_level_label.text = "下一等级：Lv%d" % _ctrl.get_next_level()
	_refresh_requirements(_ctrl.get_next_upgrade_costs())

	var validation := _ctrl.can_submit_upgrade(_player_container)
	_upgrade_button.visible = true
	_upgrade_button.disabled = not validation.succeeded
	_upgrade_button.text = "提交升级"


# 根据汇总后的升级消耗动态建立需求文本。
# costs：物品 ID 到需求数量的映射。
func _refresh_requirements(costs: Dictionary[int, int]) -> void:
	for item_id: int in costs:
		var required_amount: int = costs[item_id]
		var current_amount := (
			_ctrl.water_container.get_amount(item_id)
			if item_id == WorldTreeCtrl.WATER_ITEM_ID
			else _player_container.get_amount(item_id)
		)
		var display_name := ConfigDb.item.get_display_name(item_id)
		if display_name.is_empty():
			display_name = "物品 %d" % item_id

		var requirement_label := Label.new()
		requirement_label.text = "%s：%d / %d" % [
			display_name,
			current_amount,
			required_amount
		]
		_requirement_list.add_child(requirement_label)


# 清理上一次刷新动态建立的全部需求文本。形参：无。
func _clear_requirements() -> void:
	for child: Node in _requirement_list.get_children():
		_requirement_list.remove_child(child)
		child.queue_free()


# 查询当前世界树等级下中央水槽的容量。形参：无。
func _get_water_capacity() -> int:
	var slot_info := ConfigDb.facility.get_storage_slot(
		_ctrl.facility_comp.facility_id,
		_ctrl.get_current_level(),
		_ctrl.water_storage_binder.storage_key,
		0
	)
	assert(slot_info != null, "WorldTreeView：当前等级缺少世界树水槽配置。")

	if slot_info.max_stack > 0:
		return slot_info.max_stack
	return ConfigDb.item.get_max_stack(WorldTreeCtrl.WATER_ITEM_ID)


# 玩家背包或世界树淡水数量变化时刷新界面。
# _item_id：发生变化的物品 ID。
# _previous_amount：变化前数量。
# _current_amount：变化后数量。
func _on_item_amount_changed(_item_id: int, _previous_amount: int, _current_amount: int) -> void:
	_refresh()


# 提交升级后刷新 pending 和按钮状态。
# _target_level：已经提交的目标等级。
func _on_upgrade_submitted(_target_level: int) -> void:
	_refresh()


# 完成升级后刷新等级、水槽容量和最高等级状态。
# _previous_level：升级前等级。
# _current_level：升级后等级。
func _on_upgrade_completed(_previous_level: int, _current_level: int) -> void:
	_refresh()


# 转发内嵌 ProcessingView 的命令结果给公共设施面板。
# message：通用加工视图产生的玩家反馈。
func _on_processing_feedback_requested(message: String) -> void:
	feedback_requested.emit(message)


# 点击升级按钮时提交升级并请求公共面板显示结果。形参：无。
func _on_upgrade_button_pressed() -> void:
	var result := _ctrl.try_submit_upgrade(_player_container)
	feedback_requested.emit(result.message)
	_refresh()
