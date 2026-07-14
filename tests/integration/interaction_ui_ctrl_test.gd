extends Node

# InteractionUiCtrl 普通交互提示路由的集成测试。

# 正式普通交互提示场景。
const INTERACTION_PROMPT_SCENE: PackedScene = preload("res://scenes/ui/interaction_prompt.tscn")

# 记录测试期间实际完成的业务交互次数。
var _interaction_finished_count: int = 0


# 测试使用的最小玩家交互检测器。
class MockPlayerInteractor:
	extends Area2D

	# 当前交互目标变化时发出。
	# interactable：新的当前目标；离开全部范围时为 null。
	signal active_interactable_changed(interactable: Area2D)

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
	InteractionService.interaction_finished.connect(_on_interaction_finished)

	var interactor := MockPlayerInteractor.new()
	interactor.name = "MockPlayerInteractor"
	add_child(interactor)

	var prompt := INTERACTION_PROMPT_SCENE.instantiate() as InteractionPromptCtrl
	add_child(prompt)

	var ctrl := InteractionUiCtrl.new()
	ctrl.player_interactor = interactor
	ctrl.interaction_prompt = prompt
	add_child(ctrl)

	var target_root := Node2D.new()
	target_root.name = "PromptTarget"
	var facility := FacilityComp.new()
	facility.name = "FacilityComp"
	facility.facility_id = 1004
	facility.instance_id = &"interaction_ui_ctrl_test_0001"
	target_root.add_child(facility)
	var interactable := InteractableComp.new()
	interactable.name = "MainInteractable"
	interactable.facility_comp = facility
	target_root.add_child(interactable)
	add_child(target_root)

	if not _expect(not prompt.visible and prompt.text.is_empty(), "没有当前目标时普通提示应该隐藏。"):
		return

	interactor.set_active_interactable(interactable)
	if not _expect(prompt.visible and prompt.text == "采集", "当前目标变化后没有显示配置提示。"):
		return
	if not _expect(_interaction_finished_count == 0, "InteractionUiCtrl 不应该执行交互业务。"):
		return

	interactor.set_active_interactable(null)
	if not _expect(not prompt.visible and prompt.text.is_empty(), "离开交互范围后没有清空普通提示。"):
		return

	target_root.free()
	ctrl.free()
	prompt.free()
	interactor.free()
	print("[WorldTreeTest] interaction UI ctrl passed")
	get_tree().quit(0)


# 记录真正完成的交互，确保 UI 路由不会触发业务。
# _ctx：完成交互的上下文；当前测试不读取。
# _result：交互结果；当前测试不读取。
func _on_interaction_finished(_ctx: InteractionCtx, _result: SystemResult) -> void:
	_interaction_finished_count += 1


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的条件。
# message：失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
