extends InteractionHandler
class_name OpenHandler

# 检查当前交互是否提供了可打开界面的运行时目标。
# ctx：已经解析为 OPEN 动作的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if not is_instance_valid(ctx.action_target):
		return SystemResult.failure("当前设施没有可打开的功能界面。")

	return SystemResult.success()


# 请求 UI 系统打开当前设施界面。
# ctx：已经解析为 OPEN 动作的交互上下文。
func execute(ctx: InteractionCtx) -> SystemResult:
	var validation := can_execute(ctx)
	if not validation.succeeded:
		return validation

	return UiStateService.open_facility_panel(ctx)
