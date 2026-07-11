extends Node

# 通用加工组件单次加工与输出阻塞恢复的集成测试。

# 测试期间记录的加工状态变化。
var _state_changes: Array[int] = []

# 测试期间记录的已完成配方 ID。
var _completed_recipe_id: int = 0


# 场景就绪后验证加工组件的完整状态链路。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在加工测试开始前完成加载。"):
		return

	var facility := FacilityComp.new()
	facility.facility_id = 1001
	facility.level = 1
	facility.instance_id = &"test_water_filter_0001"

	var input_container := ItemContainerComp.new()
	input_container.setup_configured_slots(ConfigDb.facility.get_storage_slots(1001, 1, &"input"))
	var output_container := ItemContainerComp.new()
	output_container.setup_configured_slots(ConfigDb.facility.get_storage_slots(1001, 1, &"output"))

	var processing := ProcessingComp.new()
	processing.facility_comp = facility
	processing.input_container = input_container
	processing.output_container = output_container
	processing.state_changed.connect(_on_state_changed)
	processing.processing_completed.connect(_on_processing_completed)

	add_child(facility)
	add_child(input_container)
	add_child(output_container)
	add_child(processing)

	var missing_input := processing.try_start(1000)
	if not _expect(not missing_input.succeeded and missing_input.message == "加工原料不足。", "缺少原料时不能启动加工。"):
		return
	if not _expect(processing.state == ProcessingComp.State.IDLE, "启动失败后加工组件应保持空闲。"):
		return

	if not _expect(input_container.try_add_item(1000, 1), "测试输入仓应能加入一份污水。"):
		return
	if not _expect(output_container.try_add_item(1001, 49), "测试输出仓应能预先加入 49 份净水。"):
		return

	var started := processing.try_start(1000)
	if not _expect(started.succeeded, "原料和输出空间充足时应能启动加工。"):
		return
	if not _expect(input_container.get_amount(1000) == 0, "启动加工后应立即扣除输入原料。"):
		return
	if not _expect(processing.state == ProcessingComp.State.RUNNING and is_equal_approx(processing.remaining_time, 5.0), "加工启动后状态和剩余时间应正确。"):
		return
	if not _expect(not processing.try_start(1000).succeeded, "运行期间不能重复启动另一轮加工。"):
		return

	if not _expect(output_container.try_add_item(1001, 1), "加工期间应能模拟其他逻辑占满输出仓。"):
		return
	processing._process(5.0)
	if not _expect(processing.state == ProcessingComp.State.BLOCKED_OUTPUT, "完成时输出仓已满应进入输出阻塞状态。"):
		return
	if not _expect(_completed_recipe_id == 0, "产物尚未写入时不能发出完成信号。"):
		return

	if not _expect(output_container.try_remove_item(1001, 1), "应能腾出一份输出空间。"):
		return
	processing._process(0.0)
	if not _expect(processing.state == ProcessingComp.State.IDLE, "输出空间恢复后应完成加工并回到空闲状态。"):
		return
	if not _expect(output_container.get_amount(1001) == 50, "待产物应完整写入输出仓。"):
		return
	if not _expect(_completed_recipe_id == 1000, "完成信号应携带配方 1000。"):
		return
	if not _expect(_state_changes == [ProcessingComp.State.RUNNING, ProcessingComp.State.BLOCKED_OUTPUT, ProcessingComp.State.IDLE], "加工状态变化顺序应正确。"):
		return

	print("[WorldTreeTest] FLOW-04 processing component passed")
	get_tree().quit(0)


# 记录加工组件切换后的状态。
# previous_state：切换前状态，本测试只记录以验证信号参数完整。
# current_state：切换后的状态。
func _on_state_changed(previous_state: ProcessingComp.State, current_state: ProcessingComp.State) -> void:
	assert(previous_state != current_state, "加工状态变化信号不能包含相同状态。")
	_state_changes.append(current_state)


# 记录本次完成的配方 ID。
# recipe_id：完成加工的配方 ID。
func _on_processing_completed(recipe_id: int) -> void:
	_completed_recipe_id = recipe_id


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
