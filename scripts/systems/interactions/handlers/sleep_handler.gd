extends InteractionHandler
class_name SleepHandler

# 睡眠动作处理器：把睡眠交互转交给统一夜晚结算服务。


# 检查当前睡眠动作是否允许执行。
# _ctx：已经解析为 SLEEP 的交互上下文；当前无需读取。
func can_execute(_ctx: InteractionCtx) -> SystemResult:
	return SystemResult.success()


# 执行睡眠并开始夜晚结算。
# _ctx：已经解析为 SLEEP 的交互上下文；当前无需读取。
func execute(_ctx: InteractionCtx) -> SystemResult:
	return NightService.resolve_night()