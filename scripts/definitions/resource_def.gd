extends Resource
class_name ResourceDef

# 资源定义：描述资源的稳定 ID、显示文本和 UI 可见性，不保存运行时数量。
# 资源稳定 ID；用于库存、消耗、产出、存档和数据表引用。
@export var resource_id: StringName = &"resource"

# 资源显示名；用于 HUD、提示文本和调试输出。
@export var display_name: String = "资源"

# 资源短描述；用于后续图鉴、工具提示或调试面板。
@export_multiline var description: String = ""

# 是否在 HUD 中显示；当前核心资源默认显示。
@export var show_in_hud: bool = true

# 默认数量；用于未来初始化或重置，当前资源银行仍显式从 0 开始。
@export var default_amount: int = 0
