extends Node
class_name InteractionUiCtrl

# 交互 UI 路由控制器：在普通提示和非模态 RepairOverlay 之间切换。
# 它只负责界面路由，不执行任何交互业务。

# 当前地图中的玩家交互检测器。
@export var player_interactor: PlayerInteractor = null

# 显示普通交互提示的 Label 节点。
@export var interaction_prompt: InteractionPromptCtrl = null

# 显示当前破损设施修复材料和按钮的非模态视图。
@export var repair_overlay: RepairOverlay = null

# 当前为成功修复后重新路由而监听的修复组件。
var _active_repair_comp: FacilityRepairComp = null


# 节点就绪后连接当前目标变化信号，并立即刷新一次提示。形参：无。
func _ready() -> void:
	assert(player_interactor != null, "InteractionUiCtrl：缺少 PlayerInteractor。")
	assert(interaction_prompt != null, "InteractionUiCtrl：缺少 InteractionPrompt。")
	assert(repair_overlay != null, "InteractionUiCtrl：缺少 RepairOverlay。")

	player_interactor.active_interactable_changed.connect(_on_active_interactable_changed)
	UiStateService.active_modal_changed.connect(_on_active_modal_changed)

	var active_interactable := player_interactor.get_active_interactable()
	_on_active_interactable_changed(active_interactable)


# 根据玩家当前交互目标显示或清空普通提示。
# interactable：当前距离最近的可交互区域；离开全部范围时为 null。
func _on_active_interactable_changed(interactable: Area2D) -> void:
	if UiStateService.is_modal_open() or interactable == null:
		_clear_routes()
		return

	var typed_interactable := interactable as InteractableComp
	var repair_comp: FacilityRepairComp = null
	if typed_interactable != null:
		repair_comp = typed_interactable.action_target as FacilityRepairComp
	if repair_comp != null and typed_interactable.facility_comp != null and typed_interactable.facility_comp.level == 0:
		var player := player_interactor.get_parent() as PlayerCtrl
		assert(player != null, "InteractionUiCtrl：PlayerInteractor 的父节点必须是 PlayerCtrl。")
		_show_repair_route(typed_interactable, repair_comp, player)
		return

	_clear_repair_route()
	interaction_prompt.show_interactable(interactable)


# 根据模态界面状态隐藏或恢复当前普通交互提示。
# _previous：变化前的模态状态；当前逻辑不读取。
# current：变化后的模态状态。
func _on_active_modal_changed(_previous: UiStateService.ModalUi, current: UiStateService.ModalUi) -> void:
	if current != UiStateService.ModalUi.NONE:
		_clear_routes()
		return

	var active_interactable := player_interactor.get_active_interactable()
	_on_active_interactable_changed(active_interactable)


# 显示当前破损设施 Overlay，并监听修复完成后的同目标重新路由。
# interactable：当前破损设施的交互区域。
# repair_comp：当前设施修复组件。
# player：当前玩家。
func _show_repair_route(interactable: InteractableComp, repair_comp: FacilityRepairComp, player: PlayerCtrl) -> void:
	interaction_prompt.clear_prompt()
	if _active_repair_comp != repair_comp:
		_clear_repair_route()
		_active_repair_comp = repair_comp
		_active_repair_comp.repair_completed.connect(_on_repair_completed)
	repair_overlay.show_repair(interactable, repair_comp, player)


# 清理普通提示和修复 Overlay。
# 形参：无。
func _clear_routes() -> void:
	interaction_prompt.clear_prompt()
	_clear_repair_route()


# 断开当前修复组件并隐藏 RepairOverlay。
# 形参：无。
func _clear_repair_route() -> void:
	if is_instance_valid(_active_repair_comp):
		if _active_repair_comp.repair_completed.is_connected(_on_repair_completed):
			_active_repair_comp.repair_completed.disconnect(_on_repair_completed)
	_active_repair_comp = null
	repair_overlay.clear_repair()


# 修复完成后重新检查同一个当前目标应显示普通提示还是修复 Overlay。
# _previous_level：修复前等级；当前路由不直接使用。
# _current_level：修复后等级；当前路由从 FacilityComp 读取最终状态。
func _on_repair_completed(_previous_level: int, _current_level: int) -> void:
	var active_interactable := player_interactor.get_active_interactable()
	_on_active_interactable_changed(active_interactable)
