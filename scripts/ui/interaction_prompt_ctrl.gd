extends Label
class_name InteractionPromptCtrl

# 交互提示 UI：接收当前交互目标，并把目标提示文本显示给玩家。

# 没有交互目标时显示的文本；当前阶段默认隐藏，因此这条主要供调试使用。
@export var empty_prompt_text := ""


# 初始化提示 UI，默认不显示，避免开局空提示占据画面。
# 形参：无。
func _ready() -> void:
	clear_prompt()


# 根据当前交互目标刷新提示文本。
# 形参 interactable：当前可交互目标；为 null 时隐藏提示。
func show_interactable(interactable: Area2D) -> void:
	if interactable == null:
		clear_prompt()
		return

	if interactable.has_method("get_prompt_text"):
		text = interactable.get_prompt_text()
	else:
		text = empty_prompt_text

	visible = text != ""


# 清空并隐藏提示文本。
# 形参：无。
func clear_prompt() -> void:
	text = empty_prompt_text
	visible = text != ""
