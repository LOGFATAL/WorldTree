extends InteractionHandler
class_name TalkHandler

# TALK 交互适配器：验证公共 TalkComp，并请求 UiStateService 打开唯一交谈模态。


# 无副作用检查 TALK 上下文、玩家和目标组件。
# ctx：已经解析为 TALK 的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null or not ctx.actor is PlayerCtrl:
		return SystemResult.failure("只有玩家可以开始交谈。")
	var talk_comp := ctx.action_target as TalkComp
	if not is_instance_valid(talk_comp):
		return SystemResult.failure("当前目标没有可用的交谈组件。")
	if UiStateService.is_modal_open():
		return SystemResult.failure("请先关闭当前界面。")
	return talk_comp.can_open(ctx.actor as PlayerCtrl)


# 请求 UI 状态服务打开当前 TALK 模态。
# ctx：已经解析为 TALK 的交互上下文。
func execute(ctx: InteractionCtx) -> SystemResult:
	var validation := can_execute(ctx)
	if not validation.succeeded:
		return validation
	return UiStateService.open_talk_panel(ctx)
