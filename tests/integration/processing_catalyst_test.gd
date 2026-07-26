extends Node

# 可选触媒容器、单轮消耗和多容器监听可见原子性专项测试。

const FACILITY_ID: int = 11000
const RECIPE_ID: int = 1000

var _fixture_index: int = 0
var _recipe: GlobalConfig.CommonRecipe = null
var _recipe_info: GlobalConfig.RecipeInfo = null
var _original_catalysts: Array[GlobalConfig.ItemPair] = []
var _original_batch_size: int = 1


# 临时扩展内存配置，验证触媒消费者而不修改用户 Excel/JSON。
# 形参：无。
func _ready() -> void:
	_recipe = ConfigDb.recipe.get_recipe(RECIPE_ID)
	_recipe_info = ConfigDb.facility.get_processing_recipe(FACILITY_ID, 1, RECIPE_ID)
	_original_catalysts.assign(_recipe.catalysts)
	_original_batch_size = _recipe_info.batch_size

	if not _test_duplicate_catalysts_are_aggregated():
		return
	if not _test_missing_container_fails_without_side_effects():
		return
	if not _test_atomic_start_and_next_cycle_shortage():
		return
	if not _test_batch_size_does_not_scale_catalyst():
		return

	_restore_config()
	print("[WorldTreeTest] processing catalyst passed")
	get_tree().quit(0)


# 验证重复触媒按 item_id 汇总并稳定排序。
# 形参：无。
func _test_duplicate_catalysts_are_aggregated() -> bool:
	var catalysts: Array[GlobalConfig.ItemPair] = [
		GlobalConfig.ItemPair.new({"id": 1001, "amount": 1}),
		GlobalConfig.ItemPair.new({"id": 1001, "amount": 2}),
	]
	_set_catalysts(catalysts)
	var aggregated := ConfigDb.recipe.get_cycle_catalysts(RECIPE_ID)
	var valid := aggregated.size() == 1 and aggregated[0].item_id == 1001 and aggregated[0].amount == 3
	return _expect(valid, "重复触媒必须汇总为单轮三份。")


# 验证真实触媒配方缺少容器时明确失败且不扣 input。
# 形参：无。
func _test_missing_container_fails_without_side_effects() -> bool:
	_set_catalysts([GlobalConfig.ItemPair.new({"id": 1001, "amount": 1})])
	var fixture := _make_fixture(false, false)
	var input := fixture.input as ItemContainerComp
	input.try_add_item(1000, 1)
	var processing := fixture.processing as ProcessingComp
	var result := processing.set_selected_recipe(RECIPE_ID)
	var valid := result.succeeded and input.get_amount(1000) == 1
	(fixture.root as Node).free()
	return _expect(valid, "缺少触媒容器必须失败且不能扣除 input。")


# 验证 input/catalyst 回调看到最终 RUNNING，并在下一轮触媒不足时停止。
# 形参：无。
func _test_atomic_start_and_next_cycle_shortage() -> bool:
	_set_catalysts([GlobalConfig.ItemPair.new({"id": 1001, "amount": 1})])
	_recipe_info.batch_size = 1
	var fixture := _make_fixture(true, true)
	var input := fixture.input as ItemContainerComp
	var catalyst := fixture.catalyst as ItemContainerComp
	var output := fixture.output as ItemContainerComp
	var processing := fixture.processing as ProcessingComp
	input.try_add_item(1000, 2)
	catalyst.try_add_item(1001, 1)
	var observed := {"callbacks": 0, "final_state": true, "reentry_blocked": true}
	var callback := func(_item_id: int, _previous: int, _current: int) -> void:
		observed["callbacks"] += 1
		observed["final_state"] = observed["final_state"] and processing.state == ProcessingComp.State.RUNNING
		observed["final_state"] = observed["final_state"] and input.get_amount(1000) == 1
		observed["final_state"] = observed["final_state"] and catalyst.get_amount(1001) == 0
		observed["reentry_blocked"] = observed["reentry_blocked"] and not processing.set_selected_recipe(RECIPE_ID).succeeded
		observed["reentry_blocked"] = observed["reentry_blocked"] and not processing.set_selected_recipe(0).succeeded
	input.item_amount_changed.connect(callback)
	catalyst.item_amount_changed.connect(callback)

	if not _expect(_select_and_check(processing, RECIPE_ID).succeeded, "input 和触媒充足时应该启动加工。"):
		return false
	if not _expect(observed == {"callbacks": 2, "final_state": true, "reentry_blocked": true}, "底层回调必须观察最终状态并拒绝重入。"):
		return false
	processing._process(processing.active_duration)
	processing._run_auto_check()
	var stopped := processing.state == ProcessingComp.State.IDLE
	stopped = stopped and processing.last_stop_reason == ProcessingComp.StopReason.CATALYST_SHORTAGE
	stopped = stopped and input.get_amount(1000) == 1 and output.get_amount(1001) == 1
	(fixture.root as Node).free()
	return _expect(stopped, "下一轮触媒不足应停止，不能预扣下一轮 input。")


# 验证 batch_size 只放大 input/output，不放大单轮触媒。
# 形参：无。
func _test_batch_size_does_not_scale_catalyst() -> bool:
	_set_catalysts([GlobalConfig.ItemPair.new({"id": 1001, "amount": 1})])
	_recipe_info.batch_size = 5
	var fixture := _make_fixture(true, true)
	var input := fixture.input as ItemContainerComp
	var catalyst := fixture.catalyst as ItemContainerComp
	var output := fixture.output as ItemContainerComp
	var processing := fixture.processing as ProcessingComp
	input.try_add_item(1000, 5)
	catalyst.try_add_item(1001, 1)
	if not _expect(_select_and_check(processing, RECIPE_ID).succeeded, "五倍批量应该能够启动。"):
		return false
	var consumed_once := input.get_amount(1000) == 0 and catalyst.get_amount(1001) == 0
	processing.set_selected_recipe(0)
	processing._process(processing.active_duration)
	var produced_scaled := output.get_amount(1001) == 5
	(fixture.root as Node).free()
	return _expect(consumed_once and produced_scaled, "batch_size=5 只能消耗一份触媒并产出五份结果。")


# 创建使用正式设施槽位配置的隔离加工夹具。
# with_catalyst：是否装配触媒容器；enter_tree：是否加入测试场景树。
func _make_fixture(with_catalyst: bool, enter_tree: bool) -> Dictionary:
	_fixture_index += 1
	var root := Node.new()
	var facility := FacilityComp.new()
	facility.facility_id = FACILITY_ID
	facility.level = 1
	facility.instance_id = StringName("processing_catalyst_test_%04d" % _fixture_index)
	var input := ItemContainerComp.new()
	input.setup_configured_slots(ConfigDb.facility.get_storage_slots(FACILITY_ID, 1, &"input"))
	var output := ItemContainerComp.new()
	output.setup_configured_slots(ConfigDb.facility.get_storage_slots(FACILITY_ID, 1, &"output"))
	var catalyst := ItemContainerComp.new() if with_catalyst else null
	if catalyst != null:
		catalyst.setup_default_slots(1)
	var processing := ProcessingComp.new()
	processing.facility_comp = facility
	processing.input_container = input
	processing.catalyst_container = catalyst
	processing.output_container = output
	root.add_child(facility)
	root.add_child(input)
	if catalyst != null:
		root.add_child(catalyst)
	root.add_child(output)
	root.add_child(processing)
	if enter_tree:
		add_child(root)
	return {"root": root, "input": input, "catalyst": catalyst, "output": output, "processing": processing}


# 替换当前内存配方的触媒列表。
# catalysts：测试所需触媒配置对象。
func _set_catalysts(catalysts: Array[GlobalConfig.ItemPair]) -> void:
	_recipe.catalysts.assign(catalysts)


# 恢复测试前的共享配置对象。
# 形参：无。
func _restore_config() -> void:
	if _recipe != null:
		_recipe.catalysts.assign(_original_catalysts)
	if _recipe_info != null:
		_recipe_info.batch_size = _original_batch_size


# 选择普通配方并立即执行一次测试专用自动检查。
# processing/recipe_id：测试加工组件和普通配方。
func _select_and_check(processing: ProcessingComp, recipe_id: int) -> SystemResult:
	var result := processing.set_selected_recipe(recipe_id)
	if result.succeeded:
		processing._run_auto_check()
	return result


# 验证测试条件，失败时恢复共享配置并结束测试。
# condition：必须满足的条件；message：失败说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	_restore_config()
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
