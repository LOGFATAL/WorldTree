extends RefCounted
class_name InteractionDispatcher

# 新交互系统的动作分发器。
# 它使用 InteractAct 枚举值直接找到对应处理器。

# 动作与处理器的注册表。
# key 是 InteractAct 枚举值，value 是对应的 InteractionHandler。
var _handlers: Dictionary[int, InteractionHandler] = {}


# 注册指定动作的处理器。
# action：需要处理的 InteractAct 枚举值。
# handler：负责预检和执行该动作的处理器。
func register_handler(action: int, handler: InteractionHandler) -> bool:
	if action <= GlobalConfig.InteractAct.NONE:
		GameLog.error(GameLog.INTERACTION, "不能注册无效的交互动作。", {
			"action": action,
		})
		return false

	if handler == null:
		GameLog.error(GameLog.INTERACTION, "不能注册空的交互处理器。", {
			"action": action,
		})
		return false

	if _handlers.has(action):
		GameLog.error(GameLog.INTERACTION, "交互动作已经存在处理函数。", {
			"action": action,
		})
		return false

	_handlers[action] = handler
	return true


# 注销指定动作的处理器。
# action：需要注销的 InteractAct 枚举值。
# handler：申请注销的处理器，用于验证注册者身份。
func unregister_handler(action: int, handler: InteractionHandler) -> bool:
	if not _handlers.has(action):
		return false

	if _handlers[action] != handler:
		return false

	_handlers.erase(action)
	return true


# 判断指定动作是否已经注册处理器。
# action：需要查询的 InteractAct 枚举值。
func has_handler(action: int) -> bool:
	return _handlers.has(action)


# 对已经解析完成的交互执行无副作用预检。
# ctx：已经写入 act 的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	var validation := _validate_context(ctx)
	if not validation.succeeded:
		return validation

	if not _handlers.has(ctx.act):
		return SystemResult.failure("没有处理器支持该交互动作。")

	return _handlers[ctx.act].can_execute(ctx)


# 把已经解析完成的交互上下文交给对应处理器正式执行。
# ctx：已经写入 act 的交互上下文。
func dispatch(ctx: InteractionCtx) -> SystemResult:
	var validation := _validate_context(ctx)
	if not validation.succeeded:
		return validation

	if not _handlers.has(ctx.act):
		return SystemResult.failure("没有处理器支持该交互动作。")

	return _handlers[ctx.act].execute(ctx)


# 验证 Dispatcher 处理请求所需的通用上下文状态。
# ctx：需要验证的交互上下文。
func _validate_context(ctx: InteractionCtx) -> SystemResult:
	if ctx == null:
		return SystemResult.failure("交互上下文不能为空。")
	if not ctx.is_resolved():
		return SystemResult.failure("交互上下文尚未解析出动作。")
	return SystemResult.success()
