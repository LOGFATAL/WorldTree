extends Node
class_name FacilityUiComp

# 当前设施的身份组件，用于查询名称和设施配置。
@export var facility_comp: FacilityComp = null

# 当前设施打开时需要加载到 DetailHost 的具体视图场景。
@export var detail_scene: PackedScene = null

# 具体视图需要绑定的运行时目标，例如 ProcessingComp 或 WorldTreeController。
@export var detail_target: Node = null


# 节点就绪时验证设施界面装配引用。
# 形参：无。
func _ready() -> void:
	assert(facility_comp != null, "FacilityUiComp：缺少 FacilityComp。")
	assert(detail_scene != null, "FacilityUiComp：缺少 detail_scene。")
	assert(detail_target != null, "FacilityUiComp：缺少 detail_target。")