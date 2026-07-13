extends RefCounted
class_name FacilityContainerBinding

# 在具体 DetailView 中显示目标容器的视图。
var view: ItemContainerView = null

# 当前视图实际绑定的物品容器。
var container: ItemContainerComp = null

# 是否允许玩家从该容器拿取物品。
var allow_take: bool = false

# 是否允许玩家向该容器放入物品。
var allow_put: bool = false

# 是否作为 Ctrl 或 Shift+Ctrl 从玩家背包投入物品的目标。
var quick_deposit_target: bool = false


# 创建一条供公共设施面板使用的容器绑定规则。
# view_value：显示目标容器的 ItemContainerView。
# container_value：被显示和操作的真实物品容器。
# allow_take_value：是否允许玩家拿取。
# allow_put_value：是否允许玩家放入。
# quick_deposit_target_value：是否作为玩家快捷投入目标。
func _init(
	view_value: ItemContainerView,
	container_value: ItemContainerComp,
	allow_take_value: bool,
	allow_put_value: bool,
	quick_deposit_target_value: bool
) -> void:
	assert(view_value != null, "FacilityContainerBinding：缺少 ItemContainerView。")
	assert(container_value != null, "FacilityContainerBinding：缺少 ItemContainerComp。")

	view = view_value
	container = container_value
	allow_take = allow_take_value
	allow_put = allow_put_value
	quick_deposit_target = quick_deposit_target_value