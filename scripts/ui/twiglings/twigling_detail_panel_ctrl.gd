extends Control
class_name TwiglingDetailPanelCtrl

# 小人近距离详情：复用公共只读资料，并独占跟学命令和模态生命周期。

@export var craft_work_ctrl: TwiglingCraftWorkCtrl = null

@onready var _profile_view: TwiglingProfileView = get_node(
	"Center/Panel/Margin/Content/ProfileScroll/ProfileView"
)
@onready var _learning_label: Label = %LearningLabel
@onready var _learning_button: Button = %LearningButton
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _close_button: Button = %CloseButton

var _player: PlayerCtrl = null
var _detail_comp: TwiglingDetailComp = null
var _movement_was_enabled := true


func _ready() -> void:
	assert(is_instance_valid(craft_work_ctrl), "TwiglingDetailPanelCtrl：缺少 TwiglingCraftWorkCtrl。")
	assert(craft_work_ctrl.get_parent() is TwiglingTaskCtrl, "TwiglingDetailPanelCtrl：缺少 TwiglingTaskCtrl。")
	_learning_button.pressed.connect(_on_learning_pressed)
	_close_button.pressed.connect(func() -> void: try_close_panel())
	UiStateService.twigling_detail_open_requested.connect(_on_open_requested)
	hide()


func _on_open_requested(ctx: InteractionCtx) -> void:
	var player := ctx.actor as PlayerCtrl
	var detail := ctx.action_target as TwiglingDetailComp
	assert(is_instance_valid(player) and is_instance_valid(detail), "小人详情 OPEN 上下文无效。")
	_player = player
	_detail_comp = detail
	_movement_was_enabled = player.is_movement_enabled()
	player.set_movement_enabled(false)
	player.tree_exiting.connect(_on_player_tree_exiting, CONNECT_ONE_SHOT)
	detail.tree_exiting.connect(_on_detail_tree_exiting, CONNECT_ONE_SHOT)
	_refresh()
	show()


func try_close_panel() -> SystemResult:
	if not visible and UiStateService.active_modal != UiStateService.ModalUi.TWIGLING_DETAIL:
		return SystemResult.success("小人详情已经关闭。")
	return _force_close(true)


func _on_learning_pressed() -> void:
	if not is_instance_valid(_detail_comp) or not is_instance_valid(_player):
		return
	var twigling := _detail_comp.twigling_ctrl
	var enabled := not craft_work_ctrl.is_follow_learning(twigling.actor_instance_id)
	var result := craft_work_ctrl.request_follow_learning(twigling, _player, enabled)
	_feedback_label.text = result.message
	_refresh()


func _refresh() -> void:
	if not is_instance_valid(_detail_comp) or not is_instance_valid(_detail_comp.twigling_ctrl):
		return
	var twigling := _detail_comp.twigling_ctrl
	_profile_view.setup(twigling, craft_work_ctrl.get_parent() as TwiglingTaskCtrl, craft_work_ctrl)
	var following := craft_work_ctrl.is_follow_learning(twigling.actor_instance_id)
	_learning_label.text = "正在跟学" if following else "未跟学"
	_learning_button.text = "停止跟学" if following else "开始跟学"
	var validation := craft_work_ctrl.can_follow_learning(twigling, _player)
	_learning_button.disabled = not following and not validation.succeeded
	if not following and not validation.succeeded:
		_feedback_label.text = validation.message


func _on_player_tree_exiting() -> void:
	_force_close(false)


func _on_detail_tree_exiting() -> void:
	_force_close(true)


func _force_close(restore_movement: bool) -> SystemResult:
	_disconnect_targets()
	_profile_view.teardown()
	hide()
	if restore_movement and is_instance_valid(_player):
		_player.set_movement_enabled(_movement_was_enabled)
	_player = null
	_detail_comp = null
	if UiStateService.active_modal == UiStateService.ModalUi.TWIGLING_DETAIL:
		var result := UiStateService.commit_close(UiStateService.ModalUi.TWIGLING_DETAIL)
		assert(result.succeeded, "TwiglingDetailPanelCtrl：提交关闭失败。")
	return SystemResult.success("小人详情已关闭。")


func _disconnect_targets() -> void:
	if is_instance_valid(_player) and _player.tree_exiting.is_connected(_on_player_tree_exiting):
		_player.tree_exiting.disconnect(_on_player_tree_exiting)
	if is_instance_valid(_detail_comp) and _detail_comp.tree_exiting.is_connected(_on_detail_tree_exiting):
		_detail_comp.tree_exiting.disconnect(_on_detail_tree_exiting)
