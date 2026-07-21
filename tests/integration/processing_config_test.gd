extends Node

# 配方表与设施加工配置查询链路的集成测试。


# 场景就绪后验证配方和设施加工参数能够通过 ConfigDb 正确关联。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在测试开始前完成加载。"):
		return

	var recipe := ConfigDb.recipe.get_recipe(1000)
	if not _expect(recipe != null, "应能查询配方 1000。"):
		return
	if not _expect(recipe.inputs.size() == 1 and recipe.inputs[0].id == 1000 and recipe.inputs[0].amount == 1, "配方 1000 的输入应为 1 份物品 1000。"):
		return
	if not _expect(recipe.outputs.size() == 1 and recipe.outputs[0].id == 1001 and recipe.outputs[0].amount == 1, "配方 1000 的输出应为 1 份物品 1001。"):
		return

	var processing := ConfigDb.facility.get_processing_info(11000, 1)
	if not _expect(processing != null and processing.infos.size() == 1, "净水器一级应配置一个加工配方。"):
		return

	var recipe_info := ConfigDb.facility.get_processing_recipe(11000, 1, 1000)
	if not _expect(recipe_info != null, "净水器一级应支持配方 1000。"):
		return
	if not _expect(recipe_info.batch_size == 1 and is_equal_approx(recipe_info.speed_multi, 1.0), "净水器一级加工倍率应与配置一致。"):
		return
	if not _expect(ConfigDb.facility.get_processing_recipe(40000, 1, 1000) == null, "污水池不应拥有净水配方。"):
		return

	print("[WorldTreeTest] processing config query passed")
	get_tree().quit(0)


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
