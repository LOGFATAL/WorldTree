extends Control
class_name FacilityPanelCtrl

# Main 场景中唯一的公共物品 UI 会话。
@export var item_ui_session: ItemUiSessionCtrl = null

# 显示当前设施名称。
@onready var _facility_title: Label = %FacilityTitle

# 显示当前设施级最高优先级摘要。
@onready var _facility_status_label: Label = %FacilityStatusLabel

# 显示当前设施等级。
@onready var _level_label: Label = %LevelLabel

# 关闭当前设施面板的按钮。
@onready var _close_button: Button = %CloseButton

# 动态承载具体设施详情视图。
@onready var _detail_host: MarginContainer = %DetailHost

# 显示玩家背包。
@onready var _player_view: ItemContainerView = %PlayerInventoryView

# 显示公共操作和详情视图反馈。
@onready var _feedback_label: Label = %FeedbackLabel

# 当前绑定的玩家背包。
var _player_container: ItemContainerComp = null

# 当前设施提供的界面装配组件。
var _facility_ui_comp: FacilityUiComp = null

# 当前详情视图绑定的运行时目标。
var _detail_target: Node = null

# 当前动态创建的设施详情视图。
var _detail_view: FacilityDetailView = null

# 当前详情视图提供的设施容器绑定。
var _container_bindings: Array[ItemContainerBinding] = []


# 节点就绪时验证公共面板节点并监听界面请求。
# 形参：无。
func _ready() -> void:
	assert(item_ui_session != null, "FacilityPanelCtrl：缺少 ItemUiSessionCtrl。")
	assert(_facility_title != null, "FacilityPanelCtrl：缺少 FacilityTitle。")
	assert(_facility_status_label != null, "FacilityPanelCtrl：缺少 FacilityStatusLabel。")
	assert(_level_label != null, "FacilityPanelCtrl：缺少 LevelLabel。")
	assert(_close_button != null, "FacilityPanelCtrl：缺少 CloseButton。")
	assert(_detail_host != null, "FacilityPanelCtrl：缺少 DetailHost。")
	assert(_player_view != null, "FacilityPanelCtrl：缺少 PlayerInventoryView。")
	assert(_feedback_label != null, "FacilityPanelCtrl：缺少 FeedbackLabel。")

	_close_button.pressed.connect(_on_close_button_pressed)
	item_ui_session.feedback_requested.connect(_on_item_session_feedback_requested)
	UiStateService.facility_panel_open_requested.connect(_on_facility_panel_open_requested)
	hide()


# 响应 UiStateService 发出的设施面板打开请求。
# ctx：包含玩家和 FacilityUiComp 的交互上下文。
func _on_facility_panel_open_requested(ctx: InteractionCtx) -> void:
	var player := ctx.actor as PlayerCtrl
	var facility_ui := ctx.action_target as FacilityUiComp

	assert(player != null, "FacilityPanelCtrl：OPEN 交互者必须是 PlayerCtrl。")
	assert(player.item_container != null, "FacilityPanelCtrl：玩家缺少物品容器。")
	assert(facility_ui != null, "FacilityPanelCtrl：OPEN 目标必须是 FacilityUiComp。")
	assert(facility_ui.facility_comp != null, "FacilityPanelCtrl：FacilityUiComp 缺少设施身份。")
	assert(facility_ui.detail_scene != null, "FacilityPanelCtrl：FacilityUiComp 缺少详情场景。")
	assert(is_instance_valid(facility_ui.detail_target), "FacilityPanelCtrl：详情运行时目标无效。")
	assert(_detail_view == null, "FacilityPanelCtrl：打开新面板前旧详情视图没有清理。")

	var facility := ConfigDb.facility.get_facility(facility_ui.facility_comp.facility_id)
	assert(facility != null, "FacilityPanelCtrl：找不到设施目录配置。")

	_player_container = player.item_container
	_facility_ui_comp = facility_ui
	_detail_target = facility_ui.detail_target
	_facility_title.text = facility.name
	_refresh_facility_header()
	_feedback_label.text = ""

	_player_view.bind_container(_player_container)
	_create_detail_view()
	var session_result := item_ui_session.begin_session(player, _build_session_bindings())
	assert(session_result.succeeded, "FacilityPanelCtrl：启动公共物品会话失败：%s" % session_result.message)

	_detail_target.tree_exiting.connect(_on_detail_target_tree_exiting, CONNECT_ONE_SHOT)
	_facility_ui_comp.facility_status_changed.connect(_on_facility_status_changed)
	if _facility_ui_comp != _detail_target:
		_facility_ui_comp.tree_exiting.connect(_on_detail_target_tree_exiting, CONNECT_ONE_SHOT)
	show()


# 创建并初始化当前设施提供的详情视图。
# 形参：无。
func _create_detail_view() -> void:
	var instance := _facility_ui_comp.detail_scene.instantiate()
	var detail := instance as FacilityDetailView
	assert(detail != null, "FacilityPanelCtrl：detail_scene 根节点必须继承 FacilityDetailView。")

	_detail_host.add_child(detail)
	_detail_view = detail
	_detail_view.feedback_requested.connect(_on_detail_feedback_requested)
	_detail_view.setup(_detail_target, _player_container)
	_container_bindings.assign(_detail_view.get_container_bindings())


# 构建玩家背包和当前设施详情共同使用的容器绑定。
func _build_session_bindings() -> Array[ItemContainerBinding]:
	var bindings: Array[ItemContainerBinding] = []
	bindings.append(ItemContainerBinding.new(_player_view, _player_container, true, true, false))
	bindings.append_array(_container_bindings)
	return bindings


# 尝试归还鼠标物品并安全关闭当前设施面板。
# 形参：无。
func try_close_panel() -> SystemResult:
	if not visible:
		return SystemResult.success("设施面板已经关闭。")
	if UiStateService.active_modal != UiStateService.ModalUi.FACILITY:
		return SystemResult.failure("当前模态状态不是设施面板。")

	var prepare_result := item_ui_session.try_prepare_close()
	if not prepare_result.succeeded:
		_feedback_label.text = prepare_result.message
		return prepare_result

	return _close_after_prepare()


# 点击公共关闭按钮时关闭设施面板。
# 形参：无。
func _on_close_button_pressed() -> void:
	try_close_panel()


# 在鼠标物品已经安全归还后关闭设施面板。
func _close_after_prepare() -> SystemResult:
	assert(item_ui_session.is_cursor_empty(), "FacilityPanelCtrl：鼠标仍有物品时不能关闭面板。")

	_disconnect_detail_target()
	_clear_detail_view()
	_player_view.unbind_container()
	hide()
	item_ui_session.end_session()

	_player_container = null
	_facility_ui_comp = null
	_facility_title.text = ""
	_facility_status_label.text = ""
	_level_label.text = ""
	_feedback_label.text = ""
	_container_bindings.clear()

	var commit_result := UiStateService.commit_close(UiStateService.ModalUi.FACILITY)
	assert(commit_result.succeeded, "FacilityPanelCtrl：设施面板清理后提交关闭失败。")
	return SystemResult.success("设施面板已关闭。")


# 当前详情目标退出场景树时归还鼠标物品并关闭面板。
# 形参：无。
func _on_detail_target_tree_exiting() -> void:
	if not visible:
		return

	var prepare_result := item_ui_session.try_prepare_close(_get_detail_containers())
	if not prepare_result.succeeded:
		GameLog.warn(GameLog.UI, "设施退出场景时无法安置鼠标物品，已进入玩家恢复面板。", {
			"return_result": prepare_result.to_dictionary(),
		})

		_disconnect_detail_target()
		_clear_detail_view()
		_player_view.unbind_container()
		hide()

		_player_container = null
		_facility_ui_comp = null
		_facility_title.text = ""
		_facility_status_label.text = ""
		_level_label.text = ""
		_feedback_label.text = ""

		var recovery_result := UiStateService.recover_facility_to_player_panel()
		assert(recovery_result.succeeded, "FacilityPanelCtrl：进入玩家面板恢复模式失败。")
		return

	var close_result := _close_after_prepare()
	assert(close_result.succeeded, "FacilityPanelCtrl：设施退出后关闭面板失败。")


# 返回当前详情视图提供的全部设施容器，供目标失效时排除归还目标。
# 形参：无。
func _get_detail_containers() -> Array[ItemContainerComp]:
	var containers: Array[ItemContainerComp] = []
	for binding: ItemContainerBinding in _container_bindings:
		if is_instance_valid(binding.container):
			containers.append(binding.container)
	return containers


# 接收公共物品会话请求显示的操作反馈。
# message：需要显示给玩家的反馈文本。
func _on_item_session_feedback_requested(message: String) -> void:
	if visible:
		_feedback_label.text = message


# 接收具体详情视图请求显示的反馈。
# message：需要显示给玩家的反馈文本。
func _on_detail_feedback_requested(message: String) -> void:
	_feedback_label.text = message


# 从当前 FacilityUiComp 重新读取公共头部身份和摘要。
func _refresh_facility_header() -> void:
	if not is_instance_valid(_facility_ui_comp) or not is_instance_valid(_facility_ui_comp.facility_comp):
		return
	_level_label.text = "Lv.%d" % _facility_ui_comp.facility_comp.level
	_facility_status_label.text = FacilityStatusText.format_summary(
		_facility_ui_comp.get_facility_status_summary()
	)


# 领域来源或设施等级变化时刷新公共头部。
func _on_facility_status_changed() -> void:
	_refresh_facility_header()


# 清理并释放当前动态创建的详情视图。
# 形参：无。
func _clear_detail_view() -> void:
	if not is_instance_valid(_detail_view):
		_detail_view = null
		_container_bindings.clear()
		return

	_detail_view.teardown()
	if _detail_view.feedback_requested.is_connected(_on_detail_feedback_requested):
		_detail_view.feedback_requested.disconnect(_on_detail_feedback_requested)
	if _detail_view.get_parent() == _detail_host:
		_detail_host.remove_child(_detail_view)

	_detail_view.queue_free()
	_detail_view = null
	_container_bindings.clear()


# 断开公共面板对详情运行时目标的监听。
# 形参：无。
func _disconnect_detail_target() -> void:
	if is_instance_valid(_detail_target):
		if _detail_target.tree_exiting.is_connected(_on_detail_target_tree_exiting):
			_detail_target.tree_exiting.disconnect(_on_detail_target_tree_exiting)
	if is_instance_valid(_facility_ui_comp):
		if _facility_ui_comp.facility_status_changed.is_connected(_on_facility_status_changed):
			_facility_ui_comp.facility_status_changed.disconnect(_on_facility_status_changed)
		if _facility_ui_comp.tree_exiting.is_connected(_on_detail_target_tree_exiting):
			_facility_ui_comp.tree_exiting.disconnect(_on_detail_target_tree_exiting)

	_detail_target = null
