extends Node

# 通用加工组件自动加工、输出等待、输出阻塞和存档的集成测试。

# 正式净水器和污水净化配方 ID。
const FACILITY_ID: int = 11000
const RECIPE_ID: int = 1000

# 为测试设施生成唯一实例 ID 的自增序号。
var _fixture_index: int = 0


# 场景就绪后依次验证 WT-018 的完整状态矩阵。
# 形参：无。
func _ready() -> void:
	if not _expect(ConfigDb.is_loaded(), "ConfigDb 应在加工测试开始前完成加载。"):
		return
	if not _test_selected_recipe_contract():
		return
	if not _test_first_start_guards():
		return
	if not _test_multiple_cycles_and_input_shortage():
		return
	if not _test_sleep_time_skip_multiple_cycles():
		return
	if not _test_waiting_output_stop_and_resume():
		return
	if not _test_running_delayed_stop():
		return
	if not _test_blocked_output_delayed_stop():
		return
	if not await _test_idle_signal_reentrant_restart():
		return
	if not await _test_craft_takeover_priority():
		return
	if not _test_save_round_trip_states():
		return
	if not _test_recipe_unavailable_after_current_cycle():
		return

	print("[WorldTreeTest] FLOW-04 continuous processing passed")
	get_tree().quit(0)


# 验证普通配方选择只在安全状态更新，并完整进入加工存档。
# 形参：无。
func _test_selected_recipe_contract() -> bool:
	var fixture := _make_fixture()
	var input := fixture["input"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	if not _expect(processing.get_selected_recipe_id() == 0, "新加工实例不应预设配方选择。"):
		return false
	if not _expect(not processing.set_selected_recipe(999999).succeeded, "无效配方不能成为普通选择。"):
		return false
	if not _expect(processing.set_selected_recipe(RECIPE_ID).succeeded, "空闲设施应该接受有效普通配方。"):
		return false
	if not _expect(input.try_add_items(_build_cycle_items(false)), "首选配方测试应该能够加入一轮原料。"):
		return false
	if not _expect(_select_and_check(processing, RECIPE_ID).succeeded, "普通配方选择应该能够启动加工。"):
		return false
	if not _expect(not processing.set_selected_recipe(RECIPE_ID).succeeded, "运行中不能修改普通配方。"):
		return false
	processing.set_selected_recipe(0)
	processing._process(processing.active_duration)
	var saved := processing.get_save_data()
	var result := processing.get_selected_recipe_id() == 0 and saved == {"state": "IDLE", "selected_recipe_id": 0}
	(fixture["root"] as Node).free()
	return _expect(result, "普通配方选择应在加工停止后保存为无。")


# 验证首次启动必须同时具备输入和输出空间，失败时没有副作用。
# 形参：无。
func _test_first_start_guards() -> bool:
	var fixture := _make_fixture()
	var input := fixture["input"] as ItemContainerComp
	var output := fixture["output"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	var inputs := _build_cycle_items(false)
	var outputs := _build_cycle_items(true)

	if not _expect(processing.set_selected_recipe(RECIPE_ID).succeeded, "缺少原料时仍应能够保存普通选择。"):
		return false
	processing._run_auto_check()
	if not _expect(processing.state == ProcessingComp.State.IDLE, "缺少原料时不能启动加工。"):
		return false
	if not _expect(input.try_add_items(inputs), "首次启动测试应该能够加入一轮原料。"):
		return false
	if not _expect(_fill_output(output, outputs), "首次启动测试应该能够填满输出仓。"):
		return false

	var input_snapshot := input.get_all_item_amounts()
	var output_snapshot := output.get_all_item_amounts()
	processing._run_auto_check()
	if not _expect(processing.state == ProcessingComp.State.WAITING_OUTPUT, "输出仓已满时应该进入等待状态。"):
		return false
	if not _expect(input.get_all_item_amounts() == input_snapshot, "首次输出预检失败不能扣除原料。"):
		return false
	if not _expect(output.get_all_item_amounts() == output_snapshot, "首次输出预检失败不能修改输出仓。"):
		return false

	(fixture["root"] as Node).free()
	return true


# 验证连续加工三轮，并在下一轮原料不足时记录正式停机原因。
# 形参：无。
func _test_multiple_cycles_and_input_shortage() -> bool:
	var fixture := _make_fixture()
	var input := fixture["input"] as ItemContainerComp
	var output := fixture["output"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	var observed := {"cycles": 0, "stops": 0}
	processing.cycle_completed.connect(func(_recipe_id: int) -> void: observed["cycles"] += 1)
	processing.processing_stopped.connect(
		func(_recipe_id: int, _reason: ProcessingComp.StopReason) -> void: observed["stops"] += 1
	)

	if not _expect(input.try_add_items(_multiply_items(_build_cycle_items(false), 3)), "应该能够加入三轮原料。"):
		return false
	if not _expect(_select_and_check(processing, RECIPE_ID).succeeded, "原料和输出空间充足时应该启动自动加工。"):
		return false

	for _cycle: int in range(3):
		processing._process(processing.active_duration)
		processing._run_auto_check()

	if not _expect(observed["cycles"] == 3 and observed["stops"] == 1, "连续加工应该完整提交三轮后停机。"):
		return false
	if not _expect(processing.state == ProcessingComp.State.IDLE, "原料耗尽后应该回到空闲状态。"):
		return false
	if not _expect(processing.last_stop_reason == ProcessingComp.StopReason.INPUT_SHORTAGE, "原料耗尽应该记录停机原因。"):
		return false
	if not _expect(input.get_total_amount() == 0, "三轮加工结束后输入原料应该刚好耗尽。"):
		return false
	if not _expect(_contains_items(output, _multiply_items(_build_cycle_items(true), 3)), "输出仓应该包含三轮完整产物。"):
		return false

	(fixture["root"] as Node).free()
	return true


# 验证睡眠时间跳跃复用普通状态机完成多轮，并在 output 阻塞时停止。
# 形参：无。
func _test_sleep_time_skip_multiple_cycles() -> bool:
	var fixture := _make_fixture()
	var input := fixture["input"] as ItemContainerComp
	var output := fixture["output"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	if not _expect(input.try_add_items(_multiply_items(_build_cycle_items(false), 3)), "补算测试无法加入三轮原料。"):
		return false
	if not _expect(_select_and_check(processing, RECIPE_ID).succeeded, "补算测试无法启动自动加工。"):
		return false
	var skip_result := processing.apply_time_skip(processing.active_duration * 3.0 + 1.0)
	if not _expect(skip_result.succeeded and int(skip_result.changes["completed_cycles"]) == 3, "睡眠补算应完成三轮。"):
		return false
	if not _expect(input.get_total_amount() == 0, "睡眠补算三轮后应该刚好耗尽输入。"):
		return false
	if not _expect(_contains_items(output, _multiply_items(_build_cycle_items(true), 3)), "睡眠补算产物错误。"):
		return false
	(fixture["root"] as Node).free()

	fixture = _make_fixture()
	input = fixture["input"] as ItemContainerComp
	output = fixture["output"] as ItemContainerComp
	processing = fixture["processing"] as ProcessingComp
	var cycle_inputs := _build_cycle_items(false)
	var cycle_outputs := _build_cycle_items(true)
	if not _expect(input.try_add_items(_multiply_items(cycle_inputs, 2)), "阻塞补算测试无法加入原料。"):
		return false
	if not _expect(_select_and_check(processing, RECIPE_ID).succeeded, "阻塞补算测试无法启动。"):
		return false
	if not _expect(_fill_output(output, cycle_outputs), "阻塞补算测试无法填满 output。"):
		return false
	var input_after_start := input.get_total_amount()
	skip_result = processing.apply_time_skip(processing.active_duration + 60.0)
	if not _expect(skip_result.succeeded and processing.state == ProcessingComp.State.BLOCKED_OUTPUT, "补算应停在输出阻塞。"):
		return false
	if not _expect(input.get_total_amount() == input_after_start, "输出阻塞后不能扣除下一轮输入。"):
		return false
	(fixture["root"] as Node).free()
	return true


# 验证 WAITING_OUTPUT 不提前扣料，既可以立即停止，也可以在腾出空间后恢复。
# 形参：无。
func _test_waiting_output_stop_and_resume() -> bool:
	var stopped_fixture := _make_fixture()
	var stopped_input := stopped_fixture["input"] as ItemContainerComp
	var stopped_output := stopped_fixture["output"] as ItemContainerComp
	var stopped_processing := stopped_fixture["processing"] as ProcessingComp
	var inputs := _build_cycle_items(false)
	var outputs := _build_cycle_items(true)
	var stopped_observed := {"stops": 0}
	stopped_processing.processing_stopped.connect(
		func(_recipe_id: int, _reason: ProcessingComp.StopReason) -> void: stopped_observed["stops"] += 1
	)

	if not _expect(stopped_input.try_add_items(_multiply_items(inputs, 2)), "等待输出测试应该加入两轮原料。"):
		return false
	if not _expect(_fill_output_leaving_one_cycle(stopped_output, outputs), "应该只为当前轮保留输出空间。"):
		return false
	if not _expect(_select_and_check(stopped_processing, RECIPE_ID).succeeded, "等待输出测试应该成功启动。"):
		return false
	stopped_processing._process(stopped_processing.active_duration)
	stopped_processing._run_auto_check()
	if not _expect(stopped_processing.state == ProcessingComp.State.WAITING_OUTPUT, "下一轮空间不足应进入 WAITING_OUTPUT。"):
		return false
	if not _expect(_contains_items(stopped_input, inputs), "WAITING_OUTPUT 不能提前扣除下一轮原料。"):
		return false
	if not _expect(stopped_processing.set_selected_recipe(0).succeeded, "等待输出时应该允许选择无。"):
		return false
	if not _expect(stopped_processing.state == ProcessingComp.State.IDLE, "等待输出停止后应该回到空闲状态。"):
		return false
	if not _expect(stopped_observed["stops"] == 1, "重复停止请求不能重复发送 processing_stopped。"):
		return false
	(stopped_fixture["root"] as Node).free()

	var resumed_fixture := _make_fixture()
	var resumed_input := resumed_fixture["input"] as ItemContainerComp
	var resumed_output := resumed_fixture["output"] as ItemContainerComp
	var resumed_processing := resumed_fixture["processing"] as ProcessingComp
	if not _expect(resumed_input.try_add_items(_multiply_items(inputs, 2)), "恢复测试应该加入两轮原料。"):
		return false
	if not _expect(_fill_output_leaving_one_cycle(resumed_output, outputs), "恢复测试应该只保留一轮输出空间。"):
		return false
	_select_and_check(resumed_processing, RECIPE_ID)
	resumed_processing._process(resumed_processing.active_duration)
	if not _expect(resumed_output.try_remove_items(outputs), "恢复测试应该能够腾出一轮输出空间。"):
		return false
	resumed_processing._process(0.0)
	resumed_processing._run_auto_check()
	if not _expect(resumed_processing.state == ProcessingComp.State.RUNNING, "输出空间恢复后应该启动下一轮。"):
		return false
	if not _expect(resumed_input.get_total_amount() == 0, "恢复下一轮时应该同步扣除本轮原料。"):
		return false
	resumed_processing.set_selected_recipe(0)
	resumed_processing._process(resumed_processing.active_duration)
	(resumed_fixture["root"] as Node).free()
	return true


# 验证 RUNNING 中重复停止请求幂等，并在当前轮完成后停止且不扣下一轮原料。
# 形参：无。
func _test_running_delayed_stop() -> bool:
	var fixture := _make_fixture()
	var input := fixture["input"] as ItemContainerComp
	var output := fixture["output"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	var inputs := _build_cycle_items(false)
	var observed := {"stops": 0}
	processing.processing_stopped.connect(
		func(_recipe_id: int, _reason: ProcessingComp.StopReason) -> void: observed["stops"] += 1
	)

	input.try_add_items(_multiply_items(inputs, 2))
	_select_and_check(processing, RECIPE_ID)
	processing.set_selected_recipe(0)
	if not _expect(processing.is_stopping() and observed["stops"] == 0, "选择无应该等待当前轮安全结束。"):
		return false
	processing._process(processing.active_duration)
	if not _expect(processing.state == ProcessingComp.State.IDLE and observed["stops"] == 1, "当前轮完成后应该正式停止一次。"):
		return false
	if not _expect(processing.last_stop_reason == ProcessingComp.StopReason.MANUAL, "延迟停止应该记录手动原因。"):
		return false
	if not _expect(_contains_items(input, inputs), "手动停止不能提前扣除下一轮原料。"):
		return false
	if not _expect(_contains_items(output, _build_cycle_items(true)), "手动停止前的当前轮必须完整产出。"):
		return false

	(fixture["root"] as Node).free()
	return true


# 验证已完成轮次输出受阻时保留产物，手动停止要等产物写入后生效。
# 形参：无。
func _test_blocked_output_delayed_stop() -> bool:
	var fixture := _make_fixture()
	var input := fixture["input"] as ItemContainerComp
	var output := fixture["output"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	var inputs := _build_cycle_items(false)
	var outputs := _build_cycle_items(true)
	var observed := {"cycles": 0}
	processing.cycle_completed.connect(func(_recipe_id: int) -> void: observed["cycles"] += 1)

	input.try_add_items(inputs)
	if not _expect(_fill_output_leaving_one_cycle(output, outputs), "阻塞测试应该只保留一轮输出空间。"):
		return false
	_select_and_check(processing, RECIPE_ID)
	if not _expect(output.try_add_items(outputs), "当前轮运行期间应该能够被其他逻辑占满输出仓。"):
		return false
	processing._process(processing.active_duration)
	if not _expect(processing.state == ProcessingComp.State.BLOCKED_OUTPUT, "当前轮产物无法写入时应进入 BLOCKED_OUTPUT。"):
		return false
	if not _expect(observed["cycles"] == 0, "待产物尚未写入时不能发出 cycle_completed。"):
		return false
	processing.set_selected_recipe(0)
	if not _expect(processing.is_stopping(), "输出阻塞期间选择无应该等待产物提交。"):
		return false
	if not _expect(output.try_remove_items(outputs), "阻塞测试应该能够腾出一轮产物空间。"):
		return false
	processing._process(0.0)
	processing._run_auto_check()
	if not _expect(processing.state == ProcessingComp.State.IDLE and observed["cycles"] == 1, "产物写入后应该完成当前轮并停止。"):
		return false
	if not _expect(processing.last_stop_reason == ProcessingComp.StopReason.MANUAL, "阻塞恢复后应该按手动请求停止。"):
		return false

	(fixture["root"] as Node).free()
	return true


# 验证 state_changed(IDLE) 回调立即重启时，旧停机调用栈不会关闭新一轮逐帧处理。
# 形参：无。
func _test_idle_signal_reentrant_restart() -> bool:
	var fixture := _make_fixture()
	var input := fixture["input"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	var inputs := _build_cycle_items(false)
	var observed := {"attempted": false, "restarted": false}

	processing.state_changed.connect(func(_previous: ProcessingComp.State, current: ProcessingComp.State) -> void:
		if current != ProcessingComp.State.IDLE or observed["attempted"]:
			return
		observed["attempted"] = true
		var restored := input.try_add_items(inputs)
		observed["restarted"] = restored
	)

	if not _expect(input.try_add_items(inputs), "重入测试应该能够加入第一轮原料。"):
		return false
	if not _expect(_select_and_check(processing, RECIPE_ID).succeeded, "重入测试应该能够启动第一轮加工。"):
		return false
	processing._process(processing.active_duration)

	if not _expect(observed["attempted"] and observed["restarted"], "IDLE 回调应该成功补料并立即重启。"):
		return false
	await get_tree().process_frame
	var remained_running := processing.state == ProcessingComp.State.RUNNING
	if not _expect(remained_running, "回调重启后必须保持 RUNNING 和逐帧处理。"):
		return false

	var remaining_before := processing.remaining_time
	await get_tree().create_timer(0.05).timeout
	if not _expect(processing.remaining_time < remaining_before, "回调重启后的加工时间必须继续下降。"):
		return false

	(fixture["root"] as Node).free()
	return true


# 验证自动轮安全结束后，已排队制作接管先于普通下一轮。
# 形参：无。
func _test_craft_takeover_priority() -> bool:
	var fixture := _make_fixture()
	var input := fixture["input"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	var observed := {"queued": false, "acquired": false}
	processing.state_changed.connect(func(_previous: ProcessingComp.State, current: ProcessingComp.State) -> void:
		if current != ProcessingComp.State.IDLE or observed["queued"]:
			return
		observed["queued"] = true
		_acquire_craft_at_boundary.call_deferred(processing, observed)
	)
	if not _expect(input.try_add_items(_multiply_items(_build_cycle_items(false), 2)), "接管测试应该准备两轮原料。"):
		return false
	if not _expect(_select_and_check(processing, RECIPE_ID).succeeded, "接管测试应该启动普通自动轮。"):
		return false
	await get_tree().process_frame
	processing._process(processing.active_duration)
	await get_tree().process_frame
	var craft_controls := processing.get_control_owner_kind() == ProcessingComp.ControlOwnerKind.CRAFT_BATCH
	var selection_preserved := processing.get_selected_recipe_id() == RECIPE_ID
	var result: bool = bool(observed["acquired"]) and craft_controls and selection_preserved
	(fixture["root"] as Node).free()
	return _expect(result, "等待中的制作接管必须优先于普通自动下一轮，且不能覆盖普通选择。")


# 在状态安全边界模拟任务调度器取得制作控制权。
# processing/observed：测试加工组件和可观察结果。
func _acquire_craft_at_boundary(processing: ProcessingComp, observed: Dictionary) -> void:
	var result := processing.try_acquire_craft_batch(RECIPE_ID, &"craft_priority_order", 1)
	observed["acquired"] = result.succeeded


# 验证 IDLE、WAITING、RUNNING、BLOCKED_OUTPUT 的静默存档往返和非法数据拒绝。
# 形参：无。
func _test_save_round_trip_states() -> bool:
	var pending_outputs: Array[Dictionary] = []
	for output: ItemStack in _build_cycle_items(true):
		pending_outputs.append({"item_id": output.item_id, "amount": output.amount})
	var cases: Array[Dictionary] = [
		{"state": "IDLE", "selected_recipe_id": RECIPE_ID},
		{"state": "WAITING_OUTPUT", "selected_recipe_id": RECIPE_ID, "active_recipe_id": RECIPE_ID},
		{
			"state": "RUNNING",
			"selected_recipe_id": RECIPE_ID,
			"active_recipe_id": RECIPE_ID,
			"active_duration": 5.0,
			"remaining_time": 2.5,
			"pending_outputs": pending_outputs,
		},
		{
			"state": "BLOCKED_OUTPUT",
			"selected_recipe_id": RECIPE_ID,
			"active_recipe_id": RECIPE_ID,
			"active_duration": 5.0,
			"remaining_time": 0.0,
			"pending_outputs": pending_outputs,
		},
	]
	var auto_control := {
		"control_owner_kind": ProcessingComp.ControlOwnerKind.AUTO,
		"control_owner_id": "",
		"cycle_limit": 0,
		"cycles_completed": 0,
		"craft_stop_requested": false,
	}
	for index: int in range(1, cases.size()):
		cases[index].merge(auto_control)

	for save_data: Dictionary in cases:
		var fixture := _make_fixture()
		var input := fixture["input"] as ItemContainerComp
		var processing := fixture["processing"] as ProcessingComp
		var input_items := _build_cycle_items(false)
		input.try_add_items(input_items)
		var input_before := input.get_slot_save_data()
		var observed := {"state": 0, "cycle": 0, "stopped": 0}
		processing.state_changed.connect(func(_previous: ProcessingComp.State, _current: ProcessingComp.State) -> void:
			observed["state"] += 1
		)
		processing.cycle_completed.connect(func(_recipe_id: int) -> void: observed["cycle"] += 1)
		processing.processing_stopped.connect(
			func(_recipe_id: int, _reason: ProcessingComp.StopReason) -> void: observed["stopped"] += 1
		)

		if not _expect(processing.can_load_save_data(save_data).succeeded, "四种正式加工状态都应通过预检。"):
			return false
		if not _expect(processing.load_save_data(save_data).succeeded, "四种正式加工状态都应完成静默恢复。"):
			return false
		if not _expect(processing.get_save_data() == save_data, "加工状态恢复后重新导出必须等价。"):
			return false
		if not _expect(input.get_slot_save_data() == input_before, "恢复加工状态不能重复扣除输入。"):
			return false
		if not _expect(observed == {"state": 0, "cycle": 0, "stopped": 0}, "静默恢复不能发送普通加工信号。"):
			return false
		(fixture["root"] as Node).free()

	var invalid_fixture := _make_fixture()
	var invalid_processing := invalid_fixture["processing"] as ProcessingComp
	var invalid_running := cases[2].duplicate(true)
	invalid_running["pending_outputs"] = []
	var invalid_result := invalid_processing.can_load_save_data(invalid_running)
	(invalid_fixture["root"] as Node).free()
	return _expect(not invalid_result.succeeded, "RUNNING 缺少 pending outputs 必须被拒绝。")


# 验证当前轮使用启动快照，下一轮重新读取等级配置并在不可用时停止。
# 形参：无。
func _test_recipe_unavailable_after_current_cycle() -> bool:
	var fixture := _make_fixture()
	var facility := fixture["facility"] as FacilityComp
	var input := fixture["input"] as ItemContainerComp
	var output := fixture["output"] as ItemContainerComp
	var processing := fixture["processing"] as ProcessingComp
	var inputs := _build_cycle_items(false)

	input.try_add_items(_multiply_items(inputs, 2))
	_select_and_check(processing, RECIPE_ID)
	facility.set_level(999)
	processing._process(processing.active_duration)
	processing._run_auto_check()
	if not _expect(processing.state == ProcessingComp.State.IDLE, "下一轮配方不可用时应该停止加工。"):
		return false
	if not _expect(processing.last_stop_reason == ProcessingComp.StopReason.RECIPE_UNAVAILABLE, "应该记录配方不可用原因。"):
		return false
	if not _expect(_contains_items(input, inputs), "配置变化不能影响已经扣料的当前轮，也不能扣除下一轮。"):
		return false
	if not _expect(_contains_items(output, _build_cycle_items(true)), "启动快照对应的当前轮仍应完整产出。"):
		return false

	(fixture["root"] as Node).free()
	return true


# 创建一组使用正式配置但彼此隔离的加工组件。
# 形参：无。
func _make_fixture() -> Dictionary:
	_fixture_index += 1
	var root := Node.new()
	root.name = "ProcessingFixture%d" % _fixture_index

	var facility := FacilityComp.new()
	facility.facility_id = FACILITY_ID
	facility.level = 1
	facility.instance_id = StringName("test_processing_%04d" % _fixture_index)
	var input := ItemContainerComp.new()
	input.setup_configured_slots(ConfigDb.facility.get_storage_slots(FACILITY_ID, 1, &"input"))
	var output := ItemContainerComp.new()
	output.setup_configured_slots(ConfigDb.facility.get_storage_slots(FACILITY_ID, 1, &"output"))
	var processing := ProcessingComp.new()
	processing.facility_comp = facility
	processing.input_container = input
	processing.output_container = output

	root.add_child(facility)
	root.add_child(input)
	root.add_child(output)
	root.add_child(processing)
	add_child(root)
	return {"root": root, "facility": facility, "input": input, "output": output, "processing": processing}


# 按正式配方和设施批量倍率构建一轮输入或输出物品。
# outputs：true 构建产物，false 构建原料。
func _build_cycle_items(outputs: bool) -> Array[ItemStack]:
	var recipe := ConfigDb.recipe.get_recipe(RECIPE_ID)
	var recipe_info := ConfigDb.facility.get_processing_recipe(FACILITY_ID, 1, RECIPE_ID)
	assert(recipe != null and recipe_info != null, "ProcessingCompTest：正式加工配置缺失。")
	var pairs: Array[GlobalConfig.ItemPair] = recipe.outputs if outputs else recipe.inputs
	var result: Array[ItemStack] = []
	for pair: GlobalConfig.ItemPair in pairs:
		result.append(ItemStack.new(pair.id, pair.amount * recipe_info.batch_size))
	return result


# 把一组物品数量乘以指定轮数。
# items：单轮物品快照。
# multiplier：需要合并的轮数。
func _multiply_items(items: Array[ItemStack], multiplier: int) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for item: ItemStack in items:
		result.append(ItemStack.new(item.item_id, item.amount * multiplier))
	return result


# 连续写入单轮产物，直到输出仓无法再容纳一轮。
# output：准备填满的输出容器。
# outputs：一轮产物快照。
func _fill_output(output: ItemContainerComp, outputs: Array[ItemStack]) -> bool:
	while output.can_add_items(outputs):
		if not output.try_add_items(outputs):
			return false
	return true


# 填充输出仓，最终只留下恰好一轮产物所需的空间。
# output：准备填充的输出容器。
# outputs：一轮产物快照。
func _fill_output_leaving_one_cycle(output: ItemContainerComp, outputs: Array[ItemStack]) -> bool:
	var two_cycles := _multiply_items(outputs, 2)
	while output.can_add_items(two_cycles):
		if not output.try_add_items(outputs):
			return false
	return output.can_add_items(outputs)


# 判断容器是否至少包含给定物品快照。
# container：准备检查的容器。
# items：需要存在的物品和数量。
func _contains_items(container: ItemContainerComp, items: Array[ItemStack]) -> bool:
	for item: ItemStack in items:
		if not container.has_item(item.item_id, item.amount):
			return false
	return true


# 选择普通配方并立即执行一次测试专用自动检查。
# processing/recipe_id：测试加工组件和普通配方。
func _select_and_check(processing: ProcessingComp, recipe_id: int) -> SystemResult:
	var result := processing.set_selected_recipe(recipe_id)
	if result.succeeded:
		processing._run_auto_check()
	return result


# 验证测试条件，失败时输出错误并结束测试。
# condition：必须满足的测试条件。
# message：条件失败时输出的说明。
func _expect(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("[WorldTreeTest] %s" % message)
	get_tree().quit(1)
	return false
