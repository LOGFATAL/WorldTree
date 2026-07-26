extends Node

# InteractionUiCtrl 普通交互提示路由的集成测试。

# 正式普通交互提示场景。
const INTERACTION_PROMPT_SCENE: PackedScene = preload("res://scenes/ui/interaction_prompt.tscn")

# 正式非模态修复 Overlay 场景。
const REPAIR_OVERLAY_SCENE: PackedScene = preload("res://scenes/ui/repair_overlay.tscn")
const FACILITY_STATUS_OVERLAY_SCENE: PackedScene = preload("res://scenes/ui/facility/facility_status_overlay.tscn")

# 记录测试期间实际完成的业务交互次数。
var _interaction_request_finished_count: int = 0


# 测试使用的最小玩家交互检测器。
class MockPlayerInteractor:
	extends PlayerInteractor

	# 当前模拟的交互目标。
	var active_interactable: Area2D = null


	# 返回当前模拟交互目标。形参：无。
	func get_active_interactable() -> Area2D:
		return active_interactable


	# 修改当前目标并发出变化信号。
	# interactable：新的模拟交互目标。
	func set_active_interactable(interactable: Area2D) -> void:
		active_interactable = interactable
		active_interactable_changed.emit(active_interactable)


# 验证目标进入、离开和纯 UI 路由行为。形参：无。
func _ready() -> void:
	_reset_ui_state()
	InteractionService.interaction_request_finished.connect(_on_interaction_request_finished)

	var interactor := MockPlayerInteractor.new()
	interactor.name = "MockPlayerInteractor"
	add_child(interactor)

	var prompt := INTERACTION_PROMPT_SCENE.instantiate() as InteractionPromptCtrl
	add_child(prompt)
	var repair_overlay := REPAIR_OVERLAY_SCENE.instantiate() as RepairOverlay
	add_child(repair_overlay)
	var facility_status_overlay := FACILITY_STATUS_OVERLAY_SCENE.instantiate() as FacilityStatusOverlay
	add_child(facility_status_overlay)

	var ctrl := InteractionUiCtrl.new()
	ctrl.player_interactor = interactor
	ctrl.interaction_prompt = prompt
	ctrl.repair_overlay = repair_overlay
	ctrl.facility_status_overlay = facility_status_overlay
	add_child(ctrl)

	var player := PlayerCtrl.new()
	player.name = "Player"
	var player_container := ItemContainerComp.new()
	player_container.name = "Inventory"
	player.item_container = player_container
	player.add_child(player_container)
	add_child(player)

	var target_root := Node2D.new()
	target_root.name = "PromptTarget"
	var resource_point := ResourcePointComp.new()
	resource_point.name = "ResourcePointComp"
	resource_point.resource_point_id = 40000
	resource_point.instance_id = &"interaction_ui_ctrl_test_0001"
	target_root.add_child(resource_point)
	var interactable := InteractableComp.new()
	interactable.name = "MainInteractable"
	interactable.source_comp = resource_point
	interactable.action_target = resource_point
	target_root.add_child(interactable)
	add_child(target_root)

	if not _expect(not prompt.visible and prompt.text.is_empty(), "没有当前目标时普通提示应该隐藏。"):
		return

	interactor.set_active_interactable(interactable)
	if not _expect(prompt.visible and prompt.text == "采集", "当前目标变化后没有显示配置提示。"):
		return
	if not _expect(_interaction_request_finished_count == 0, "InteractionUiCtrl 不应该执行交互业务。"):
		return

	if not _expect(UiStateService.open_player_panel(player).succeeded, "测试应该能够进入玩家面板模态状态。"):
		return
	if not _expect(not prompt.visible and prompt.text.is_empty(), "模态面板打开时应该隐藏普通交互提示。"):
		return

	interactor.set_active_interactable(null)
	interactor.set_active_interactable(interactable)
	if not _expect(not prompt.visible, "模态面板期间目标变化不得重新显示普通提示。"):
		return
	if not _expect(UiStateService.commit_close(UiStateService.ModalUi.PLAYER_PANEL).succeeded, "测试应该能够关闭玩家面板模态状态。"):
		return
	if not _expect(prompt.visible and prompt.text == "采集", "模态面板关闭后应该重新路由当前交互目标。"):
		return

	interactor.set_active_interactable(null)
	if not _expect(not prompt.visible and prompt.text.is_empty(), "离开交互范围后没有清空普通提示。"):
		return
	if not _test_live_interactable_state_refresh():
		return

	target_root.free()
	ctrl.free()
	repair_overlay.free()
	facility_status_overlay.free()
	prompt.free()
	interactor.free()
	player.free()
	print("[WorldTreeTest] interaction UI ctrl passed")
	get_tree().quit(0)


# 验证候选持续在范围内时，可用性和设施状态变化会立即重算目标并刷新提示。
# 形参：无。
func _test_live_interactable_state_refresh() -> bool:
	var player := Node2D.new()
	player.name = "LiveStatePlayer"
	var interactor := PlayerInteractor.new()
	interactor.name = "InteractionDetector"
	player.add_child(interactor)
	add_child(player)

	var prompt := INTERACTION_PROMPT_SCENE.instantiate() as InteractionPromptCtrl
	add_child(prompt)
	var overlay := REPAIR_OVERLAY_SCENE.instantiate() as RepairOverlay
	add_child(overlay)
	var facility_status_overlay := FACILITY_STATUS_OVERLAY_SCENE.instantiate() as FacilityStatusOverlay
	add_child(facility_status_overlay)
	var ctrl := InteractionUiCtrl.new()
	ctrl.player_interactor = interactor
	ctrl.interaction_prompt = prompt
	ctrl.repair_overlay = overlay
	ctrl.facility_status_overlay = facility_status_overlay
	add_child(ctrl)

	var target_root := Node2D.new()
	target_root.position = Vector2(10, 0)
	var resource_point := ResourcePointComp.new()
	resource_point.resource_point_id = 40000
	resource_point.instance_id = &"interaction_ui_live_state_0001"
	target_root.add_child(resource_point)
	var interactable := InteractableComp.new()
	interactable.source_comp = resource_point
	interactable.action_target = resource_point
	target_root.add_child(interactable)
	add_child(target_root)

	var farther_root := Node2D.new()
	farther_root.position = Vector2(20, 0)
	var farther_resource_point := ResourcePointComp.new()
	farther_resource_point.resource_point_id = 40000
	farther_resource_point.instance_id = &"interaction_ui_live_state_0002"
	farther_root.add_child(farther_resource_point)
	var farther_interactable := InteractableComp.new()
	farther_interactable.source_comp = farther_resource_point
	farther_interactable.action_target = farther_resource_point
	farther_root.add_child(farther_interactable)
	add_child(farther_root)

	interactor._on_area_entered(farther_interactable)
	interactor._on_area_entered(interactable)
	if not _expect(interactor.get_active_interactable() == interactable and prompt.visible, "有效候选进入后应该立即显示提示。"):
		return false

	interactable.enabled = false
	var switched_to_farther: bool = interactor.get("_active_interactable") == farther_interactable and prompt.visible
	if not _expect(switched_to_farther, "持续重叠的近目标禁用后应该立即切换到远目标。"):
		return false

	interactable.enabled = true
	var restored_nearest: bool = interactor.get("_active_interactable") == interactable and prompt.visible
	if not _expect(restored_nearest, "持续重叠的近目标重新启用后应该立即恢复为当前目标。"):
		return false

	var observed := {"refreshes": 0}
	interactor.active_interactable_changed.connect(func(current: Area2D) -> void:
		if current == interactable:
			observed["refreshes"] += 1
	)
	resource_point.interaction_state_changed.emit()
	if not _expect(observed["refreshes"] == 1, "当前来源状态变化后应该刷新同一个活动目标。"):
		return false

	resource_point.free()
	var invalidation_switched: bool = interactor.get("_active_interactable") == farther_interactable and prompt.visible
	if not _expect(invalidation_switched, "近来源身份退出后应该立即切换到仍有效的远目标。"):
		return false

	farther_interactable.enabled = false
	if not _expect(interactor.get("_active_interactable") == null and not prompt.visible, "全部候选禁用后应该立即隐藏提示。"):
		return false

	target_root.free()
	farther_root.free()
	ctrl.free()
	overlay.free()
	facility_status_overlay.free()
	prompt.free()
	player.free()
	return true


# 记录真正完成的交互，确保 UI 路由不会触发业务。
# _ctx：完成交互的上下文；当前测试不读取。
# _result：交互结果；当前测试不读取。
func _on_interaction_request_finished(_ctx: InteractionCtx, _result: SystemResult) -> void:
	_interaction_request_finished_count += 1


# 把测试开始前残留的模态状态恢复为 NONE。
func _reset_ui_state() -> void:
	if not UiStateService.is_modal_open():
		return
	var result := UiStateService.commit_close(UiStateService.active_modal)
	assert(result.succeeded, "InteractionUiCtrlTest：测试初始化时清理模态状态失败。")


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
