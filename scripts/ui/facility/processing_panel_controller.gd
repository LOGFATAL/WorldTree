extends Control
class_name ProcessingPanelController

# 设施面板中的容器角色。
enum ContainerRole {
	# 玩家背包，可以作为来源、目标以及不同物品交换目标。
	PLAYER,

	# 设施输入仓，可以作为来源和目标。
	INPUT,

	# 设施输出仓，只能作为手动物品转移的来源。
	OUTPUT,
}

# 鼠标容器唯一槽位的稳定 ID。
const CURSOR_SLOT_ID: int = 0

# 鼠标实际持有物品的单槽容器。
@onready var _cursor_container: ItemContainerComp = $CursorContainer

# 跟随鼠标显示当前真实持有物品的槽位视图。
@onready var _cursor_item_view: ItemSlotView = $CursorItemView

# 显示设施输入仓的容器视图。
@onready var _input_view: ItemContainerView = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/StorageRow/InputView

# 显示设施输出仓的容器视图。
@onready var _output_view: ItemContainerView = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/StorageRow/OutputView

# 显示玩家背包的容器视图。
@onready var _player_view: ItemContainerView = $Center/WindowPanel/PanelMargin/RootVBox/PlayerCenter/PlayerInventoryView

# 显示物品操作结果的反馈文本。
@onready var _feedback_label: Label = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/FeedbackLabel

# 显示当前设施名称。
@onready var _facility_title: Label = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/FacilityHeader/FacilityTitle

# 显示当前加工状态。
@onready var _status_label: Label = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/FacilityHeader/StatusLabel

# 选择当前准备加工的配方。
@onready var _recipe_option: OptionButton = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/RecipeRow/RecipeOption

# 显示加工等待、剩余时间或阻塞状态。
@onready var _process_label: Label = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/StorageRow/ActionCenter/ActionVBox/ProcessLabel

# 显示当前加工完成比例。
@onready var _progress_bar: ProgressBar = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/StorageRow/ActionCenter/ActionVBox/ProgressBar

# 启动当前选中配方的加工按钮。
@onready var _start_button: Button = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/StorageRow/ActionCenter/ActionVBox/StartButton

# 安全关闭当前设施面板的按钮。
@onready var _close_button: Button = $Center/WindowPanel/PanelMargin/RootVBox/FacilityCenter/ProcessingView/FacilityHeader/CloseButton

# 鼠标当前物品最初来自的容器，用于右键取消和关闭面板时归还。
var _cursor_origin_container: ItemContainerComp = null

# 鼠标当前物品最初来自的槽位 ID；-1 表示没有来源。
var _cursor_origin_slot_id: int = -1

# 当前面板绑定的玩家背包。
var _player_container: ItemContainerComp = null

# 当前面板绑定的设施输入仓。
var _input_container: ItemContainerComp = null

# 当前面板绑定的设施输出仓。
var _output_container: ItemContainerComp = null

# 当前面板绑定的设施加工组件。
var _processing_comp: ProcessingComp = null

# 当前 OptionButton 选中的配方 ID。
var _selected_recipe_id: int = 0

# 当前被设施面板暂停输入和移动的玩家。
var _active_player: PlayerController = null

# 打开面板前玩家原本的进程模式，关闭时需要原样恢复。
var _player_previous_process_mode: int = Node.PROCESS_MODE_INHERIT


# 节点就绪时验证鼠标容器，并保持面板初始关闭。
# 形参：无。
func _ready() -> void:
	assert(_cursor_container != null, "ProcessingPanelController：缺少 CursorContainer。")
	assert(_cursor_container.get_slot_count() == 1, "ProcessingPanelController：鼠标容器必须只有一个槽位。")
	assert(_cursor_item_view != null, "ProcessingPanelController：缺少 CursorItemView。")
	assert(_input_view != null, "ProcessingPanelController：缺少 InputView。")
	assert(_output_view != null, "ProcessingPanelController：缺少 OutputView。")
	assert(_player_view != null, "ProcessingPanelController：缺少 PlayerInventoryView。")
	assert(_feedback_label != null, "ProcessingPanelController：缺少 FeedbackLabel。")
	assert(_facility_title != null, "ProcessingPanelController：缺少 FacilityTitle。")
	assert(_status_label != null, "ProcessingPanelController：缺少 StatusLabel。")
	assert(_recipe_option != null, "ProcessingPanelController：缺少 RecipeOption。")
	assert(_process_label != null, "ProcessingPanelController：缺少 ProcessLabel。")
	assert(_progress_bar != null, "ProcessingPanelController：缺少 ProgressBar。")
	assert(_start_button != null, "ProcessingPanelController：缺少 StartButton。")
	assert(_close_button != null, "ProcessingPanelController：缺少 CloseButton。")

	_start_button.pressed.connect(_on_start_button_pressed)
	_close_button.pressed.connect(_on_close_button_pressed)
	_recipe_option.item_selected.connect(_on_recipe_option_selected)
	_input_view.slot_clicked.connect(_on_container_slot_clicked.bind(ContainerRole.INPUT))
	_output_view.slot_clicked.connect(_on_container_slot_clicked.bind(ContainerRole.OUTPUT))
	_player_view.slot_clicked.connect(_on_container_slot_clicked.bind(ContainerRole.PLAYER))
	UiStateService.facility_panel_open_requested.connect(_on_facility_panel_open_requested)
	UiStateService.facility_panel_close_requested.connect(_on_facility_panel_close_requested)
	_cursor_container.slot_changed.connect(_on_cursor_slot_changed)
	_cursor_item_view.setup(CURSOR_SLOT_ID, null)
	set_process(false)
	hide()


# 面板显示期间刷新鼠标物品位置和加工状态。
# _delta：Godot 传入的帧间隔，本函数不直接使用。
func _process(_delta: float) -> void:
	if not visible:
		return

	if _cursor_item_view.visible:
		_update_cursor_item_position()

	_refresh_processing_controls()


# 更新鼠标物品视图的位置，并确保它完整留在窗口范围内。
# 形参：无。
func _update_cursor_item_position() -> void:
	var mouse_position := get_viewport().get_mouse_position()
	var view_size := _cursor_item_view.size
	var viewport_size := get_viewport_rect().size
	var target_position := mouse_position + Vector2(12, 12)

	if target_position.x + view_size.x > viewport_size.x:
		target_position.x = mouse_position.x - view_size.x - 12.0
	if target_position.y + view_size.y > viewport_size.y:
		target_position.y = mouse_position.y - view_size.y - 12.0

	var max_x := maxf(viewport_size.x - view_size.x, 0.0)
	var max_y := maxf(viewport_size.y - view_size.y, 0.0)
	target_position.x = clampf(target_position.x, 0.0, max_x)
	target_position.y = clampf(target_position.y, 0.0, max_y)

	_cursor_item_view.global_position = target_position


# 面板打开时处理右键归还和 Esc 安全关闭。
# event：Godot 传入的全局输入事件。
func _input(event: InputEvent) -> void:
	if not visible:
		return

	var mouse_event := event as InputEventMouseButton
	if mouse_event != null and mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_RIGHT:
		var return_result := try_return_cursor_item()
		_feedback_label.text = return_result.message
		get_viewport().set_input_as_handled()
		return

	var key_event := event as InputEventKey
	if key_event != null and key_event.pressed and not key_event.echo and key_event.keycode == KEY_ESCAPE:
		var close_result := try_close_panel()
		if not close_result.succeeded:
			_feedback_label.text = close_result.message
		get_viewport().set_input_as_handled()


# 响应 UiStateService 的设施面板打开请求。
# ctx：包含玩家和设施运行时目标的交互上下文。
func _on_facility_panel_open_requested(ctx: InteractionCtx) -> void:
	var player := ctx.actor as PlayerController
	var processing := ctx.action_target as ProcessingComp

	assert(player != null, "ProcessingPanelController：OPEN 交互者必须是 PlayerController。")
	assert(player.item_container != null, "ProcessingPanelController：玩家缺少物品容器。")
	assert(processing != null, "ProcessingPanelController：OPEN 目标必须是 ProcessingComp。")
	assert(processing.input_container != null, "ProcessingPanelController：加工组件缺少输入仓。")
	assert(processing.output_container != null, "ProcessingPanelController：加工组件缺少输出仓。")

	_disconnect_processing_target()
	_processing_comp = processing
	_processing_comp.tree_exiting.connect(
		_on_processing_target_tree_exiting,
		CONNECT_ONE_SHOT
	)
	_processing_comp.processing_completed.connect(_on_processing_completed)

	bind_containers(
		player.item_container,
		processing.input_container,
		processing.output_container
	)
	_setup_processing_view()

	_active_player = player
	_player_previous_process_mode = player.process_mode
	player.process_mode = Node.PROCESS_MODE_DISABLED

	show()
	set_process(true)


# 请求安全关闭当前设施面板。
# 形参：无。
func try_close_panel() -> SystemResult:
	if not visible:
		return SystemResult.success("设施面板已经关闭。")

	var prepare_result := try_prepare_close()
	if not prepare_result.succeeded:
		_feedback_label.text = prepare_result.message
		return prepare_result

	UiStateService.close_facility_panel()
	return SystemResult.success("设施面板已关闭。")


# 响应 UiStateService 的设施面板关闭通知。
# 形参：无。
func _on_facility_panel_close_requested() -> void:
	if not _is_cursor_empty():
		GameLog.error(GameLog.UI, "设施面板关闭通知到达时鼠标仍持有物品。")
		return

	_restore_player_process_mode()
	unbind_containers()
	_disconnect_processing_target()
	_processing_comp = null
	set_process(false)
	_cursor_item_view.visible = false
	hide()


# 当前设施离开场景树时归还鼠标物品并关闭面板。
# 形参：无。
func _on_processing_target_tree_exiting() -> void:
	if not visible:
		return

	var return_result := try_return_cursor_item()

	# 原来源无法接收时，紧急尝试放回玩家背包。
	if not _is_cursor_empty() and is_instance_valid(_player_container):
		var cursor_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
		var fallback_result := _cursor_container.try_transfer_slot_to_container(
			_player_container,
			CURSOR_SLOT_ID,
			cursor_stack.item_id,
			cursor_stack.amount
		)
		if fallback_result.succeeded and _is_cursor_empty():
			_clear_cursor_origin()

	if not _is_cursor_empty():
		var remaining_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
		GameLog.error(GameLog.UI, "设施退出场景时无法安置鼠标物品。", {
			"item_id": remaining_stack.item_id,
			"amount": remaining_stack.amount,
			"return_result": return_result.to_dictionary(),
		})
		_feedback_label.text = "设施已经失效，但玩家背包没有空间接收鼠标物品。"
		return

	UiStateService.close_facility_panel()


# 绑定当前设施面板需要操作的三个真实物品容器。
# player_container：当前玩家背包。
# input_container：设施输入仓。
# output_container：设施输出仓。
func bind_containers(
	player_container: ItemContainerComp,
	input_container: ItemContainerComp,
	output_container: ItemContainerComp
) -> void:
	assert(is_instance_valid(player_container), "ProcessingPanelController：玩家背包无效。")
	assert(is_instance_valid(input_container), "ProcessingPanelController：设施输入仓无效。")
	assert(is_instance_valid(output_container), "ProcessingPanelController：设施输出仓无效。")
	assert(player_container != input_container, "ProcessingPanelController：玩家背包不能同时作为输入仓。")
	assert(input_container != output_container, "ProcessingPanelController：输入仓和输出仓不能是同一个容器。")
	assert(_is_cursor_empty(), "ProcessingPanelController：绑定新设施前必须清空鼠标物品。")

	_player_container = player_container
	_input_container = input_container
	_output_container = output_container
	_input_view.bind_container(input_container)
	_output_view.bind_container(output_container)
	_player_view.bind_container(player_container)
	_feedback_label.text = ""
	_clear_cursor_origin()


# 根据当前 ProcessingComp 初始化设施名称和配方列表。
# 形参：无。
func _setup_processing_view() -> void:
	var facility := ConfigDb.facility.get_facility(_processing_comp.facility_comp.facility_id)
	assert(facility != null, "ProcessingPanelController：找不到当前设施目录配置。")

	_facility_title.text = facility.name
	_recipe_option.clear()
	_selected_recipe_id = 0

	var processing_info := ConfigDb.facility.get_processing_info(
		_processing_comp.facility_comp.facility_id,
		_processing_comp.facility_comp.level
	)
	assert(processing_info != null, "ProcessingPanelController：当前设施缺少加工配置。")

	var selected_index := 0
	for recipe_info: GlobalConfig.RecipeInfo in processing_info.infos:
		var index := _recipe_option.item_count
		_recipe_option.add_item(_get_recipe_display_name(recipe_info.recipe_id), recipe_info.recipe_id)
		if recipe_info.recipe_id == _processing_comp.active_recipe_id:
			selected_index = index

	if _recipe_option.item_count > 0:
		_recipe_option.select(selected_index)
		_selected_recipe_id = _recipe_option.get_item_id(selected_index)

	_refresh_processing_controls()


# 记录玩家在 OptionButton 中选择的配方。
# index：被选择选项的索引。
func _on_recipe_option_selected(index: int) -> void:
	_selected_recipe_id = _recipe_option.get_item_id(index)


# 点击关闭按钮时尝试安全关闭设施面板。
# 形参：无。
func _on_close_button_pressed() -> void:
	var result := try_close_panel()
	if not result.succeeded:
		_feedback_label.text = result.message


# 使用当前选中的配方尝试启动加工。
# 形参：无。
func _on_start_button_pressed() -> void:
	if not is_instance_valid(_processing_comp):
		_feedback_label.text = "当前加工设施已经失效。"
		return
	if _selected_recipe_id <= 0:
		_feedback_label.text = "当前没有可用配方。"
		return

	var result := _processing_comp.try_start(_selected_recipe_id)
	_feedback_label.text = result.message
	_refresh_processing_controls()


# 刷新加工状态、剩余时间、进度和控件可用状态。
# 形参：无。
func _refresh_processing_controls() -> void:
	if not is_instance_valid(_processing_comp):
		return

	match _processing_comp.state:
		ProcessingComp.State.IDLE:
			_status_label.text = "状态：空闲"
			_process_label.text = "等待开始" if _selected_recipe_id > 0 else "没有可用配方"
			_progress_bar.value = 0.0
		ProcessingComp.State.RUNNING:
			_status_label.text = "状态：加工中"
			_process_label.text = "剩余 %.1f 秒" % _processing_comp.remaining_time
			_progress_bar.value = _processing_comp.get_progress_ratio()
		ProcessingComp.State.BLOCKED_OUTPUT:
			_status_label.text = "状态：输出受阻"
			_process_label.text = "输出仓空间不足"
			_progress_bar.value = 1.0

	var is_idle := _processing_comp.state == ProcessingComp.State.IDLE
	_recipe_option.disabled = not is_idle
	_start_button.disabled = not is_idle or _selected_recipe_id <= 0


# 返回配方在设施面板中的显示名称。
# recipe_id：需要显示的配方 ID。
func _get_recipe_display_name(recipe_id: int) -> String:
	var recipe := ConfigDb.recipe.get_recipe(recipe_id)
	assert(recipe != null, "ProcessingPanelController：加工配置引用了未知配方。")

	if not recipe.name.is_empty():
		return recipe.name
	if not recipe.desc.is_empty():
		return recipe.desc
	return "配方 %d" % recipe_id


# 加工完成时显示本次配方反馈。
# recipe_id：刚完成的配方 ID。
func _on_processing_completed(recipe_id: int) -> void:
	_feedback_label.text = "%s加工完成。" % _get_recipe_display_name(recipe_id)
	_refresh_processing_controls()


# 根据鼠标容器的真实变化刷新跟随视图。
# _slot_id：鼠标容器发生变化的槽位 ID。
# _previous_stack：变化前的鼠标物品。
# current_stack：变化后的鼠标物品。
func _on_cursor_slot_changed(
	_slot_id: int,
	_previous_stack: ItemStack,
	current_stack: ItemStack
) -> void:
	_cursor_item_view.refresh(current_stack)
	_cursor_item_view.visible = current_stack != null


# 接收容器视图转发的槽位输入，并显示本次操作结果。
# container：被点击的真实物品容器。
# slot_id：被点击槽位 ID。
# button_index：触发输入的鼠标按键。
# ctrl_pressed：触发时是否按住 Ctrl。
# shift_pressed：触发时是否按住 Shift。
# role：发出输入的容器视图角色。
func _on_container_slot_clicked(
	container: ItemContainerComp,
	slot_id: int,
	button_index: int,
	ctrl_pressed: bool,
	shift_pressed: bool,
	role: ContainerRole
) -> void:
	var result := try_handle_slot_input(
		role,
		container,
		slot_id,
		button_index,
		ctrl_pressed,
		shift_pressed
	)
	_feedback_label.text = result.message


# 根据鼠标按键和修饰键处理一次槽位输入。
# role：被点击容器的面板角色。
# container：被点击的真实容器。
# slot_id：被点击槽位 ID。
# button_index：触发输入的鼠标按键。
# ctrl_pressed：触发时是否按住 Ctrl。
# shift_pressed：触发时是否按住 Shift。
func try_handle_slot_input(
	role: ContainerRole,
	container: ItemContainerComp,
	slot_id: int,
	button_index: int,
	ctrl_pressed: bool,
	shift_pressed: bool
) -> SystemResult:
	if button_index == MOUSE_BUTTON_RIGHT:
		return try_return_cursor_item()
	if button_index != MOUSE_BUTTON_LEFT:
		return SystemResult.failure("当前鼠标按键不支持物品操作。")

	return try_left_click(
		role,
		container,
		slot_id,
		ctrl_pressed,
		shift_pressed
	)


# 尝试把鼠标持有的物品归还到原来源容器。
# 形参：无。
func try_return_cursor_item() -> SystemResult:
	var cursor_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
	if cursor_stack == null:
		_clear_cursor_origin()
		return SystemResult.success("鼠标当前没有持有物品。")

	if not is_instance_valid(_cursor_origin_container):
		return SystemResult.failure("鼠标物品的来源容器已经失效。")
	if _cursor_origin_slot_id < 0 or _cursor_origin_slot_id >= _cursor_origin_container.get_slot_count():
		return SystemResult.failure("鼠标物品的来源槽已经失效。")

	var requested_amount := cursor_stack.amount
	var returned_amount := 0

	# 优先尝试返回最初来源槽。
	var direct_result := _cursor_container.try_transfer_slot_to_slot(
		_cursor_origin_container,
		CURSOR_SLOT_ID,
		_cursor_origin_slot_id,
		cursor_stack.item_id,
		cursor_stack.amount
	)
	if direct_result.succeeded:
		returned_amount += int(direct_result.changes.get("transferred_amount", 0))

	# 来源槽无法完整接收时，再尝试来源容器中的其他兼容槽。
	cursor_stack = _cursor_container.get_stack(CURSOR_SLOT_ID)
	if cursor_stack != null:
		var distributed_result := _cursor_container.try_transfer_slot_to_container(
			_cursor_origin_container,
			CURSOR_SLOT_ID,
			cursor_stack.item_id,
			cursor_stack.amount
		)
		if distributed_result.succeeded:
			returned_amount += int(distributed_result.changes.get("transferred_amount", 0))

	var remaining_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
	if remaining_stack == null:
		_clear_cursor_origin()
		return SystemResult.success("鼠标物品已归还来源容器。", {
			"requested_amount": requested_amount,
			"returned_amount": returned_amount,
			"remaining_amount": 0,
		})

	if returned_amount > 0:
		return SystemResult.success("来源容器空间不足，已归还部分鼠标物品。", {
			"requested_amount": requested_amount,
			"returned_amount": returned_amount,
			"remaining_amount": remaining_stack.amount,
		})

	return SystemResult.failure("来源容器没有空间接收鼠标物品。", {
		"requested_amount": requested_amount,
		"returned_amount": 0,
		"remaining_amount": remaining_stack.amount,
	})


# 尝试在关闭面板前归还鼠标物品。
# 形参：无。
func try_prepare_close() -> SystemResult:
	var return_result := try_return_cursor_item()
	if not _is_cursor_empty():
		return SystemResult.failure("请先放置鼠标上的物品，当前不能关闭设施面板。", {
			"return_result": return_result.to_dictionary(),
		})

	return SystemResult.success("设施面板可以关闭。")


# 清理当前设施面板绑定的运行时容器。
# 形参：无。
func unbind_containers() -> void:
	assert(_is_cursor_empty(), "ProcessingPanelController：鼠标仍有物品时不能解绑容器。")

	_player_container = null
	_input_container = null
	_output_container = null
	_input_view.unbind_container()
	_output_view.unbind_container()
	_player_view.unbind_container()
	_feedback_label.text = ""
	_clear_cursor_origin()


# 根据容器角色和快捷键状态处理一次左键操作。
# role：被点击容器的面板角色。
# container：被点击的真实容器。
# slot_id：被点击槽位 ID。
# ctrl_pressed：点击时是否按住 Ctrl。
# shift_pressed：点击时是否按住 Shift。
func try_left_click(
	role: ContainerRole,
	container: ItemContainerComp,
	slot_id: int,
	ctrl_pressed: bool,
	shift_pressed: bool
) -> SystemResult:
	var expected_container := _get_role_container(role)
	if not is_instance_valid(expected_container):
		return SystemResult.failure("设施面板尚未绑定对应容器。")
	if expected_container != container:
		return SystemResult.failure("被点击容器与面板角色不匹配。")
	if slot_id < 0 or slot_id >= container.get_slot_count():
		return SystemResult.failure("被点击的槽位不存在。")

	# 鼠标已经持有物品时忽略快捷键，只执行普通放置或交换。
	if not _is_cursor_empty():
		return try_primary_click(role, container, slot_id)

	if ctrl_pressed and shift_pressed and role == ContainerRole.PLAYER:
		return _quick_transfer_all_matching(container, slot_id)
	if ctrl_pressed:
		return _quick_transfer_slot(role, container, slot_id)

	return try_primary_click(role, container, slot_id)


# 快速转移被点击槽中的当前物品堆。
# role：来源容器角色。
# source：物品来源容器。
# source_slot_id：被点击源槽 ID。
func _quick_transfer_slot(
	role: ContainerRole,
	source: ItemContainerComp,
	source_slot_id: int
) -> SystemResult:
	var source_stack := source.get_stack(source_slot_id)
	if source_stack == null:
		return SystemResult.failure("被点击的槽位为空。")

	var target := _input_container if role == ContainerRole.PLAYER else _player_container
	return source.try_transfer_slot_to_container(
		target,
		source_slot_id,
		source_stack.item_id,
		source_stack.amount
	)


# 把玩家背包内所有同类物品尽量转入设施输入仓。
# source：玩家背包容器。
# preferred_source_slot_id：玩家实际点击的优先源槽 ID。
func _quick_transfer_all_matching(
	source: ItemContainerComp,
	preferred_source_slot_id: int
) -> SystemResult:
	var source_stack := source.get_stack(preferred_source_slot_id)
	if source_stack == null:
		return SystemResult.failure("被点击的玩家槽为空。")

	return source.try_transfer_all_matching_to_container(
		_input_container,
		source_stack.item_id,
		preferred_source_slot_id
	)


# 尝试处理一次不带快捷键的普通左键槽位操作。
# role：被点击容器在当前设施面板中的角色。
# container：被点击的真实物品容器。
# slot_id：被点击槽位的稳定 ID。
func try_primary_click(
	role: ContainerRole,
	container: ItemContainerComp,
	slot_id: int
) -> SystemResult:
	if not is_instance_valid(container):
		return SystemResult.failure("被点击的物品容器已经失效。")
	if container == _cursor_container:
		return SystemResult.failure("鼠标容器不能作为界面槽位被直接点击。")
	if slot_id < 0 or slot_id >= container.get_slot_count():
		return SystemResult.failure("被点击的槽位不存在。")

	if _is_cursor_empty():
		return _take_to_cursor(container, slot_id)

	return _place_from_cursor(role, container, slot_id)


# 把被点击槽位中的一组物品真实转入鼠标容器。
# source：物品来源容器。
# source_slot_id：物品来源槽位 ID。
func _take_to_cursor(
	source: ItemContainerComp,
	source_slot_id: int
) -> SystemResult:
	var source_stack := source.get_stack(source_slot_id)
	if source_stack == null:
		return SystemResult.failure("被点击的槽位为空。")

	var result := source.try_transfer_slot_to_slot(
		_cursor_container,
		source_slot_id,
		CURSOR_SLOT_ID,
		source_stack.item_id,
		source_stack.amount
	)
	if not result.succeeded:
		return result

	_cursor_origin_container = source
	_cursor_origin_slot_id = source_slot_id
	return result


# 把鼠标槽中的物品放入目标槽，或与另一个兼容槽完整交换。
# role：目标容器在设施面板中的角色。
# target：准备接收鼠标物品的目标容器。
# target_slot_id：被点击的目标槽位 ID。
func _place_from_cursor(
	role: ContainerRole,
	target: ItemContainerComp,
	target_slot_id: int
) -> SystemResult:
	if role == ContainerRole.OUTPUT:
		return SystemResult.failure("输出仓只能取出物品，不能手动放入。")

	var cursor_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
	assert(cursor_stack != null, "ProcessingPanelController：放置物品时鼠标槽不能为空。")

	var target_stack := target.get_stack(target_slot_id)
	if target_stack == null or cursor_stack.can_merge_with(target_stack):
		var result := _cursor_container.try_transfer_slot_to_slot(
			target,
			CURSOR_SLOT_ID,
			target_slot_id,
			cursor_stack.item_id,
			cursor_stack.amount
		)
		if result.succeeded and _is_cursor_empty():
			_clear_cursor_origin()
		return result

	return _complete_stack_swap(
		target,
		target_slot_id,
		cursor_stack,
		target_stack
	)


# 完成鼠标来源槽与目标槽之间的完整物品堆交换。
# target：参与交换的目标容器。
# target_slot_id：参与交换的目标槽位 ID。
# cursor_stack：鼠标当前持有的物品堆副本。
# target_stack：目标槽当前保存的物品堆副本。
func _complete_stack_swap(
	target: ItemContainerComp,
	target_slot_id: int,
	cursor_stack: ItemStack,
	target_stack: ItemStack
) -> SystemResult:
	if not is_instance_valid(_cursor_origin_container):
		return SystemResult.failure("鼠标物品的来源容器已经失效。")
	if _cursor_origin_slot_id < 0 or _cursor_origin_slot_id >= _cursor_origin_container.get_slot_count():
		return SystemResult.failure("鼠标物品的来源槽已经失效。")

	# 来源槽仍有剩余物品时，目标整堆没有空槽可以进入，因此不能交换。
	if _cursor_origin_container.get_stack(_cursor_origin_slot_id) != null:
		return SystemResult.failure("鼠标来源槽仍有剩余物品，不能执行整堆交换。")

	# 先进行双方完整接收预检。任意一边放不下时，鼠标和两个容器都保持不变。
	if not _cursor_origin_container.can_set_slot_item(_cursor_origin_slot_id, target_stack):
		return SystemResult.failure("目标槽物品无法完整进入鼠标来源槽。")
	if not target.can_set_slot_item(target_slot_id, cursor_stack):
		return SystemResult.failure("鼠标物品无法完整进入目标槽。")

	# 把鼠标物品放回来源槽，恢复为两个普通槽位之间的交换。
	var returned := _cursor_container.try_transfer_slot_to_slot(
		_cursor_origin_container,
		CURSOR_SLOT_ID,
		_cursor_origin_slot_id,
		cursor_stack.item_id,
		cursor_stack.amount
	)
	assert(returned.succeeded, "ProcessingPanelController：交换预检通过后鼠标物品未能返回来源槽。")
	assert(_is_cursor_empty(), "ProcessingPanelController：交换开始前鼠标槽未能清空。")

	var swap_result: SystemResult
	if _cursor_origin_container == target:
		# 同一容器使用已有的槽到槽整堆交换。
		swap_result = target.try_transfer_slot_to_slot(
			target,
			_cursor_origin_slot_id,
			target_slot_id,
			cursor_stack.item_id,
			cursor_stack.amount
		)
	else:
		# 不同容器使用明确的跨容器整堆交换。
		swap_result = _cursor_origin_container.try_swap_slots(
			target,
			_cursor_origin_slot_id,
			target_slot_id
		)

	# 预检已经保证双方槽位兼容；失败时至少也已安全恢复到来源槽。
	_clear_cursor_origin()
	return swap_result


# 判断鼠标容器当前是否为空。
# 形参：无。
func _is_cursor_empty() -> bool:
	return _cursor_container.get_stack(CURSOR_SLOT_ID) == null


# 返回指定面板角色当前绑定的真实容器。
# role：需要查询的容器角色。
func _get_role_container(role: ContainerRole) -> ItemContainerComp:
	match role:
		ContainerRole.PLAYER:
			return _player_container
		ContainerRole.INPUT:
			return _input_container
		ContainerRole.OUTPUT:
			return _output_container
	return null


# 断开当前加工设施的退出信号。
# 形参：无。
func _disconnect_processing_target() -> void:
	if not is_instance_valid(_processing_comp):
		return
	if _processing_comp.tree_exiting.is_connected(_on_processing_target_tree_exiting):
		_processing_comp.tree_exiting.disconnect(_on_processing_target_tree_exiting)

	if _processing_comp.processing_completed.is_connected(_on_processing_completed):
		_processing_comp.processing_completed.disconnect(_on_processing_completed)


# 恢复打开面板前玩家原本的进程模式。
# 形参：无。
func _restore_player_process_mode() -> void:
	if is_instance_valid(_active_player):
		_active_player.process_mode = _player_previous_process_mode

	_active_player = null
	_player_previous_process_mode = Node.PROCESS_MODE_INHERIT


# 清理鼠标物品的来源记录。
# 形参：无。
func _clear_cursor_origin() -> void:
	_cursor_origin_container = null
	_cursor_origin_slot_id = -1
