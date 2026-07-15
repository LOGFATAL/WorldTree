extends InteractionHandler
class_name TravelHandler

# 旅行交互适配器：把 InteractionCtx 中的目标和交互者转交给 TravelComp。


# 无副作用检查当前旅行请求是否可以执行。
# ctx：已经解析为 TRAVEL 动作的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null:
		return SystemResult.failure("旅行上下文不能为空。")

	var travel_comp := ctx.action_target as TravelComp
	if travel_comp == null:
		return SystemResult.failure("当前目标没有旅行能力。")

	var actor := ctx.actor as Node2D
	if actor == null:
		return SystemResult.failure("当前交互者不能进行区域旅行。")

	return travel_comp.can_travel(actor)


# 把正式旅行请求交给 TravelComp；返回成功只表示异步事务已经开始。
# ctx：已经解析为 TRAVEL 动作的交互上下文。
func execute(ctx: InteractionCtx) -> SystemResult:
	var validation := can_execute(ctx)
	if not validation.succeeded:
		return validation

	var travel_comp := ctx.action_target as TravelComp
	var actor := ctx.actor as Node2D
	return travel_comp.request_travel(actor)