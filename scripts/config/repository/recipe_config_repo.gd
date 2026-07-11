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