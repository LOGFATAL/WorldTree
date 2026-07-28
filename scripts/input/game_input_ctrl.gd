extends Node
class_name GameInputCtrl

# 场景级游戏输入控制器：统一消费世界交互、玩家面板和取消输入。
# 它负责按模态 UI 状态路由按键，并向玩家提供经过屏蔽的交互键按住状态。

# 世界交互使用的 InputMap action。
const INTERACT_ACTION := &"interact"

# 玩家背包面板使用的 InputMap action。
const PLAYER_PANEL_ACTION := &"player_panel_toggle"

# 当前模态界面取消操作使用的 InputMap action。
const CANCEL_ACTION := &"ui_cancel"

# 当前场景中的玩家。
@export var player: PlayerCtrl = null

# 当前玩家用于选择和触发世界交互目标的检测器。
@export var player_interactor: PlayerInteractor = null

# 当前场景中的玩家背包面板控制器。
@export var player_panel: PlayerPanelCtrl = null

# 当前场景中的设施面板控制器。
@export var facility_panel: FacilityPanelCtrl = null

# 当前场景中的公共交谈面板控制器。
@export var talk_panel: TalkPanelCtrl = null

# 当前场景中的任务布告栏面板控制器。
@export var twigling_management_panel: TwiglingManagementPanelCtrl = null

# 当前场景中的小人详情面板控制器。
@export var twigling_detail_panel: TwiglingDetailPanelCtrl = null

# 当前是否需要等待物理交互键真正松开后才恢复 held 查询。
var _interact_suppressed_until_release := false

# 区域切换期间是否消费全部正式游戏输入。
var _input_blocked: bool = false


# 节点就绪后验证场景引用、绑定玩家并监听模态状态。
# 形参：无。
func _ready() -> void:
	assert(player != null, "GameInputCtrl：缺少 Player。")
	assert(player_interactor != null, "GameInputCtrl：缺少 PlayerInteractor。")
	assert(player_panel != null, "GameInputCtrl：缺少 PlayerPanel。")
	assert(facility_panel != null, "GameInputCtrl：缺少 FacilityPanel。")
	assert(talk_panel != null, "GameInputCtrl：缺少 TalkPanel。")
	assert(twigling_management_panel != null, "GameInputCtrl：缺少 TwiglingManagementPanel。")
	assert(twigling_detail_panel != null, "GameInputCtrl：缺少 TwiglingDetailPanel。")

	player.bind_input_ctrl(self)
	UiStateService.active_modal_changed.connect(_on_active_modal_changed)
	set_process(false)


# 在交互输入被屏蔽时观察按键松开，并解除屏蔽。
# _delta：当前帧间隔；本函数不依赖具体时间值。
func _process(_delta: float) -> void:
	if Input.is_action_pressed(INTERACT_ACTION):
		return
	_interact_suppressed_until_release = false
	set_process(false)


# 根据一次未处理输入事件和当前模态状态执行唯一输入分支。
# event：Godot 传入的未处理输入事件。
func _unhandled_input(event: InputEvent) -> void:
	if _input_blocked:
		if (
			event.is_action_pressed(INTERACT_ACTION)
			or event.is_action_pressed(PLAYER_PANEL_ACTION)
			or event.is_action_pressed(CANCEL_ACTION)
		):
			get_viewport().set_input_as_handled()
		return

	var key_event := event as InputEventKey
	if key_event != null and key_event.echo:
		return

	var modal := UiStateService.active_modal

	if event.is_action_pressed(INTERACT_ACTION):
		get_viewport().set_input_as_handled()
		if modal == UiStateService.ModalUi.NONE:
			player_interactor.try_interact()
		elif modal == UiStateService.ModalUi.FACILITY:
			facility_panel.try_close_panel()
		elif modal == UiStateService.ModalUi.TWIGLING_MANAGEMENT:
			assert(is_instance_valid(twigling_management_panel), "GameInputCtrl：小人管理状态缺少面板控制器。")
			if is_instance_valid(twigling_management_panel):
				twigling_management_panel.try_close_panel()
		elif modal == UiStateService.ModalUi.TWIGLING_DETAIL:
			twigling_detail_panel.try_close_panel()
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
		elif modal == UiStateService.ModalUi.TALK:
			talk_panel.try_close_panel()
		elif modal == UiStateService.ModalUi.TWIGLING_MANAGEMENT:
			assert(is_instance_valid(twigling_management_panel), "GameInputCtrl：小人管理状态缺少面板控制器。")
			if is_instance_valid(twigling_management_panel):
				twigling_management_panel.try_cancel_or_close_panel()
		elif modal == UiStateService.ModalUi.TWIGLING_DETAIL:
			twigling_detail_panel.try_close_panel()
		else:
			facility_panel.try_close_panel()


# 查询当前是否允许把物理交互键视为世界中的持续按住。
# 形参：无。
# 返回：世界无模态界面、输入未屏蔽且交互键按住时返回 true。
func is_world_interact_held() -> bool:
	return (
		UiStateService.active_modal == UiStateService.ModalUi.NONE
		and not _input_blocked
		and not _interact_suppressed_until_release
		and Input.is_action_pressed(INTERACT_ACTION)
	)


# 屏蔽 held-interact，直到物理交互键真正松开。
# 形参：无。
func suppress_interact_until_release() -> void:
	_interact_suppressed_until_release = true
	set_process(true)


# 模态界面关闭时避免仍按住的 E 穿透回世界交互。
# previous：变化前的模态状态。
# current：变化后的模态状态。
func _on_active_modal_changed(previous: UiStateService.ModalUi, current: UiStateService.ModalUi) -> void:
	if previous != UiStateService.ModalUi.NONE and current == UiStateService.ModalUi.NONE:
		if Input.is_action_pressed(INTERACT_ACTION):
			suppress_interact_until_release()


# 设置区域切换期间的正式输入阻塞状态。
# blocked：true 消费 E、B、Esc；false 恢复正常路由。
func set_input_blocked(blocked: bool) -> void:
	_input_blocked = blocked


# 返回当前正式游戏输入是否被场景事务屏蔽。形参：无。
func is_input_blocked() -> bool:
	return _input_blocked
