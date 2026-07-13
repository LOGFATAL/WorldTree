extends Control
class_name FacilityPanelController

# 鼠标物品容器使用的唯一槽位 ID。
const CURSOR_SLOT_ID: int = 0

# 显示当前设施名称。
@onready var _facility_title: Label = %FacilityTitle

# 关闭当前设施面板的按钮。
@onready var _close_button: Button = %CloseButton

# 动态承载具体设施详情视图。
@onready var _detail_host: MarginContainer = %DetailHost

# 显示玩家背包。
@onready var _player_view: ItemContainerView = %PlayerInventoryView

# 显示公共操作和详情视图反馈。
@onready var _feedback_label: Label = %FeedbackLabel

# 鼠标真实持有物品的单槽容器。
@onready var _cursor_container: ItemContainerComp = %CursorContainer

# 跟随鼠标显示所持物品。
@onready var _cursor_item_view: ItemSlotView = %CursorItemView

# 当前被面板暂停的玩家。
var _active_player: PlayerController = null

# 打开面板前玩家原本的进程模式。
var _player_previous_process_mode: int = Node.PROCESS_MODE_INHERIT

# 当前绑定的玩家背包。
var _player_container: ItemContainerComp = null

# 当前设施提供的界面装配组件。
var _facility_ui_comp: FacilityUiComp = null

# 当前详情视图绑定的运行时目标。
var _detail_target: Node = null

# 当前动态创建的设施详情视图。
var _detail_view: FacilityDetailView = null

# 当前详情视图提供的设施容器绑定。
var _container_bindings: Array[FacilityContainerBinding] = []

# 鼠标物品最初来自的容器。
var _cursor_origin_container: ItemContainerComp = null

# 鼠标物品最初来自的槽位 ID。
var _cursor_origin_slot_id: int = -1


# 节点就绪时验证公共面板节点并监听界面请求。
# 形参：无。
func _ready() -> void:
	assert(_facility_title != null, "FacilityPanelController：缺少 FacilityTitle。")
	assert(_close_button != null, "FacilityPanelController：缺少 CloseButton。")
	assert(_detail_host != null, "FacilityPanelController：缺少 DetailHost。")
	assert(_player_view != null, "FacilityPanelController：缺少 PlayerInventoryView。")
	assert(_feedback_label != null, "FacilityPanelController：缺少 FeedbackLabel。")
	assert(_cursor_container != null, "FacilityPanelController：缺少 CursorContainer。")
	assert(_cursor_container.get_slot_count() == 1, "FacilityPanelController：鼠标容器必须只有一个槽位。")
	assert(_cursor_item_view != null, "FacilityPanelController：缺少 CursorItemView。")

	_cursor_item_view.setup(CURSOR_SLOT_ID, null)
	_cursor_container.slot_changed.connect(_on_cursor_slot_changed)
	_close_button.pressed.connect(_on_close_button_pressed)
	_player_view.slot_clicked.connect(_on_container_slot_clicked)
	UiStateService.facility_panel_open_requested.connect(_on_facility_panel_open_requested)
	UiStateService.facility_panel_close_requested.connect(_on_facility_panel_close_requested)
	set_process(false)
	hide()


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


# 响应 UiStateService 发出的设施面板打开请求。
# ctx：包含玩家和 FacilityUiComp 的交互上下文。
func _on_facility_panel_open_requested(ctx: InteractionCtx) -> void:
	var player := ctx.actor as PlayerController
	var facility_ui := ctx.action_target as FacilityUiComp

	assert(player != null, "FacilityPanelController：OPEN 交互者必须是 PlayerController。")
	assert(player.item_container != null, "FacilityPanelController：玩家缺少物品容器。")
	assert(facility_ui != null, "FacilityPanelController：OPEN 目标必须是 FacilityUiComp。")
	assert(facility_ui.facility_comp != null, "FacilityPanelController：FacilityUiComp 缺少设施身份。")
	assert(facility_ui.detail_scene != null, "FacilityPanelController：FacilityUiComp 缺少详情场景。")
	assert(is_instance_valid(facility_ui.detail_target), "FacilityPanelController：详情运行时目标无效。")
	assert(_detail_view == null, "FacilityPanelController：打开新面板前旧详情视图没有清理。")

	var facility := ConfigDb.facility.get_facility(facility_ui.facility_comp.facility_id)
	assert(facility != null, "FacilityPanelController：找不到设施目录配置。")

	_active_player = player
	_player_container = player.item_container
	_facility_ui_comp = facility_ui
	_detail_target = facility_ui.detail_target
	_facility_title.text = facility.name
	_feedback_label.text = ""

	_player_view.bind_container(_player_container)
	_create_detail_view()

	_detail_target.tree_exiting.connect(_on_detail_target_tree_exiting, CONNECT_ONE_SHOT)
	_player_previous_process_mode = player.process_mode
	player.process_mode = Node.PROCESS_MODE_DISABLED
	set_process(true)
	show()


# 创建并初始化当前设施提供的详情视图。
# 形参：无。
func _create_detail_view() -> void:
	var instance := _facility_ui_comp.detail_scene.instantiate()
	var detail := instance as FacilityDetailView
	assert(detail != null, "FacilityPanelController：detail_scene 根节点必须继承 FacilityDetailView。")

	_detail_host.add_child(detail)
	_detail_view = detail
	_detail_view.feedback_requested.connect(_on_detail_feedback_requested)
	_detail_view.setup(_detail_target, _player_container)
	_container_bindings = _detail_view.get_container_bindings()

	var quick_deposit_count := 0
	for binding: FacilityContainerBinding in _container_bindings:
		assert(binding != null, "FacilityPanelController：详情视图返回了空容器绑定。")
		assert(is_instance_valid(binding.view), "FacilityPanelController：容器绑定缺少有效视图。")
		assert(is_instance_valid(binding.container), "FacilityPanelController：容器绑定缺少有效容器。")
		if binding.quick_deposit_target:
			assert(binding.allow_put, "FacilityPanelController：快捷投入目标必须允许放入物品。")
			quick_deposit_count += 1

		binding.view.slot_clicked.connect(_on_container_slot_clicked)

	assert(quick_deposit_count <= 1, "FacilityPanelController：详情视图最多只能提供一个快捷投入目标。")


# 尝试归还鼠标物品并安全关闭当前设施面板。
# 形参：无。
func try_close_panel() -> SystemResult:
	if not visible:
		return SystemResult.success("设施面板已经关闭。")

	var prepare_result := try_prepare_close()
	if not prepare_result.succeeded:
		return prepare_result

	UiStateService.close_facility_panel()
	return SystemResult.success("设施面板已关闭。")


# 点击公共关闭按钮时关闭设施面板。
# 形参：无。
func _on_close_button_pressed() -> void:
	var result := try_close_panel()
	_feedback_label.text = result.message


# 响应 UiStateService 的面板关闭通知并清理全部绑定。
# 形参：无。
func _on_facility_panel_close_requested() -> void:
	assert(_is_cursor_empty(), "FacilityPanelController：鼠标仍有物品时不能关闭面板。")
	_disconnect_detail_target()
	_clear_detail_view()
	_player_view.unbind_container()
	_restore_player_process_mode()

	_player_container = null
	_facility_ui_comp = null
	_facility_title.text = ""
	_feedback_label.text = ""
	_cursor_item_view.visible = false
	_container_bindings.clear()
	_clear_cursor_origin()
	set_process(false)
	hide()


# 当前详情目标退出场景树时归还鼠标物品并关闭面板。
# 形参：无。
func _on_detail_target_tree_exiting() -> void:
	if not visible:
		return

	var return_result := try_return_cursor_item()

	# 原来源失效时，紧急尝试把鼠标物品放回玩家背包。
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


# 接收具体详情视图请求显示的反馈。
# message：需要显示给玩家的反馈文本。
func _on_detail_feedback_requested(message: String) -> void:
	_feedback_label.text = message


# 清理并释放当前动态创建的详情视图。
# 形参：无。
func _clear_detail_view() -> void:
	_disconnect_container_views()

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

	_detail_target = null


# 恢复玩家打开面板前的进程模式。
# 形参：无。
func _restore_player_process_mode() -> void:
	if is_instance_valid(_active_player):
		_active_player.process_mode = _player_previous_process_mode

	_active_player = null
	_player_previous_process_mode = Node.PROCESS_MODE_INHERIT


# 面板显示期间刷新鼠标物品视图位置。
# _delta：Godot 传入的帧间隔，本函数不直接使用。
func _process(_delta: float) -> void:
	if visible and _cursor_item_view.visible:
		_update_cursor_item_position()


# 更新鼠标物品视图位置并限制在窗口范围内。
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

	target_position.x = clampf(target_position.x, 0.0, maxf(viewport_size.x - view_size.x, 0.0))
	target_position.y = clampf(target_position.y, 0.0, maxf(viewport_size.y - view_size.y, 0.0))
	_cursor_item_view.global_position = target_position


# 鼠标容器内容变化时刷新跟随视图。
# _slot_id：发生变化的鼠标槽位 ID。
# _previous_stack：变化前的物品堆。
# current_stack：变化后的物品堆。
func _on_cursor_slot_changed(_slot_id: int, _previous_stack: ItemStack, current_stack: ItemStack) -> void:
	_cursor_item_view.refresh(current_stack)
	_cursor_item_view.visible = current_stack != null


# 尝试把鼠标物品归还原来源容器。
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

	var direct_result := _cursor_container.try_transfer_slot_to_slot(
		_cursor_origin_container,
		CURSOR_SLOT_ID,
		_cursor_origin_slot_id,
		cursor_stack.item_id,
		cursor_stack.amount
	)

	cursor_stack = _cursor_container.get_stack(CURSOR_SLOT_ID)
	if cursor_stack != null:
		_cursor_container.try_transfer_slot_to_container(
			_cursor_origin_container,
			CURSOR_SLOT_ID,
			cursor_stack.item_id,
			cursor_stack.amount
		)

	if _is_cursor_empty():
		_clear_cursor_origin()
		return SystemResult.success("鼠标物品已归还来源容器。")

	return SystemResult.failure("来源容器没有足够空间接收鼠标物品。", {
		"direct_result": direct_result.to_dictionary(),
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


# 判断鼠标容器当前是否为空。
# 形参：无。
func _is_cursor_empty() -> bool:
	return _cursor_container.get_stack(CURSOR_SLOT_ID) == null


# 清理鼠标物品的来源记录。
# 形参：无。
func _clear_cursor_origin() -> void:
	_cursor_origin_container = null
	_cursor_origin_slot_id = -1


# 断开详情视图中全部容器槽位信号。
# 形参：无。
func _disconnect_container_views() -> void:
	for binding: FacilityContainerBinding in _container_bindings:
		if not is_instance_valid(binding.view):
			continue
		if binding.view.slot_clicked.is_connected(_on_container_slot_clicked):
			binding.view.slot_clicked.disconnect(_on_container_slot_clicked)


# 接收玩家背包或设施容器发出的槽位点击。
# container：被点击的真实物品容器。
# slot_id：被点击的稳定槽位 ID。
# button_index：触发点击的鼠标按键。
# ctrl_pressed：点击时是否按住 Ctrl。
# shift_pressed：点击时是否按住 Shift。
func _on_container_slot_clicked(container: ItemContainerComp, slot_id: int, button_index: int, ctrl_pressed: bool, shift_pressed: bool) -> void:
	var result := try_handle_slot_input(container, slot_id, button_index, ctrl_pressed, shift_pressed)
	_feedback_label.text = result.message


# 根据鼠标按键和修饰键处理槽位输入。
# container：被点击的真实物品容器。
# slot_id：被点击的槽位 ID。
# button_index：触发点击的鼠标按键。
# ctrl_pressed：是否按住 Ctrl。
# shift_pressed：是否按住 Shift。
func try_handle_slot_input(container: ItemContainerComp, slot_id: int, button_index: int, ctrl_pressed: bool, shift_pressed: bool) -> SystemResult:
	if button_index == MOUSE_BUTTON_RIGHT:
		return try_return_cursor_item()
	if button_index != MOUSE_BUTTON_LEFT:
		return SystemResult.failure("当前鼠标按键不支持物品操作。")

	return try_left_click(container, slot_id, ctrl_pressed, shift_pressed)


# 根据点击容器和快捷键状态执行左键操作。
# container：被点击的真实物品容器。
# slot_id：被点击的槽位 ID。
# ctrl_pressed：是否按住 Ctrl。
# shift_pressed：是否按住 Shift。
func try_left_click(container: ItemContainerComp, slot_id: int, ctrl_pressed: bool, shift_pressed: bool) -> SystemResult:
	if not _is_known_container(container):
		return SystemResult.failure("被点击的容器不属于当前设施面板。")
	if slot_id < 0 or slot_id >= container.get_slot_count():
		return SystemResult.failure("被点击的槽位不存在。")

	# 鼠标持有物品时，修饰键不改变普通放置或交换行为。
	if not _is_cursor_empty():
		return try_primary_click(container, slot_id)

	if ctrl_pressed and shift_pressed and container == _player_container:
		return _quick_transfer_all_matching(container, slot_id)
	if ctrl_pressed:
		return _quick_transfer_slot(container, slot_id)

	return try_primary_click(container, slot_id)


# 快速转移被点击槽中的当前物品堆。
# source：物品来源容器。
# source_slot_id：被点击的源槽 ID。
func _quick_transfer_slot(source: ItemContainerComp, source_slot_id: int) -> SystemResult:
	var source_stack := source.get_stack(source_slot_id)
	if source_stack == null:
		return SystemResult.failure("被点击的槽位为空。")

	var target: ItemContainerComp
	if source == _player_container:
		var target_binding := _get_quick_deposit_binding()
		if target_binding == null:
			return SystemResult.failure("当前设施没有可用的快捷投入容器。")
		target = target_binding.container
	else:
		var source_binding := _find_container_binding(source)
		if source_binding == null or not source_binding.allow_take:
			return SystemResult.failure("当前容器不允许取出物品。")
		target = _player_container

	return source.try_transfer_slot_to_container(
		target,
		source_slot_id,
		source_stack.item_id,
		source_stack.amount
	)


# 把玩家背包内全部同类物品尽量投入快捷目标。
# source：玩家背包。
# preferred_source_slot_id：玩家实际点击的优先源槽 ID。
func _quick_transfer_all_matching(source: ItemContainerComp, preferred_source_slot_id: int) -> SystemResult:
	var source_stack := source.get_stack(preferred_source_slot_id)
	if source_stack == null:
		return SystemResult.failure("被点击的玩家槽为空。")

	var target_binding := _get_quick_deposit_binding()
	if target_binding == null:
		return SystemResult.failure("当前设施没有可用的快捷投入容器。")

	return source.try_transfer_all_matching_to_container(
		target_binding.container,
		source_stack.item_id,
		preferred_source_slot_id
	)


# 处理一次普通左键拿取、放置、合并或交换。
# container：被点击的真实物品容器。
# slot_id：被点击的槽位 ID。
func try_primary_click(container: ItemContainerComp, slot_id: int) -> SystemResult:
	if not _is_known_container(container):
		return SystemResult.failure("被点击的容器不属于当前设施面板。")
	if container == _cursor_container:
		return SystemResult.failure("鼠标容器不能作为普通界面槽位使用。")
	if slot_id < 0 or slot_id >= container.get_slot_count():
		return SystemResult.failure("被点击的槽位不存在。")

	if _is_cursor_empty():
		if not _can_take_from(container):
			return SystemResult.failure("当前容器不允许取出物品。")
		return _take_to_cursor(container, slot_id)

	if not _can_put_into(container):
		return SystemResult.failure("当前容器不允许手动放入物品。")
	return _place_from_cursor(container, slot_id)


# 把来源槽中的整组物品真实转入鼠标容器。
# source：物品来源容器。
# source_slot_id：物品来源槽位 ID。
func _take_to_cursor(source: ItemContainerComp, source_slot_id: int) -> SystemResult:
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


# 把鼠标物品放入目标槽，或尝试完整交换。
# target：准备接收鼠标物品的目标容器。
# target_slot_id：被点击的目标槽位 ID。
func _place_from_cursor(target: ItemContainerComp, target_slot_id: int) -> SystemResult:
	var cursor_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
	assert(cursor_stack != null, "FacilityPanelController：放置物品时鼠标槽不能为空。")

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

	return _complete_stack_swap(target, target_slot_id, cursor_stack, target_stack)


# 完成鼠标来源槽和目标槽之间的完整交换。
# target：参与交换的目标容器。
# target_slot_id：目标槽位 ID。
# cursor_stack：鼠标当前物品堆副本。
# target_stack：目标槽当前物品堆副本。
func _complete_stack_swap(target: ItemContainerComp, target_slot_id: int, cursor_stack: ItemStack, target_stack: ItemStack) -> SystemResult:
	if not is_instance_valid(_cursor_origin_container):
		return SystemResult.failure("鼠标物品的来源容器已经失效。")
	if _cursor_origin_slot_id < 0 or _cursor_origin_slot_id >= _cursor_origin_container.get_slot_count():
		return SystemResult.failure("鼠标物品的来源槽已经失效。")
	if _cursor_origin_container.get_stack(_cursor_origin_slot_id) != null:
		return SystemResult.failure("鼠标来源槽仍有物品，不能执行整堆交换。")

	# 交换会把目标物品放回鼠标来源，因此来源也必须允许手动放入。
	if not _can_put_into(_cursor_origin_container):
		return SystemResult.failure("鼠标物品的来源容器不允许接收交换物品。")
	if not _cursor_origin_container.can_set_slot_item(_cursor_origin_slot_id, target_stack):
		return SystemResult.failure("目标槽物品无法完整进入鼠标来源槽。")
	if not target.can_set_slot_item(target_slot_id, cursor_stack):
		return SystemResult.failure("鼠标物品无法完整进入目标槽。")

	var returned := _cursor_container.try_transfer_slot_to_slot(
		_cursor_origin_container,
		CURSOR_SLOT_ID,
		_cursor_origin_slot_id,
		cursor_stack.item_id,
		cursor_stack.amount
	)
	assert(returned.succeeded, "FacilityPanelController：交换预检通过后鼠标物品未能返回来源槽。")
	assert(_is_cursor_empty(), "FacilityPanelController：交换开始前鼠标槽未能清空。")

	var swap_result: SystemResult
	if _cursor_origin_container == target:
		swap_result = target.try_transfer_slot_to_slot(
			target,
			_cursor_origin_slot_id,
			target_slot_id,
			cursor_stack.item_id,
			cursor_stack.amount
		)
	else:
		swap_result = _cursor_origin_container.try_swap_slots(
			target,
			_cursor_origin_slot_id,
			target_slot_id
		)

	_clear_cursor_origin()
	return swap_result


# 查找指定设施容器对应的绑定规则。
# container：需要查询的设施物品容器。
func _find_container_binding(container: ItemContainerComp) -> FacilityContainerBinding:
	for binding: FacilityContainerBinding in _container_bindings:
		if binding.container == container:
			return binding
	return null


# 返回当前详情视图声明的快捷投入目标。
# 形参：无。
func _get_quick_deposit_binding() -> FacilityContainerBinding:
	for binding: FacilityContainerBinding in _container_bindings:
		if binding.quick_deposit_target:
			return binding
	return null


# 判断容器是否属于玩家背包或当前详情视图。
# container：需要检查的物品容器。
func _is_known_container(container: ItemContainerComp) -> bool:
	return container == _player_container or _find_container_binding(container) != null


# 判断是否允许从指定容器拿取物品。
# container：需要检查的物品容器。
func _can_take_from(container: ItemContainerComp) -> bool:
	if container == _player_container:
		return true

	var binding := _find_container_binding(container)
	return binding != null and binding.allow_take


# 判断是否允许向指定容器手动放入物品。
# container：需要检查的物品容器。
func _can_put_into(container: ItemContainerComp) -> bool:
	if container == _player_container:
		return true

	var binding := _find_container_binding(container)
	return binding != null and binding.allow_put