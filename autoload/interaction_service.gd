extends Node

# 全局交互服务：解析 Luban 交互配置，并把同步请求交给对应 Handler。
# 它只报告交互请求是否被接受；异步玩法的最终结果由具体系统发送。

# 一次交互执行结束后发出，无论结果成功还是失败。
# ctx：本次交互上下文。
# result：动作执行结果。
signal interaction_request_finished(ctx: InteractionCtx, result: SystemResult)

# 当前交互服务持有的动作分发器。
var _dispatcher: InteractionDispatcher = InteractionDispatcher.new()

# 处理 COLLECT 动作的采集处理器。
var _collect_handler: CollectHandler = CollectHandler.new()

# 处理 OPEN 动作的设施界面处理器。
var _open_handler: OpenHandler = OpenHandler.new()

# 处理 SLEEP 动作的睡眠处理器。
var _sleep_handler: SleepHandler = SleepHandler.new()

# 处理 REPAIR 动作的设施修复处理器。
var _repair_handler: RepairHandler = RepairHandler.new()

# 处理 TRAVEL 动作的区域旅行处理器。
var _travel_handler: TravelHandler = TravelHandler.new()

# 处理 TALK 动作的公共交谈处理器。
var _talk_handler: TalkHandler = TalkHandler.new()


# 服务启动时注册正式交互处理器。
# 形参：无。
func _ready() -> void:
	register_handler(GlobalConfig.InteractAct.OPEN, _open_handler)
	register_handler(GlobalConfig.InteractAct.SLEEP, _sleep_handler)
	register_handler(GlobalConfig.InteractAct.COLLECT, _collect_handler)
	register_handler(GlobalConfig.InteractAct.REPAIR, _repair_handler)
	register_handler(GlobalConfig.InteractAct.TRAVEL, _travel_handler)
	register_handler(GlobalConfig.InteractAct.TALK, _talk_handler)


# 根据对象身份、交互位置和玩家指令解析最终动作。
# ctx：本次交互请求的完整上下文。
func resolve(ctx: InteractionCtx) -> GlobalConfig.InteractInfo:
	return _resolve(ctx, true)


# 对一次交互执行无副作用预检，供提示 UI 查询失败原因。
# ctx：需要预检的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if _resolve(ctx, false) == null:
		return SystemResult.failure("交互配置不可用。")
	return _dispatcher.can_execute(ctx)


# 解析并执行一次完整交互，并发布非空的立即失败反馈。
# ctx：本次交互请求的完整上下文。
func execute(ctx: InteractionCtx) -> SystemResult:
	var info := resolve(ctx)
	var result: SystemResult

	if info == null:
		result = SystemResult.failure("交互配置解析失败。")
	else:
		result = _dispatcher.dispatch(ctx)
		_log_result(ctx, result)

	if not result.succeeded and not result.message.is_empty() and ctx.actor is PlayerCtrl:
		FeedbackService.set_message(result.message)

	interaction_request_finished.emit(ctx, result)
	return result


# 注册指定交互动作的处理器。
# action：需要处理的 InteractAct 枚举值。
# handler：负责预检和执行该动作的处理器。
func register_handler(action: int, handler: InteractionHandler) -> bool:
	return _dispatcher.register_handler(action, handler)


# 注销指定交互动作的处理器。
# action：需要注销的 InteractAct 枚举值。
# handler：申请注销的处理器。
func unregister_handler(action: int, handler: InteractionHandler) -> bool:
	return _dispatcher.unregister_handler(action, handler)


# 为当前正式 Main 绑定唯一睡眠过渡控制器。
# ctrl：Main 持有的睡眠过渡控制器。
func register_sleep_transition(ctrl: Node) -> bool:
	return _sleep_handler.bind_transition_ctrl(ctrl)


# 注销正在离开场景树的睡眠过渡控制器。
# ctrl：准备离开的睡眠过渡控制器。
func unregister_sleep_transition(ctrl: Node) -> void:
	_sleep_handler.unbind_transition_ctrl(ctrl)


# 执行内部解析；预检模式不会发送信号或输出日志。
# ctx：本次交互请求的完整上下文。
# report：是否报告正式交互的解析过程和失败原因。
func _resolve(ctx: InteractionCtx, report: bool) -> GlobalConfig.InteractInfo:
	if ctx == null:
		if report:
			GameLog.error(GameLog.INTERACTION, "交互上下文不能为空。")
		return null

	if not ctx.is_valid_request():
		if report:
			_reject(ctx, "交互上下文缺少必要数据。")
		return null

	var info := ConfigDb.interaction.get_interact_info(ctx.object_id, ctx.slot, ctx.cmd)
	if info == null:
		if report:
			_reject(ctx, "找不到对象 %d、位置 %s、指令 %d 对应的交互配置。" % [ctx.object_id, ctx.slot, ctx.cmd])
		return null

	if info.action <= GlobalConfig.InteractAct.NONE:
		if report:
			_reject(ctx, "交互配置没有填写有效动作。")
		return null

	ctx.set_action(info.action)
	if report:
		var log_context := ctx.to_dict()
		log_context["prompt"] = info.prompt
		GameLog.debug(GameLog.INTERACTION, "交互配置解析成功。", log_context)
	return info


# 统一记录正式交互的最终执行结果。
# ctx：本次交互上下文。
# result：处理器返回的最终结果。
func _log_result(ctx: InteractionCtx, result: SystemResult) -> void:
	var log_context := ctx.to_dict()
	log_context["changes"] = result.changes
	if result.succeeded:
		GameLog.info(GameLog.INTERACTION, result.message, log_context)
	else:
		GameLog.warn(GameLog.INTERACTION, result.message, log_context)


# 统一处理交互解析失败。
# ctx：解析失败的交互上下文。
# reason：具体失败原因。
func _reject(ctx: InteractionCtx, reason: String) -> void:
	GameLog.warn(GameLog.INTERACTION, reason, ctx.to_dict())
