extends Control
class_name TwiglingDetailPanelCtrl

# 小人详情面板：只显示个体知识并转发跟学命令。

@export var craft_work_ctrl: TwiglingCraftWorkCtrl = null

@onready var _name_label: Label = %NameLabel
@onready var _work_kind_label: Label = %WorkKindLabel
@onready var _recipe_list: ItemList = %RecipeList
@onready var _learning_label: Label = %LearningLabel
@onready var _learning_button: Button = %LearningButton
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _close_button: Button = %CloseButton

var _player: PlayerCtrl = null
var _detail_comp: TwiglingDetailComp = null
var _movement_was_enabled: bool = true


# 节点就绪时绑定模态打开和按钮命令。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(craft_work_ctrl), "TwiglingDetailPanelCtrl：缺少 TwiglingCraftWorkCtrl。")
	_learning_button.pressed.connect(_on_learning_pressed)
	_close_button.pressed.connect(func() -> void: try_close_panel())
	UiStateService.twigling_detail_open_requested.connect(_on_open_requested)
	hide()


# 响应正式 OPEN 上下文并冻结玩家移动。
# ctx：包含 Player 和 TwiglingDetailComp 的交互上下文。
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


# 关闭面板并精确恢复打开前移动状态。
# 形参：无。
func try_close_panel() -> SystemResult:
	if not visible and UiStateService.active_modal != UiStateService.ModalUi.TWIGLING_DETAIL:
		return SystemResult.success("小人详情已经关闭。")
	return _force_close(true)


# 切换当前小人的跟学会话。
# 形参：无。
func _on_learning_pressed() -> void:
	if not is_instance_valid(_detail_comp) or not is_instance_valid(_player):
		return
	var twigling := _detail_comp.twigling_ctrl
	var enabled := not craft_work_ctrl.is_follow_learning(twigling.actor_instance_id)
	var result := craft_work_ctrl.request_follow_learning(twigling, _player, enabled)
	_feedback_label.text = result.message
	_refresh()


# 从小人和 CraftWorkCtrl 的最终状态重建显示。
# 形参：无。
func _refresh() -> void:
	if not is_instance_valid(_detail_comp) or not is_instance_valid(_detail_comp.twigling_ctrl):
		return
	var twigling := _detail_comp.twigling_ctrl
	var type_info := ConfigDb.twigling.get_type(twigling.type_id)
	_name_label.text = type_info.name if type_info != null else "小人 %s" % twigling.actor_instance_id
	_work_kind_label.text = _work_kind_text(twigling.get_work_kind())
	_recipe_list.clear()
	for recipe_id: int in twigling.get_learned_recipe_ids():
		var recipe := ConfigDb.recipe.get_recipe(recipe_id)
		var label := recipe.desc if recipe != null and not recipe.desc.is_empty() else "配方 %d" % recipe_id
		_recipe_list.add_item(label)
	if _recipe_list.item_count == 0:
		_recipe_list.add_item("尚未学会配方")
	var following := craft_work_ctrl.is_follow_learning(twigling.actor_instance_id)
	_learning_label.text = "正在跟学" if following else "未跟学"
	_learning_button.text = "停止跟学" if following else "开始跟学"
	var validation := craft_work_ctrl.can_follow_learning(twigling, _player)
	_learning_button.disabled = not following and not validation.succeeded
	if not following and not validation.succeeded:
		_feedback_label.text = validation.message


# 返回稳定工种显示文本。
# work_kind：GlobalConfig.WorkKind。
func _work_kind_text(work_kind: int) -> String:
	match work_kind:
		GlobalConfig.WorkKind.CRAFT:
			return "制作"
		GlobalConfig.WorkKind.GATHER:
			return "采集"
		GlobalConfig.WorkKind.FARM:
			return "种植"
		GlobalConfig.WorkKind.RANCH:
			return "畜牧"
		GlobalConfig.WorkKind.COMBAT:
			return "战斗"
	return "未知"


# 玩家退出树时清理面板且不恢复无效玩家。
# 形参：无。
func _on_player_tree_exiting() -> void:
	_force_close(false)


# 小人详情目标失效时恢复仍有效的玩家。
# 形参：无。
func _on_detail_tree_exiting() -> void:
	_force_close(true)


# 清理节点回调、移动和模态状态。
# restore_movement：是否恢复仍有效玩家的打开前移动状态。
func _force_close(restore_movement: bool) -> SystemResult:
	_disconnect_targets()
	hide()
	if restore_movement and is_instance_valid(_player):
		_player.set_movement_enabled(_movement_was_enabled)
	_player = null
	_detail_comp = null
	if UiStateService.active_modal == UiStateService.ModalUi.TWIGLING_DETAIL:
		var result := UiStateService.commit_close(UiStateService.ModalUi.TWIGLING_DETAIL)
		assert(result.succeeded, "TwiglingDetailPanelCtrl：提交关闭失败。")
	return SystemResult.success("小人详情已关闭。")


# 断开仍有效的世界目标退出回调。
# 形参：无。
func _disconnect_targets() -> void:
	if is_instance_valid(_player) and _player.tree_exiting.is_connected(_on_player_tree_exiting):
		_player.tree_exiting.disconnect(_on_player_tree_exiting)
	if is_instance_valid(_detail_comp) and _detail_comp.tree_exiting.is_connected(_on_detail_tree_exiting):
		_detail_comp.tree_exiting.disconnect(_on_detail_tree_exiting)
