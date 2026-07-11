extends InteractionHandler
class_name CollectHandler

# 采集动作处理器：读取设施采集配置，并原子地把全部产出加入玩家背包。

# 运行时物品堆类型；显式预加载以避免依赖编辑器的全局类缓存。
const ItemStackData = preload("res://scripts/systems/inventory/item_stack.gd")


# 检查采集产出能否完整放入玩家背包，不修改真实物品。
# ctx：已经解析为 COLLECT 的交互上下文。
func can_execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null:
		return SystemResult.failure("采集上下文不能为空。")

	var info := ConfigDb.facility.get_collection_info(ctx.facility_id, ctx.level)
	if info == null:
		return SystemResult.failure("找不到设施当前等级的采集配置。")

	var container := _get_item_container(ctx)
	if container == null:
		return SystemResult.failure("当前交互者没有物品容器。")

	var outputs := _make_output_stacks(info.outputs)
	if not container.can_add_items(outputs):
		return SystemResult.failure("背包已满。")

	return SystemResult.success()


# 正式执行采集，并一次性提交全部物品变化。
# ctx：已经解析为 COLLECT 的交互上下文。
func execute(ctx: InteractionCtx) -> SystemResult:
	if ctx == null:
		return SystemResult.failure("采集上下文不能为空。")

	var info := ConfigDb.facility.get_collection_info(ctx.facility_id, ctx.level)
	if info == null:
		return SystemResult.failure("找不到设施当前等级的采集配置。")

	var container := _get_item_container(ctx)
	if container == null:
		return SystemResult.failure("当前交互者没有物品容器。")

	var outputs := _make_output_stacks(info.outputs)
	if not container.try_add_items(outputs):
		return SystemResult.failure("背包已满。")

	var added_items: Dictionary[int, int] = {}
	var item_totals: Dictionary[int, int] = {}
	for output: ItemStackData in outputs:
		added_items[output.item_id] = added_items.get(output.item_id, 0) + output.amount
		item_totals[output.item_id] = container.get_amount(output.item_id)

	return SystemResult.success("采集完成。", {
		"facility_id": ctx.facility_id,
		"instance_id": String(ctx.instance_id),
		"items_added": added_items,
		"item_totals": item_totals,
		"time_cost": info.time_cost,
		"stamina_cost": info.stamina_cost,
	})


# 返回交互玩家拥有的物品容器。
# ctx：当前采集交互上下文。
func _get_item_container(ctx: InteractionCtx) -> ItemContainerComp:
	var player := ctx.actor as PlayerController
	return player.item_container if player != null else null


# 把 Luban 产出配置转换成运行时物品堆。
# outputs：Luban 生成的采集产出列表。
func _make_output_stacks(outputs: Array[GlobalConfig.ItemPair]) -> Array[ItemStackData]:
	var stacks: Array[ItemStackData] = []
	for output: GlobalConfig.ItemPair in outputs:
		stacks.append(ItemStackData.new(output.id, output.amount))
	return stacks
