extends InteractionHandler
class_name CollectHandler

# 采集动作适配器：读取设施采集配置，并把请求转交给玩家的 CollectCtrl。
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

	var info := ConfigDb.facility.get_collection_info(ctx.facility_id, ctx.level)
	if info == null:
		return SystemResult.failure("找不到设施当前等级的采集配置。")

	return player.collect_ctrl.can_start(ctx, info)


# 把正式采集请求交给玩家的 CollectCtrl 启动。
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

	var info := ConfigDb.facility.get_collection_info(ctx.facility_id, ctx.level)
	if info == null:
		return SystemResult.failure("找不到设施当前等级的采集配置。")

	return player.collect_ctrl.try_start(ctx, info)