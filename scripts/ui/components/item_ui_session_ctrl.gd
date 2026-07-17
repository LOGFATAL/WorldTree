extends Control
class_name ItemUiSessionCtrl

# 公共物品 UI 会话：独占鼠标持物、来源记录、转移事务、关闭归还和最终掉地出口。

# 公共物品会话需要向当前面板显示反馈时发出。
# message：准备交给当前面板显示的反馈文本。
signal feedback_requested(message: String)

# 鼠标容器唯一槽位的稳定 ID。
const CURSOR_SLOT_ID: int = 0

# 当前活动区域和地面掉落所有权的唯一查询入口。
@export var region_host_ctrl: RegionHostCtrl = null

# 保存鼠标真实持有物品的单槽容器。
@onready var _cursor_container: ItemContainerComp = %CursorContainer

# 跟随鼠标显示当前持有物品。
@onready var _cursor_item_view: ItemSlotView = %CursorItemView

# 当前会话绑定的玩家。
var _active_player: PlayerCtrl = null

# 玩家开始会话前的进程模式。
var _player_previous_process_mode: int = Node.PROCESS_MODE_INHERIT

# 当前玩家的真实背包。
var _player_container: ItemContainerComp = null

# 当前会话允许操作的全部容器绑定。
var _bindings: Array[ItemContainerBinding] = []

# 鼠标物品最初来自的容器。
var _cursor_origin_container: ItemContainerComp = null

# 鼠标物品最初来自的稳定槽位 ID。
var _cursor_origin_slot_id: int = -1


# 节点就绪时验证鼠标容器，并关闭尚未启用的处理入口。
func _ready() -> void:
	assert(_cursor_container != null, "ItemUiSessionCtrl：缺少 CursorContainer。")
	assert(_cursor_container.get_slot_count() == 1, "ItemUiSessionCtrl：鼠标容器必须只有一个槽位。")
	assert(_cursor_item_view != null, "ItemUiSessionCtrl：缺少 CursorItemView。")

	_cursor_item_view.setup(CURSOR_SLOT_ID, null)
	_cursor_container.slot_changed.connect(_on_cursor_slot_changed)
	_cursor_item_view.visible = false
	set_process(false)
	set_process_input(false)


# 鼠标持有物品时，接收全局右键并尝试归还。
# event：Godot 传入的全局输入事件。
func _input(event: InputEvent) -> void:
	if not is_active() or is_cursor_empty():
		return

	var mouse_event := event as InputEventMouseButton
	if mouse_event == null or not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_RIGHT:
		return

	get_viewport().set_input_as_handled()
	var result := try_cancel_cursor_item()
	feedback_requested.emit(result.message)


# 判断当前是否存在活动物品会话。
func is_active() -> bool:
	return is_instance_valid(_active_player)


# 判断鼠标当前是否没有持有物品。
func is_cursor_empty() -> bool:
	return _cursor_container.get_stack(CURSOR_SLOT_ID) == null


# 会话活动期间更新鼠标物品视图位置。
func _process(_delta: float) -> void:
	if _cursor_item_view.visible:
		_update_cursor_item_position()


# 开始一段公共物品 UI 会话，并冻结当前玩家。
# player：需要冻结并提供背包的玩家。
# bindings：当前面板允许操作的全部容器绑定。
func begin_session(player: PlayerCtrl, bindings: Array[ItemContainerBinding]) -> SystemResult:
	if is_active():
		return SystemResult.failure("当前已经存在活动物品会话。")
	if not is_instance_valid(player) or not is_instance_valid(player.item_container):
		return SystemResult.failure("物品会话缺少有效玩家背包。")
	if not is_cursor_empty():
		return SystemResult.failure("开始物品会话前鼠标容器必须为空。")

	var validation := _validate_bindings(bindings, player.item_container)
	if not validation.succeeded:
		return validation

	_active_player = player
	_player_container = player.item_container
	_player_previous_process_mode = player.process_mode
	_bindings.assign(bindings)
	_connect_binding_views()

	player.process_mode = Node.PROCESS_MODE_DISABLED
	set_process(true)
	set_process_input(true)
	return SystemResult.success("物品会话已开始。")


# 在不结束会话的情况下替换当前可操作容器。
# bindings：恢复模式下需要使用的新绑定列表。
func replace_bindings(bindings: Array[ItemContainerBinding]) -> SystemResult:
	if not is_active():
		return SystemResult.failure("当前没有活动物品会话。")

	var validation := _validate_bindings(bindings, _player_container)
	if not validation.succeeded:
		return validation

	_disconnect_binding_views()
	_bindings.assign(bindings)
	_connect_binding_views()
	return SystemResult.success("物品会话绑定已替换。")


# 结束当前会话并恢复玩家原本的进程模式。
func end_session() -> void:
	if not is_active():
		return

	assert(is_cursor_empty(), "ItemUiSessionCtrl：鼠标仍有物品时不能结束会话。")

	if is_instance_valid(_active_player):
		_active_player.process_mode = _player_previous_process_mode

	_disconnect_binding_views()
	_bindings.clear()
	_player_container = null
	_active_player = null
	_player_previous_process_mode = Node.PROCESS_MODE_INHERIT
	_cursor_origin_container = null
	_cursor_origin_slot_id = -1
	_cursor_item_view.visible = false
	set_process(false)
	set_process_input(false)


# 验证绑定列表中必须包含唯一玩家背包，且快捷目标不冲突。
# bindings：需要验证的容器绑定。
# player_container：当前玩家的真实背包。
func _validate_bindings(bindings: Array[ItemContainerBinding], player_container: ItemContainerComp) -> SystemResult:
	if bindings.is_empty():
		return SystemResult.failure("物品会话至少需要一个容器绑定。")

	var player_binding_count := 0
	var quick_target_count := 0

	for binding: ItemContainerBinding in bindings:
		if binding == null:
			return SystemResult.failure("物品会话包含空容器绑定。")
		if not is_instance_valid(binding.view) or not is_instance_valid(binding.container):
			return SystemResult.failure("物品会话包含无效视图或容器。")

		if binding.container == player_container:
			if not binding.allow_take or not binding.allow_put:
				return SystemResult.failure("玩家背包绑定必须允许拿取和放入。")
			if binding.quick_transfer_target:
				return SystemResult.failure("玩家背包不能作为快捷转移目标。")
			player_binding_count += 1

		if binding.quick_transfer_target:
			if not binding.allow_put:
				return SystemResult.failure("快捷转移目标必须允许放入物品。")
			quick_target_count += 1

	if player_binding_count != 1:
		return SystemResult.failure("物品会话必须包含唯一玩家背包绑定。")
	if quick_target_count > 1:
		return SystemResult.failure("物品会话最多只能包含一个快捷转移目标。")

	return SystemResult.success()


# 连接当前全部容器视图的槽位点击信号。
func _connect_binding_views() -> void:
	for binding: ItemContainerBinding in _bindings:
		assert(not binding.view.slot_clicked.is_connected(_on_container_slot_clicked),
			"ItemUiSessionCtrl：容器视图重复连接槽位输入。")
		binding.view.slot_clicked.connect(_on_container_slot_clicked)


# 断开当前全部容器视图的槽位点击信号。
func _disconnect_binding_views() -> void:
	for binding: ItemContainerBinding in _bindings:
		if not is_instance_valid(binding.view):
			continue
		if binding.view.slot_clicked.is_connected(_on_container_slot_clicked):
			binding.view.slot_clicked.disconnect(_on_container_slot_clicked)


# 接收当前会话中任意容器视图发出的槽位点击。
func _on_container_slot_clicked(
	container: ItemContainerComp,
	slot_id: int,
	button_index: int,
	ctrl_pressed: bool,
	shift_pressed: bool
) -> void:
	var result := try_handle_slot_input(container, slot_id, button_index, ctrl_pressed, shift_pressed)
	feedback_requested.emit(result.message)


# 右键取消当前鼠标持物，但不关闭所在面板。
# excluded_containers：正在失效、不能再作为归还目标的容器。
func try_cancel_cursor_item(excluded_containers: Array[ItemContainerComp] = []) -> SystemResult:
	return _try_return_cursor_item(excluded_containers)


# 按来源槽、来源容器、玩家背包和当前区域地面的顺序归还鼠标物品。
# excluded_containers：正在失效、不能再作为归还目标的容器。
func _try_return_cursor_item(excluded_containers: Array[ItemContainerComp]) -> SystemResult:
	if is_cursor_empty():
		_clear_cursor_origin()
		return SystemResult.success("鼠标当前没有持有物品。")

	var origin_container_valid := (
		is_instance_valid(_cursor_origin_container)
		and not excluded_containers.has(_cursor_origin_container)
	)
	var origin_slot_valid := (
		origin_container_valid
		and _cursor_origin_slot_id >= 0
		and _cursor_origin_slot_id < _cursor_origin_container.get_slot_count()
	)

	if origin_slot_valid:
		_try_return_to_slot(_cursor_origin_container, _cursor_origin_slot_id)

	if not is_cursor_empty() and origin_container_valid:
		_try_return_to_container(_cursor_origin_container)

	if (
		not is_cursor_empty()
		and is_instance_valid(_player_container)
		and not excluded_containers.has(_player_container)
		and _cursor_origin_container != _player_container
	):
		_try_return_to_container(_player_container)

	if not is_cursor_empty():
		_try_drop_cursor_remainder()

	if is_cursor_empty():
		_clear_cursor_origin()
		return SystemResult.success("鼠标物品已安全归还。")

	var remaining_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
	return SystemResult.failure("当前没有足够空间接收鼠标物品。", {
		"item_id": remaining_stack.item_id,
		"amount": remaining_stack.amount,
	})


# 尝试把鼠标物品归还到指定稳定槽位。
# target：准备接收物品的目标容器。
# target_slot_id：优先接收物品的目标槽位。
func _try_return_to_slot(target: ItemContainerComp, target_slot_id: int) -> void:
	var cursor_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
	if cursor_stack == null:
		return

	_cursor_container.try_transfer_slot_to_slot(
		target,
		CURSOR_SLOT_ID,
		target_slot_id,
		cursor_stack.item_id,
		cursor_stack.amount
	)


# 尝试把剩余鼠标物品放入目标容器的其他可用槽位。
# target：准备接收剩余物品的目标容器。
func _try_return_to_container(target: ItemContainerComp) -> void:
	var cursor_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
	if cursor_stack == null:
		return

	_cursor_container.try_transfer_slot_to_container(target, CURSOR_SLOT_ID, cursor_stack.item_id, cursor_stack.amount)


# 尝试在关闭面板前归还鼠标物品。
# excluded_containers：正在失效、不能再作为归还目标的容器。
func try_prepare_close(excluded_containers: Array[ItemContainerComp] = []) -> SystemResult:
	var return_result := _try_return_cursor_item(excluded_containers)
	if not is_cursor_empty():
		return SystemResult.failure("请先放置鼠标上的物品，当前不能关闭物品界面。", {
			"return_result": return_result.to_dictionary(),
		})

	return SystemResult.success("物品界面可以关闭。")


# 尝试把鼠标容器剩余物品放到当前玩家附近或区域 DropFallback。
# 形参：无。
func _try_drop_cursor_remainder() -> void:
	if not is_instance_valid(region_host_ctrl) or not is_instance_valid(_active_player):
		return
	var region_drop_ctrl := region_host_ctrl.get_active_region_drop_ctrl()
	if not is_instance_valid(region_drop_ctrl):
		return
	var remaining_stack := _cursor_container.get_stack(CURSOR_SLOT_ID)
	if remaining_stack == null:
		return
	region_drop_ctrl.try_drop_from_container(
		_cursor_container,
		CURSOR_SLOT_ID,
		remaining_stack.item_id,
		remaining_stack.amount,
		_active_player.global_position
	)


# 清理鼠标物品的来源记录。
func _clear_cursor_origin() -> void:
	_cursor_origin_container = null
	_cursor_origin_slot_id = -1


# 根据鼠标按键和修饰键处理槽位输入。
# container：被点击的真实物品容器。
# slot_id：被点击的槽位 ID。
# button_index：触发点击的鼠标按键。
# ctrl_pressed：是否按住 Ctrl。
# shift_pressed：是否按住 Shift。
func try_handle_slot_input(
	container: ItemContainerComp,
	slot_id: int,
	button_index: int,
	ctrl_pressed: bool,
	shift_pressed: bool
) -> SystemResult:
	if button_index == MOUSE_BUTTON_RIGHT:
		return try_cancel_cursor_item()
	if button_index != MOUSE_BUTTON_LEFT:
		return SystemResult.failure("当前鼠标按键不支持物品操作。")

	return try_left_click(container, slot_id, ctrl_pressed, shift_pressed)


# 根据点击容器和快捷键状态执行左键操作。
# container：被点击的真实物品容器。
# slot_id：被点击的槽位 ID。
# ctrl_pressed：是否按住 Ctrl。
# shift_pressed：是否按住 Shift。
func try_left_click(
	container: ItemContainerComp,
	slot_id: int,
	ctrl_pressed: bool,
	shift_pressed: bool
) -> SystemResult:
	if not _is_known_container(container):
		return SystemResult.failure("被点击的容器不属于当前物品会话。")
	if slot_id < 0 or slot_id >= container.get_slot_count():
		return SystemResult.failure("被点击的槽位不存在。")

	# 鼠标持有物品时，修饰键不改变普通放置或交换行为。
	if not is_cursor_empty():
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
		var target_binding := _get_quick_transfer_binding()
		if target_binding == null:
			return SystemResult.failure("当前界面没有可用的快捷转移目标。")
		target = target_binding.container
	else:
		var source_binding := _find_container_binding(source)
		if source_binding == null or not source_binding.allow_take:
			return SystemResult.failure("当前容器不允许取出物品。")
		target = _player_container

	return source.try_transfer_slot_to_container(target, source_slot_id, source_stack.item_id, source_stack.amount)


# 把玩家背包内全部同类物品尽量转移到快捷目标。
# source：玩家背包。
# preferred_source_slot_id：玩家实际点击的优先源槽 ID。
func _quick_transfer_all_matching(source: ItemContainerComp, preferred_source_slot_id: int) -> SystemResult:
	var source_stack := source.get_stack(preferred_source_slot_id)
	if source_stack == null:
		return SystemResult.failure("被点击的玩家槽为空。")

	var target_binding := _get_quick_transfer_binding()
	if target_binding == null:
		return SystemResult.failure("当前界面没有可用的快捷转移目标。")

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
		return SystemResult.failure("被点击的容器不属于当前物品会话。")
	if container == _cursor_container:
		return SystemResult.failure("鼠标容器不能作为普通界面槽位使用。")
	if slot_id < 0 or slot_id >= container.get_slot_count():
		return SystemResult.failure("被点击的槽位不存在。")

	if is_cursor_empty():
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
	assert(cursor_stack != null, "ItemUiSessionCtrl：放置物品时鼠标槽不能为空。")

	var target_stack := target.get_stack(target_slot_id)
	if target_stack == null or cursor_stack.can_merge_with(target_stack):
		var result := _cursor_container.try_transfer_slot_to_slot(
			target,
			CURSOR_SLOT_ID,
			target_slot_id,
			cursor_stack.item_id,
			cursor_stack.amount
		)
		if result.succeeded and is_cursor_empty():
			_clear_cursor_origin()
		return result

	return _complete_stack_swap(target, target_slot_id, cursor_stack, target_stack)


# 完成鼠标来源槽和目标槽之间的完整交换。
# target：参与交换的目标容器。
# target_slot_id：目标槽位 ID。
# cursor_stack：鼠标当前物品堆副本。
# target_stack：目标槽当前物品堆副本。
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
	assert(returned.succeeded, "ItemUiSessionCtrl：交换预检通过后鼠标物品未能返回来源槽。")
	assert(is_cursor_empty(), "ItemUiSessionCtrl：交换开始前鼠标槽未能清空。")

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
		swap_result = _cursor_origin_container.try_swap_slots(target, _cursor_origin_slot_id, target_slot_id)

	_clear_cursor_origin()
	return swap_result


# 查找指定容器对应的绑定规则。
# container：需要查询的物品容器。
func _find_container_binding(container: ItemContainerComp) -> ItemContainerBinding:
	for binding: ItemContainerBinding in _bindings:
		if binding.container == container:
			return binding
	return null


# 返回当前会话声明的快捷转移目标。
func _get_quick_transfer_binding() -> ItemContainerBinding:
	for binding: ItemContainerBinding in _bindings:
		if binding.quick_transfer_target:
			return binding
	return null


# 判断容器是否属于当前物品会话。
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


# 鼠标容器内容改变时刷新跟随视图。
func _on_cursor_slot_changed(_slot_id: int, _previous_stack: ItemStack, current_stack: ItemStack) -> void:
	_cursor_item_view.refresh(current_stack)
	_cursor_item_view.visible = current_stack != null


# 更新鼠标物品位置，并限制在当前窗口范围内。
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
