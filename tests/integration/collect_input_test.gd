extends Node

# 计时采集真实输入链集成测试。
# 它通过 GameInputCtrl 验证轻按松开、B 中断和连续失败后的松开门槛。

# 测试使用的正式区域掉落合同。
const ROOT_SURFACE_SCENE: PackedScene = preload("res://scenes/world/root_surface/root_surface_formal.tscn")

# 当前测试使用的玩家。
@onready var _player: PlayerCtrl = $Player

# 当前玩家的物品容器。
@onready var _container: ItemContainerComp = $Player/Inventory

# 当前玩家的交互检测器。
@onready var _interactor: PlayerInteractor = $Player/InteractionDetector

# 当前玩家的采集控制器。
@onready var _collect_ctrl: CollectCtrl = $Player/CollectCtrl

# 当前玩家头顶的采集进度条。
@onready var _progress_view: CollectProgressView = $Player/CollectProgressView

# 当前测试使用的污水池交互区域。
@onready var _interactable: InteractableComp = $PollutedPool/MainInteractable

# 当前测试使用的玩家面板。
@onready var _player_panel: PlayerPanelCtrl = $PlayerPanel

# 当前场景级输入控制器。
@onready var _input_ctrl: GameInputCtrl = $GameInputCtrl

# 当前污水池采集配置中的唯一产物 ID。
var _output_item_id := 0

# 当前污水池单轮采集配置的产物数量。
var _output_amount := 0

# 当前污水池单轮采集配置的耗时。
var _duration := 0.0

# 当前测试动态创建的正式区域。
var _region: RegionCtrl = null

# 当前区域负责采集 overflow 的掉落控制器。
var _drop_ctrl: RegionDropCtrl = null


# 场景就绪后执行全部真实输入链验收。
# 形参：无。
func _ready() -> void:
	_reset_global_state()
	_region = ROOT_SURFACE_SCENE.instantiate() as RegionCtrl
	add_child(_region)
	_drop_ctrl = _region.region_drop_ctrl
	_drop_ctrl.bind_player(_player)
	_collect_ctrl.bind_region_drop_ctrl(_drop_ctrl)
	_container.setup_default_slots(1)
	_interactor._on_area_entered(_interactable)
	if not _load_collection_snapshot():
		return

	if not await _test_tap_release_continues_current_round():
		return
	if not await _test_b_cancels_and_opens_player_panel():
		return
	if not await _test_capacity_failure_requires_release():
		return

	print("[WorldTreeTest] collect input passed")
	get_tree().quit(0)


# 验证轻按并松开 E 后，已经开始的当前轮仍然完成。
# 形参：无。
func _test_tap_release_continues_current_round() -> bool:
	_interactor._on_area_entered(_interactable)
	await _press_action(&"interact")
	if not _expect(_collect_ctrl.is_collecting(), "轻按 E 应该开始一轮采集。"):
		return false
	await _release_action(&"interact")
	if not _expect(_collect_ctrl.is_collecting(), "松开 E 不应该取消已经开始的当前轮。"):
		return false

	await get_tree().create_timer(_duration + 0.1).timeout
	if not _expect(not _collect_ctrl.is_collecting(), "轻按启动的采集应该在计时结束后完成。"):
		return false
	if not _expect(_container.get_amount(_output_item_id) == _output_amount, "轻按启动的一轮采集应该获得配置数量的产物。"):
		return false
	return _expect(not _progress_view.visible, "轻按启动的一轮完成后进度条应该隐藏。")


# 验证采集中按 B 会取消采集并打开玩家面板。
# 形参：无。
func _test_b_cancels_and_opens_player_panel() -> bool:
	_interactor._on_area_entered(_interactable)
	await _press_action(&"interact")
	if not _expect(_collect_ctrl.is_collecting() and _progress_view.visible, "B 中断测试应该先进入采集中。"):
		return false

	await _send_action(&"player_panel_toggle")
	if not _expect(not _collect_ctrl.is_collecting(), "采集中按 B 应该取消当前轮。"):
		return false
	if not _expect(
		_player_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.PLAYER_PANEL,
		"采集中按 B 应该继续打开玩家面板。"
	):
		return false
	if not _expect(
		not _progress_view.visible and _container.get_amount(_output_item_id) == _output_amount,
		"B 取消后进度条应隐藏且不得产生新物品。"
	):
		return false

	await _release_action(&"interact")
	await _send_action(&"player_panel_toggle")
	return _expect(
		not _player_panel.visible and UiStateService.active_modal == UiStateService.ModalUi.NONE,
		"B 中断测试结束后应该安全关闭玩家面板。"
	)


# 验证本轮 overflow 落地后，下一轮容量预检失败会屏蔽 E 到真正松开。
# 形参：无。
func _test_capacity_failure_requires_release() -> bool:
	if not _expect(_container.try_remove_item(_output_item_id, _output_amount), "容量失败测试应该先清空上一轮产物。"):
		return false

	_interactor._on_area_entered(_interactable)
	await _press_action(&"interact")
	if not _expect(_collect_ctrl.is_collecting(), "容量失败测试应该成功开始采集。"):
		return false
	if not _expect(_container.try_add_item(1003, 1), "计时期间应该能够占用唯一背包格子。"):
		return false

	_collect_ctrl._physics_process(_duration)
	await get_tree().process_frame
	if not _expect(
		not _collect_ctrl.is_collecting() and _container.get_amount(_output_item_id) == 0,
		"本轮全部产物落地且下一轮容量预检失败后应该停止连续链。"
	):
		return false
	var overflow_drop := _drop_ctrl.get_drop(&"root_surface:1")
	if not _expect(is_instance_valid(overflow_drop) and overflow_drop.amount == _output_amount, "背包满时本轮产物必须完整落地。"):
		return false
	if not _expect(not _input_ctrl.is_world_interact_held(), "下一轮容量预检失败后 held-interact 应该被屏蔽到松开。"):
		return false
	if not _expect(_container.try_remove_item(1003, 1), "容量失败测试应该能够释放背包格子。"):
		return false
	if is_instance_valid(overflow_drop):
		_drop_ctrl.try_pickup(overflow_drop.drop_id, _container)
	if not _expect(_container.try_remove_item(_output_item_id, _output_amount), "重启测试应该清理上一轮落地产物。"):
		return false

	await get_tree().process_frame
	await get_tree().process_frame
	if not _expect(not _collect_ctrl.is_collecting(), "E 仍按住时释放容量也不能自动重新开始。"):
		return false

	await _release_action(&"interact")
	await _press_action(&"interact")
	if not _expect(_collect_ctrl.is_collecting(), "真正松开并重新按下 E 后应该允许再次采集。"):
		return false
	await _release_action(&"interact")
	_collect_ctrl._physics_process(_duration)
	return _expect(_container.get_amount(_output_item_id) == _output_amount, "重新按下后完成的一轮应该正常产出。")


# 从污水池当前设施等级读取可调采集数值，供全部输入用例共享。
# 形参：无。
func _load_collection_snapshot() -> bool:
	var info := ConfigDb.facility.get_collection_info(
		_interactable.facility_comp.facility_id,
		_interactable.facility_comp.level
	)
	if not _expect(info != null and info.outputs.size() == 1, "污水池应该配置唯一采集产物。"):
		return false
	if not _expect(info.time_cost > 0.0 and info.outputs[0].amount > 0, "污水池采集数值必须有效。"):
		return false

	_output_item_id = info.outputs[0].id
	_output_amount = info.outputs[0].amount
	_duration = info.time_cost
	return true


# 发送一次完整的按下和松开动作。
# action：需要发送的 InputMap action。
func _send_action(action: StringName) -> void:
	await _press_action(action)
	await _release_action(action)


# 向输入系统发送一次按下动作并等待一帧。
# action：需要按下的 InputMap action。
func _press_action(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)
	await get_tree().process_frame


# 向输入系统发送一次松开动作并等待屏蔽状态更新。
# action：需要松开的 InputMap action。
func _release_action(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = false
	Input.parse_input_event(event)
	await get_tree().process_frame
	await get_tree().process_frame


# 清理测试启动前共享的输入、反馈和模态状态。
# 形参：无。
func _reset_global_state() -> void:
	Input.action_release(&"interact")
	FeedbackService.clear_message()
	if UiStateService.is_modal_open():
		var result := UiStateService.commit_close(UiStateService.active_modal)
		assert(result.succeeded, "CollectInputTest：清理模态状态失败。")


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
