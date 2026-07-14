extends Node
class_name InteractionUiCtrl

# 当前地图中的玩家交互检测器。
@export var player_interactor: Area2D = null

# 显示普通交互提示的 Label 节点。
@export var interaction_prompt: InteractionPromptCtrl = null


# 节点就绪后连接当前目标变化信号，并立即刷新一次提示。形参：无。
func _ready() -> void:
	assert(player_interactor != null, "InteractionUiCtrl：缺少 PlayerInteractor。")
	assert(interaction_prompt != null, "InteractionUiCtrl：缺少 InteractionPrompt。")
	assert(player_interactor.has_signal("active_interactable_changed"), "InteractionUiCtrl：目标节点缺少目标变化信号。")
	assert(player_interactor.has_method("get_active_interactable"), "InteractionUiCtrl：目标节点缺少目标查询接口。")

	player_interactor.connect(&"active_interactable_changed", _on_active_interactable_changed)
	UiStateService.active_modal_changed.connect(_on_active_modal_changed)

	var active_interactable := player_interactor.call(&"get_active_interactable") as Area2D
	_on_active_interactable_changed(active_interactable)


# 根据玩家当前交互目标显示或清空普通提示。
# interactable：当前距离最近的可交互区域；离开全部范围时为 null。
func _on_active_interactable_changed(interactable: Area2D) -> void:
	if UiStateService.is_modal_open() or interactable == null:
		interaction_prompt.clear_prompt()
		return

	interaction_prompt.show_interactable(interactable)


func _on_active_modal_changed(
	_previous: UiStateService.ModalUi,
	current: UiStateService.ModalUi
) -> void:
	if current != UiStateService.ModalUi.NONE:
		interaction_prompt.clear_prompt()
		return

	var active_interactable := player_interactor.call(&"get_active_interactable") as Area2D
	_on_active_interactable_changed(active_interactable)