extends InteractionHandler
class_name SleepHandler

# 睡眠动作处理器：把正式床交互转交给 Main 唯一睡眠过渡控制器。

const FORMAL_BED_FACILITY_ID: int = 11001
const ACTIVE_SLEEP_REASON: int = 0

var _transition_ctrl: Node = null


# 绑定当前正式 Main 的唯一睡眠过渡控制器。
# ctrl：进入场景树的睡眠过渡控制器。
func bind_transition_ctrl(ctrl: Node) -> bool:
	if not is_instance_valid(ctrl):
		return false
	if is_instance_valid(_transition_ctrl) and _transition_ctrl != ctrl:
		return false
	_transition_ctrl = ctrl
	return true


# 注销离开场景树的睡眠过渡控制器。
# ctrl：准备离开的睡眠过渡控制器。
func unbind_transition_ctrl(ctrl: Node) -> void:
	if _transition_ctrl == ctrl:
		_transition_ctrl = null


# 检查当前睡眠动作是否允许执行。
# _ctx：已经解析为 SLEEP 的交互上下文；当前无需读取。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or ctx.object_id != FORMAL_BED_FACILITY_ID:
		return SystemResult.failure("睡眠请求不是来自绑定的正式床。")
	if not is_instance_valid(_transition_ctrl):
		return SystemResult.failure("当前游戏会话缺少睡眠过渡控制器。")
	return _transition_ctrl.call(&"can_request_sleep", ACTIVE_SLEEP_REASON) as SystemResult


# 执行睡眠并开始夜晚结算。
# _ctx：已经解析为 SLEEP 的交互上下文；当前无需读取。
func execute(ctx: InteractionCtx) -> SystemResult:
	var validation := can_execute(ctx)
	if not validation.succeeded:
		return validation
	return _transition_ctrl.call(&"request_sleep", ACTIVE_SLEEP_REASON) as SystemResult
