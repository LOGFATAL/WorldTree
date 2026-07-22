extends InteractionHandler
class_name OpenHandler

# 检查当前交互是否提供了可打开界面的运行时目标。
# ctx：已经解析为 OPEN 动作的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not ctx.action_target is OpenTargetComp:
		return SystemResult.failure("OPEN 动作目标没有实现 OpenTargetComp。")
	return (ctx.action_target as OpenTargetComp).can_open(ctx)


# 请求 UI 系统打开当前设施界面。
# ctx：已经解析为 OPEN 动作的交互上下文。
func execute(ctx: InteractionCtx) -> SystemResult:
	var validation := can_execute(ctx)
	if not validation.succeeded:
		return validation

	return (ctx.action_target as OpenTargetComp).request_open(ctx)
