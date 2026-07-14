extends Node
class_name GameInputCtrl

const INTERACT_ACTION := &"interact"
const PLAYER_PANEL_ACTION := &"player_panel_toggle"
const CANCEL_ACTION := &"ui_cancel"

@export var player: PlayerCtrl = null
@export var player_interactor: Area2D = null
@export var player_panel: PlayerPanelCtrl = null
@export var facility_panel: FacilityPanelCtrl = null

var _interact_suppressed_until_release := false


func _ready() -> void:
	assert(player != null, "GameInputCtrl：缺少 Player。")
	assert(player_interactor != null, "GameInputCtrl：缺少 PlayerInteractor。")
	assert(player_interactor.has_method("try_interact"), "GameInputCtrl：PlayerInteractor 缺少 try_interact()。")
	assert(player_panel != null, "GameInputCtrl：缺少 PlayerPanel。")
	assert(facility_panel != null, "GameInputCtrl：缺少 FacilityPanel。")

	UiStateService.active_modal_changed.connect(_on_active_modal_changed)
	set_process(false)


func _process(_delta: float) -> void:
	if Input.is_action_pressed(INTERACT_ACTION):
		return
	_interact_suppressed_until_release = false
	set_process(false)


func _unhandled_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event != null and key_event.echo:
		return

	var modal := UiStateService.active_modal

	if event.is_action_pressed(INTERACT_ACTION):
		get_viewport().set_input_as_handled()
		if modal == UiStateService.ModalUi.NONE:
			player_interactor.call(&"try_interact")
		elif modal == UiStateService.ModalUi.FACILITY:
			facility_panel.try_close_panel()
		return

	if event.is_action_pressed(PLAYER_PANEL_ACTION):
		get_viewport().set_input_as_handled()
		if modal == UiStateService.ModalUi.NONE:
			var result := UiStateService.open_player_panel(player)
			assert(result.succeeded, "GameInputCtrl：打开玩家面板失败。")
		elif modal == UiStateService.ModalUi.PLAYER_PANEL:
			player_panel.try_close_panel()
		return

	if event.is_action_pressed(CANCEL_ACTION) and modal != UiStateService.ModalUi.NONE:
		get_viewport().set_input_as_handled()
		if modal == UiStateService.ModalUi.PLAYER_PANEL:
			player_panel.try_close_panel()
		else:
			facility_panel.try_close_panel()


func is_world_interact_held() -> bool:
	return (
		UiStateService.active_modal == UiStateService.ModalUi.NONE
		and not _interact_suppressed_until_release
		and Input.is_action_pressed(INTERACT_ACTION)
	)


func suppress_interact_until_release() -> void:
	_interact_suppressed_until_release = true
	set_process(true)


func _on_active_modal_changed(previous: UiStateService.ModalUi, current: UiStateService.ModalUi) -> void:
	if previous != UiStateService.ModalUi.NONE and current == UiStateService.ModalUi.NONE:
		if Input.is_action_pressed(INTERACT_ACTION):
			suppress_interact_until_release()