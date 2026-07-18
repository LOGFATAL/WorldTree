extends InteractionHandler
class_name CollectHandler

# 采集动作适配器：读取资源点配置，并把请求转交给 PlayerCollectCtrl。
# 它不保存计时状态、不直接发放物品，也不处理连续采集。


# 无副作用检查当前玩家能否开始采集。
# ctx：已经解析为 COLLECT 的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null:
		return SystemResult.failure("采集上下文不能为空。")

	var player := ctx.actor as PlayerCtrl
	if player == null:
		return SystemResult.failure("当前交互者不是玩家。")
	if not is_instance_valid(player.collect_ctrl):
		return SystemResult.failure("玩家缺少采集控制器。")
	if not is_instance_valid(player.item_container):
		return SystemResult.failure("玩家缺少物品容器。")
	if ctx.object_kind != GlobalConfig.InteractObjectKind.RESOURCE_POINT:
		return SystemResult.failure("当前交互对象不是资源点。")
	var resource_point := ctx.action_target as ResourcePointComp
	if resource_point == null or ctx.source_comp != resource_point:
		return SystemResult.failure("当前目标没有资源采集能力。")

	var info := ConfigDb.resource_point.get_point(ctx.object_id)
	if info == null:
		return SystemResult.failure("找不到资源点采集配置。")

	return player.collect_ctrl.can_start(ctx, info)


# 把正式采集请求交给玩家的 PlayerCollectCtrl 启动。
# ctx：已经解析为 COLLECT 的交互上下文。
func execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null:
		return SystemResult.failure("采集上下文不能为空。")

	var player := ctx.actor as PlayerCtrl
	if player == null:
		return SystemResult.failure("当前交互者不是玩家。")
	if not is_instance_valid(player.collect_ctrl):
		return SystemResult.failure("玩家缺少采集控制器。")
	if not is_instance_valid(player.item_container):
		return SystemResult.failure("玩家缺少物品容器。")
	if ctx.object_kind != GlobalConfig.InteractObjectKind.RESOURCE_POINT:
		return SystemResult.failure("当前交互对象不是资源点。")
	var resource_point := ctx.action_target as ResourcePointComp
	if resource_point == null or ctx.source_comp != resource_point:
		return SystemResult.failure("当前目标没有资源采集能力。")

	var info := ConfigDb.resource_point.get_point(ctx.object_id)
	if info == null:
		return SystemResult.failure("找不到资源点采集配置。")

	return player.collect_ctrl.try_start(ctx, info)
