extends Node
class_name ProcessingComp

# 加工组件当前运行状态。
enum State {
	IDLE,
	RUNNING,
	BLOCKED_OUTPUT,
}

# 加工状态改变时发出。
# previous_state：改变前状态。
# current_state：改变后状态。
signal state_changed(previous_state: State, current_state: State)

# 完成一次配方加工时发出。
# recipe_id：本次完成的配方 ID。
signal processing_completed(recipe_id: int)

# 当前设施身份组件。
@export var facility_comp: FacilityComp

# 设施的 input 存储组件。
@export var input_container: ItemContainerComp

# 设施的 output 存储组件。
@export var output_container: ItemContainerComp

# 当前加工状态。
var state: State = State.IDLE

# 当前正在处理的配方 ID。
var active_recipe_id: int = 0

# 当前加工剩余秒数。
var remaining_time: float = 0.0

# 当前加工周期开始时的总持续时间。
var active_duration: float = 0.0

# 加工完成后等待写入输出仓的物品。
var _pending_outputs: Array[ItemStack] = []


# 节点就绪时检查依赖，并停止空闲状态下的逐帧更新。
# 形参：无。
func _ready() -> void:
	assert(facility_comp != null, "ProcessingComp：缺少 FacilityComp。")
	assert(input_container != null, "ProcessingComp：缺少 input 容器。")
	assert(output_container != null, "ProcessingComp：缺少 output 容器。")

	var input_slots := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, facility_comp.level, &"input")
	var output_slots := ConfigDb.facility.get_storage_slots(facility_comp.facility_id, facility_comp.level, &"output")
	assert(not input_slots.is_empty() and not output_slots.is_empty(), "ProcessingComp：缺少 input/output 存储配置。")
	input_container.setup_configured_slots(input_slots)
	output_container.setup_configured_slots(output_slots)

	set_process(false)


# 尝试启动一次指定配方的加工。
# recipe_id：准备执行的配方 ID。
func try_start(recipe_id: int) -> SystemResult:
	if state != State.IDLE:
		return SystemResult.failure("设施正在处理中。")

	var recipe_info := ConfigDb.facility.get_processing_recipe(facility_comp.facility_id, facility_comp.level, recipe_id)
	if recipe_info == null:
		return SystemResult.failure("当前设施不支持该配方。")

	var recipe := ConfigDb.recipe.get_recipe(recipe_id)
	assert(recipe != null, "ProcessingComp：加工配置引用了不存在的配方。")
	assert(recipe.speed > 0.0 and recipe_info.speed_multi > 0.0, "ProcessingComp：加工时间配置必须大于零。")

	var inputs := _build_items(recipe.inputs, recipe_info.batch_size)
	var outputs := _build_items(recipe.outputs, recipe_info.batch_size)

	if not input_container.can_remove_items(inputs):
		return SystemResult.failure("加工原料不足。")
	if not output_container.can_add_items(outputs):
		return SystemResult.failure("输出仓空间不足。")

	var removed := input_container.try_remove_items(inputs)
	assert(removed, "ProcessingComp：原料预检通过后扣除失败。")

	active_recipe_id = recipe_id
	active_duration = recipe.speed / recipe_info.speed_multi
	remaining_time = active_duration
	_pending_outputs = outputs
	_set_state(State.RUNNING)
	set_process(true)
	return SystemResult.success("开始加工。")


# 返回当前加工周期的完成比例。
# 形参：无。
func get_progress_ratio() -> float:
	if active_duration <= 0.0:
		return 0.0

	return clampf(1.0 - remaining_time / active_duration, 0.0, 1.0)


# 每帧推进加工时间，或重试写入被阻塞的产物。
# delta：距离上一帧经过的秒数。
func _process(delta: float) -> void:
	if state == State.RUNNING:
		remaining_time = maxf(remaining_time - delta, 0.0)
		if remaining_time > 0.0:
			return

	if state == State.RUNNING or state == State.BLOCKED_OUTPUT:
		_try_complete()


# 尝试把待产出物写入输出仓。
# 形参：无。
func _try_complete() -> void:
	if not output_container.can_add_items(_pending_outputs):
		_set_state(State.BLOCKED_OUTPUT)
		return

	var added := output_container.try_add_items(_pending_outputs)
	assert(added, "ProcessingComp：产出预检通过后写入失败。")

	var completed_recipe_id := active_recipe_id
	active_recipe_id = 0
	active_duration = 0.0
	remaining_time = 0.0
	_pending_outputs.clear()
	_set_state(State.IDLE)
	set_process(false)
	processing_completed.emit(completed_recipe_id)


# 根据批量倍率构建本轮需要消耗或产出的物品堆。
# items：配方中的原始物品列表。
# batch_size：设施本轮同时处理的配方份数。
func _build_items(items: Array[GlobalConfig.ItemPair], batch_size: int) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for item: GlobalConfig.ItemPair in items:
		result.append(ItemStack.new(item.id, item.amount * batch_size))
	return result


# 修改加工状态，并统一发出状态变化信号。
# next_state：准备切换到的新状态。
func _set_state(next_state: State) -> void:
	if state == next_state:
		return

	var previous_state := state
	state = next_state
	state_changed.emit(previous_state, state)