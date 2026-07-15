extends InteractionHandler
class_name RepairHandler

# 修复交互适配器：从上下文取得 FacilityRepairComp 和玩家背包，并转交修复事务。


# 无副作用检查当前修复请求是否可以执行。
# ctx：已经解析为 REPAIR 的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null:
		return SystemResult.failure("修复上下文不能为空。")

	var repair_comp := ctx.action_target as FacilityRepairComp
	if repair_comp == null:
		return SystemResult.failure("当前目标没有修复能力。")

	var player := ctx.actor as PlayerCtrl
	if player == null or not is_instance_valid(player.item_container):
		return SystemResult.failure("当前交互者缺少玩家背包。")

	return repair_comp.can_repair(player.item_container)


# 把正式修复请求交给 FacilityRepairComp 同步提交。
# ctx：已经解析为 REPAIR 的交互上下文。
func execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null:
		return SystemResult.failure("修复上下文不能为空。")

	var repair_comp := ctx.action_target as FacilityRepairComp
	if repair_comp == null:
		return SystemResult.failure("当前目标没有修复能力。")

	var player := ctx.actor as PlayerCtrl
	if player == null or not is_instance_valid(player.item_container):
		return SystemResult.failure("当前交互者缺少玩家背包。")

	return repair_comp.try_repair(player.item_container)
