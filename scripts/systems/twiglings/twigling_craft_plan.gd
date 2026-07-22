extends RefCounted
class_name TwiglingCraftPlan

# 可重算纯数据制作计划；步骤按依赖先行、最终配方最后排列。

var final_recipe_id: int = 0
var target_item_id: int = 0
var target_amount: int = 0
var steps: Array[Dictionary] = []


# 根据小人知识和最终配方选择构建稳定依赖步骤。
# request/twigling/amount：制作意图、执行者和本订单有限目标量。
static func build(
	request: TwiglingCraftRequest, twigling: TwiglingCtrl, amount: int
) -> SystemResult:
	if not is_instance_valid(request) or not is_instance_valid(twigling) or amount <= 0:
		return SystemResult.failure("制作计划输入无效。")
	var final_recipe := _select_recipe(request.target_item_id, request, twigling, true)
	if final_recipe == null:
		return SystemResult.failure("小人没有掌握可用的最终配方。")
	var plan := TwiglingCraftPlan.new()
	plan.final_recipe_id = final_recipe.id
	plan.target_item_id = request.target_item_id
	plan.target_amount = amount
	var visiting: Dictionary[int, bool] = {}
	var build_result := _append_recipe_steps(
		plan.steps, final_recipe, request, twigling, request.target_item_id, amount, visiting
	)
	if not build_result.succeeded:
		return build_result
	return SystemResult.success("制作计划已经建立。", {"plan": plan})


# 递归追加当前配方缺少的可制作输入步骤，并检测依赖环。
static func _append_recipe_steps(
	steps: Array[Dictionary],
	recipe: GlobalConfig.CommonRecipe,
	request: TwiglingCraftRequest,
	twigling: TwiglingCtrl,
	target_item_id: int,
	target_amount: int,
	visiting: Dictionary[int, bool]
) -> SystemResult:
	if visiting.has(recipe.id):
		return SystemResult.failure("制作配方依赖存在循环。")
	visiting[recipe.id] = true
	var primary_output := _get_primary_output(recipe, target_item_id)
	if primary_output == null:
		visiting.erase(recipe.id)
		return SystemResult.failure("制作配方缺少有效产物。")
	var cycles := ceili(float(target_amount) / float(primary_output.amount))
	for input: GlobalConfig.ItemPair in recipe.inputs:
		var dependency := _select_recipe(input.id, request, twigling, false)
		if dependency == null:
			continue
		var dependency_result := _append_recipe_steps(
			steps, dependency, request, twigling, input.id, input.amount * cycles, visiting
		)
		if not dependency_result.succeeded:
			return dependency_result
	steps.append({"recipe_id": recipe.id, "target_item_id": primary_output.id, "target_amount": target_amount})
	visiting.erase(recipe.id)
	return SystemResult.success()


# 选择指定最终配方或当前小人已学的最高 recipe_id 合法配方。
static func _select_recipe(
	item_id: int, request: TwiglingCraftRequest, twigling: TwiglingCtrl, final_step: bool
) -> GlobalConfig.CommonRecipe:
	if final_step and request.final_recipe_mode == TwiglingCraftRequest.SelectorMode.SPECIFIC:
		return ConfigDb.recipe.get_recipe(request.final_recipe_id) \
			if twigling.has_learned_recipe(request.final_recipe_id) else null
	for recipe: GlobalConfig.CommonRecipe in ConfigDb.recipe.get_recipes_producing(item_id):
		if twigling.has_learned_recipe(recipe.id):
			return recipe
	return null


# 返回配方中目标产物，内部步骤无显式目标时使用第一项产物。
static func _get_primary_output(
	recipe: GlobalConfig.CommonRecipe, preferred_item_id: int
) -> GlobalConfig.ItemPair:
	for output: GlobalConfig.ItemPair in recipe.outputs:
		if output.id == preferred_item_id:
			return output
	return recipe.outputs[0] if not recipe.outputs.is_empty() else null
