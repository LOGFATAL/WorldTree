extends Resource
class_name InteractionDef

# 交互定义：描述交互点的稳定 ID、显示文本和默认可用状态，不保存运行时状态。
# 交互稳定 ID；用于玩法分发、存档、调试和数据表引用。
@export var interaction_id: StringName = &"interaction"

# 交互点显示名；用于 UI 提示、编辑器检查和调试输出。
@export var display_name: String = "交互点"

# 玩家靠近时显示的提示文本。
@export_multiline var prompt_text: String = "按 E / Space 交互"

# 默认是否可被触发；具体运行时仍可由节点状态覆盖。
@export var enabled_by_default: bool = true