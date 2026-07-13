extends Node

# 请求打开设施面板时发出。
# ctx：面板需要使用的完整交互上下文。
signal facility_panel_open_requested(ctx: InteractionCtx)

# 请求关闭当前设施面板时发出。
signal facility_panel_close_requested

# 当前设施面板绑定的运行时目标。
var active_context: InteractionCtx = null


# 请求 UI 层打开指定设施目标的面板。
# ctx：包含玩家、设施身份和运行时目标的交互上下文。
func open_facility_panel(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not is_instance_valid(ctx.actor) or not is_instance_valid(ctx.action_target):
		return SystemResult.failure("设施界面缺少有效上下文。")
	if active_context != null:
		return SystemResult.failure("当前已有设施界面打开。")

	active_context = ctx
	facility_panel_open_requested.emit(ctx)
	return SystemResult.success("打开设施界面。")


# 关闭当前设施面板并清理运行时目标。
# 形参：无。
func close_facility_panel() -> void:
	if active_context == null:
		return
	active_context = null
	facility_panel_close_requested.emit()


# 判断当前是否保存着已打开设施面板的上下文。
# 形参：无。
func is_facility_panel_open() -> bool:
	return active_context != null
