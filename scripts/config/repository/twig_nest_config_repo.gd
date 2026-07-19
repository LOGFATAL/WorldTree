extends RefCounted
class_name TwigNestConfigRepo

# 嫩枝巢庭配置仓库：集中查询等级容量、可培育类型和按类型配置的培育成本。

# 巢庭等级配置表。
var _nest_table: GlobalConfig.TwiglingTbNest

# 嫩枝培育成本表。
var _breeding_table: GlobalConfig.TwiglingTbBreeding


# 创建巢庭配置仓库。
# nest_table：Luban 生成的巢庭等级表。
# breeding_table：Luban 生成的培育成本表。
func _init(nest_table: GlobalConfig.TwiglingTbNest, breeding_table: GlobalConfig.TwiglingTbBreeding) -> void:
	assert(nest_table != null, "TwigNestConfigRepo：巢庭配置表不能为空。")
	assert(breeding_table != null, "TwigNestConfigRepo：培育配置表不能为空。")
	_nest_table = nest_table
	_breeding_table = breeding_table


# 查询指定设施等级的巢庭配置。
# level：当前巢庭设施等级。
func get_nest_info(level: int) -> GlobalConfig.TwiglingNest:
	return _nest_table.get_item(level) if level > 0 else null


# 查询指定等级允许容纳的小人数量；无配置时返回零。
# level：当前巢庭设施等级。
func get_capacity(level: int) -> int:
	var info := get_nest_info(level)
	return info.capacity if info != null else 0


# 按配置顺序返回指定等级允许培育的嫩枝类型 ID。
# level：当前巢庭设施等级。
func get_twigling_type_ids(level: int) -> Array[int]:
	var info := get_nest_info(level)
	var result: Array[int] = []
	if info != null:
		result.assign(info.twigling_ids)
	return result


# 查询指定嫩枝类型的原始培育配置。
# type_id：稳定嫩枝类型 ID。
func get_breeding_info(type_id: int) -> GlobalConfig.TwiglingBreeding:
	return _breeding_table.get_item(type_id)


# 按 item_id 汇总并排序返回指定嫩枝类型的培育成本。
# type_id：稳定嫩枝类型 ID。
func get_cultivation_costs(type_id: int) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	var info := get_breeding_info(type_id)
	if info == null:
		return result
	var totals: Dictionary[int, int] = {}
	for cost: GlobalConfig.ItemPair in info.costs:
		if cost == null or cost.id <= 0 or cost.amount <= 0:
			return result
		totals[cost.id] = totals.get(cost.id, 0) + cost.amount
	var item_ids: Array[int] = []
	for item_id: int in totals:
		item_ids.append(item_id)
	item_ids.sort()
	for item_id: int in item_ids:
		result.append(ItemStack.new(item_id, totals[item_id]))
	return result


# 验证全部巢庭等级、嫩枝类型和培育成本配置。
# twigling_repo：用于验证配置中嫩枝类型存在性的正式仓库。
# item_repo：用于验证培育成本物品存在性的正式仓库。
func validate_catalog(twigling_repo: TwiglingConfigRepo, item_repo: ItemConfigRepo) -> SystemResult:
	if not is_instance_valid(twigling_repo) or not is_instance_valid(item_repo):
		return SystemResult.failure("巢庭配置验证缺少嫩枝或物品仓库。")
	var nest_infos := _nest_table.get_data_list()
	if nest_infos.is_empty():
		return SystemResult.failure("巢庭等级配置不能为空。")
	for nest_info: GlobalConfig.TwiglingNest in nest_infos:
		var nest_validation := _validate_nest_info(nest_info, twigling_repo)
		if not nest_validation.succeeded:
			return nest_validation
	var breeding_infos := _breeding_table.get_data_list()
	if breeding_infos.is_empty():
		return SystemResult.failure("嫩枝培育配置不能为空。")
	for breeding_info: GlobalConfig.TwiglingBreeding in breeding_infos:
		var breeding_validation := _validate_breeding_info(breeding_info, twigling_repo, item_repo)
		if not breeding_validation.succeeded:
			return breeding_validation
	for nest_info: GlobalConfig.TwiglingNest in nest_infos:
		for type_id: int in nest_info.twigling_ids:
			if get_breeding_info(type_id) == null:
				return SystemResult.failure("巢庭可培育类型缺少成本配置：%d。" % type_id)
	return SystemResult.success()


# 验证一条巢庭等级配置。
# info：准备验证的等级配置。
# twigling_repo：正式嫩枝类型仓库。
func _validate_nest_info(info: GlobalConfig.TwiglingNest, twigling_repo: TwiglingConfigRepo) -> SystemResult:
	if info == null or info.level <= 0 or info.capacity <= 0 or info.twigling_ids.is_empty():
		return SystemResult.failure("巢庭等级配置字段无效。")
	var seen_types: Dictionary[int, bool] = {}
	for type_id: int in info.twigling_ids:
		if seen_types.has(type_id) or twigling_repo.get_type(type_id) == null:
			return SystemResult.failure("巢庭等级包含重复或失效的嫩枝类型：%d。" % type_id)
		seen_types[type_id] = true
	return SystemResult.success()


# 验证一条嫩枝培育配置。
# info：准备验证的培育配置。
# twigling_repo：正式嫩枝类型仓库。
# item_repo：正式物品仓库。
func _validate_breeding_info(
	info: GlobalConfig.TwiglingBreeding,
	twigling_repo: TwiglingConfigRepo,
	item_repo: ItemConfigRepo
) -> SystemResult:
	if info == null or twigling_repo.get_type(info.id) == null or info.costs.is_empty():
		return SystemResult.failure("嫩枝培育配置身份或成本无效。")
	for cost: GlobalConfig.ItemPair in info.costs:
		if cost == null or cost.id <= 0 or cost.amount <= 0 or item_repo.get_item(cost.id) == null:
			return SystemResult.failure("嫩枝培育成本包含失效物品：%d。" % info.id)
	return SystemResult.success()
