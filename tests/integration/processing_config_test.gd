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
	var input_valid := recipe.inputs.size() == 1 and recipe.inputs[0].id == 1000 and recipe.inputs[0].amount == 1
	if not _expect(input_valid, "配方 1000 的输入应为 1 份物品 1000。"):
		return
	var output_valid := recipe.outputs.size() == 1 and recipe.outputs[0].id == 1001 and recipe.outputs[0].amount == 1
	if not _expect(output_valid, "配方 1000 的输出应为 1 份物品 1001。"):
		return
	if not _expect(recipe.catalysts.is_empty(), "世界树净水配方 1000 不应消耗触媒。"):
		return
	if not _expect(ConfigDb.recipe.get_cycle_catalysts(1000).is_empty(), "空触媒配方应该生成空单轮计划。"):
		return

	var processing := ConfigDb.facility.get_processing_info(WorldTreeCtrl.WORLD_TREE_FACILITY_ID, 1)
	if not _expect(processing != null and processing.infos.size() == 1, "世界树一级应配置一个净水配方。"):
		return

	var recipe_info := ConfigDb.facility.get_processing_recipe(WorldTreeCtrl.WORLD_TREE_FACILITY_ID, 1, 1000)
	if not _expect(recipe_info != null, "世界树一级应支持配方 1000。"):
		return
	if not _expect(recipe_info.batch_size == 1 and is_equal_approx(recipe_info.speed_multi, 1.0), "净水器一级加工倍率应与配置一致。"):
		return
	if not _expect(ConfigDb.facility.get_processing_recipe(40000, 1, 1000) == null, "污水池不应拥有净水配方。"):
		return
	if not _expect(ConfigDb.facility.get_required_catalyst_ids(10000, 1).is_empty(), "世界树一级不应要求触媒容器。"):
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
