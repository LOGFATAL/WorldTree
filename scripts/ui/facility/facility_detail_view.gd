@abstract
class_name FacilityDetailView
extends Control

# 具体视图请求公共面板显示反馈文本时发出。
# message：需要显示的反馈内容。
signal feedback_requested(message: String)


# 打开面板时绑定具体运行时目标和玩家背包。
# detail_target：FacilityUiComp 提供的具体运行时对象。
# player_container：当前玩家的真实物品容器。
@abstract func setup(detail_target: Node, player_container: ItemContainerComp) -> void


# 关闭面板时断开信号并清理所有运行时引用。
# 形参：无。
@abstract func teardown() -> void


# 返回当前具体视图暴露给公共面板的容器绑定规则。
# 形参：无。
@abstract func get_container_bindings() -> Array[FacilityContainerBinding]