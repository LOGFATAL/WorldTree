extends RefCounted
class_name RecipeConfigRepo

# 配方配置查询仓库：隔离业务代码与 Luban 自动生成结构。

# Luban 生成的配方表。
var _table: GlobalConfig.CommonTbRecipe


# 创建配方配置查询仓库。
# table_value：Luban 生成的配方表。
func _init(table_value: GlobalConfig.CommonTbRecipe) -> void:
	assert(table_value != null, "RecipeConfigRepo：配方表不能为空。")
	_table = table_value


# 根据配方 ID 查询完整配方配置。
# recipe_id：需要查询的配方 ID。
func get_recipe(recipe_id: int) -> GlobalConfig.CommonRecipe:
	return _table.get_item(recipe_id)


# 返回全部配方稳定 ID，按升序排列。
# 形参：无。
func get_recipe_ids() -> Array[int]:
	var result: Array[int] = []
	for recipe: GlobalConfig.CommonRecipe in _table.get_data_list():
		result.append(recipe.id)
	result.sort()
	return result


# 返回能够产出指定物品的全部配方，按 recipe_id 降序排列。
# item_id：准备作为制作目标的有效物品 ID。
func get_recipes_producing(item_id: int) -> Array[GlobalConfig.CommonRecipe]:
	var result: Array[GlobalConfig.CommonRecipe] = []
	for recipe: GlobalConfig.CommonRecipe in _table.get_data_list():
		for output: GlobalConfig.ItemPair in recipe.outputs:
			if output.id == item_id and output.amount > 0:
				result.append(recipe)
				break
	result.sort_custom(func(left: GlobalConfig.CommonRecipe, right: GlobalConfig.CommonRecipe) -> bool:
		return left.id > right.id
	)
	return result


# 按 item_id 汇总并排序指定配方的单轮触媒需求；触媒数量不乘设施 batch_size。
# recipe_id：需要查询的配方 ID。
func get_cycle_catalysts(recipe_id: int) -> Array[ItemStack]:
	var recipe := get_recipe(recipe_id)
	if recipe == null:
		return []

	var amounts: Dictionary[int, int] = {}
	for catalyst: GlobalConfig.ItemPair in recipe.catalysts:
		amounts[catalyst.id] = amounts.get(catalyst.id, 0) + catalyst.amount

	var item_ids: Array[int] = []
	item_ids.assign(amounts.keys())
	item_ids.sort()
	var result: Array[ItemStack] = []
	for item_id: int in item_ids:
		result.append(ItemStack.new(item_id, amounts[item_id]))
	return result


# 验证全部配方的速度、物品引用和正数数量。
# item_repo：用于验证配方物品引用的物品仓库。
func validate_catalog(item_repo: ItemConfigRepo) -> SystemResult:
	if item_repo == null:
		return SystemResult.failure("配方校验缺少物品配置仓库。")

	for recipe: GlobalConfig.CommonRecipe in _table.get_data_list():
		if recipe.id <= 0 or recipe.speed <= 0.0:
			return SystemResult.failure("配方 %d 的 ID 或加工时间无效。" % recipe.id)
		for group: Array in [recipe.inputs, recipe.catalysts, recipe.outputs]:
			for pair: GlobalConfig.ItemPair in group:
				if pair.id <= 0 or pair.amount <= 0 or item_repo.get_item(pair.id) == null:
					return SystemResult.failure("配方 %d 包含无效物品或数量。" % recipe.id)
	return SystemResult.success("配方配置合同有效。")
