extends Node
class_name ProcessingComp

# 设施加工组件：持有连续加工意图、单轮快照、计时和输入输出事务。

# 加工组件当前运行状态。
enum State {
	# 设施没有活动轮次，也没有继续加工意图。
	IDLE,

	# 连续加工已启动，但下一轮尚未扣料，正在等待输出空间。
	WAITING_OUTPUT,

	# 当前轮输入已经扣除，正在推进加工时间。
	RUNNING,

	# 当前轮计时已经结束，但产物尚未成功写入输出仓。
	BLOCKED_OUTPUT,
}

# 连续加工正式停止的原因。
enum StopReason {
	# 尚未发生停机，或新的连续加工已经成功启动。
	NONE,

	# 玩家主动请求停止。
	MANUAL,

	# 准备下一轮时原料不足。
	INPUT_SHORTAGE,

	# 当前设施等级不再支持锁定的配方。
	RECIPE_UNAVAILABLE,
}

# 加工状态改变时发出。
# previous_state：改变前状态。
# current_state：改变后状态。
signal state_changed(previous_state: State, current_state: State)

# 首次进入延迟停止状态时发出。
signal stop_requested()

# 一轮产物完整写入输出仓后发出。
# recipe_id：刚刚完成的配方 ID。
signal cycle_completed(recipe_id: int)

# 连续加工正式回到空闲状态后发出。
# recipe_id：停止前锁定的配方 ID。
# reason：本次正式停止的原因。
signal processing_stopped(recipe_id: int, reason: StopReason)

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

# 当前轮完成后必须完整写入输出仓的产物快照。
var _pending_outputs: Array[ItemStack] = []

# 最近一次正式停止加工的原因。
var last_stop_reason: StopReason = StopReason.NONE

# 是否允许当前轮完成后继续启动下一轮。
var _continuous_requested: bool = false


# 节点就绪时检查依赖，并停止空闲状态下的逐帧更新。
# 形参：无。
func _ready() -> void:
	assert(facility_comp != null, "ProcessingComp：缺少 FacilityComp。")
	assert(input_container != null, "ProcessingComp：缺少 input 容器。")
	assert(output_container != null, "ProcessingComp：缺少 output 容器。")

	set_process(false)


# 尝试启动指定配方的连续加工，并同步扣除第一轮原料。
# recipe_id：准备持续执行的配方 ID。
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

	active_recipe_id = recipe_id
	_continuous_requested = true
	last_stop_reason = StopReason.NONE
	_begin_cycle(recipe, recipe_info, inputs, outputs)
	return SystemResult.success("开始连续加工。")


# 请求停止连续加工；已有活动轮次时等待本轮完整结束。
# 形参：无。
func request_stop() -> SystemResult:
	match state:
		State.IDLE:
			return SystemResult.success("加工已经停止。")
		State.WAITING_OUTPUT:
			_stop_processing(StopReason.MANUAL)
			return SystemResult.success("加工已停止。")
		State.RUNNING:
			if not _continuous_requested:
				return SystemResult.success("已经在等待停止。")
			_continuous_requested = false
			stop_requested.emit()
			return SystemResult.success("当前轮完成后停止。")
		State.BLOCKED_OUTPUT:
			if not _continuous_requested:
				return SystemResult.success("已经在等待停止。")
			_continuous_requested = false
			stop_requested.emit()
			return SystemResult.success("产物写入后停止。")

	return SystemResult.success("加工已经停止。")


# 判断设施是否正在等待当前轮结算后停止。
# 形参：无。
func is_stopping() -> bool:
	return state != State.IDLE and not _continuous_requested


# 返回当前加工周期的完成比例。
# 形参：无。
func get_progress_ratio() -> float:
	if active_duration <= 0.0:
		return 0.0

	return clampf(1.0 - remaining_time / active_duration, 0.0, 1.0)


# 每帧推进加工时间、重试下一轮启动或提交被阻塞的产物。
# delta：距离上一帧经过的秒数。
func _process(delta: float) -> void:
	match state:
		State.RUNNING:
			remaining_time = maxf(remaining_time - delta, 0.0)
			if remaining_time <= 0.0:
				_try_complete_cycle()
		State.WAITING_OUTPUT:
			_try_start_next_cycle()
		State.BLOCKED_OUTPUT:
			_try_complete_cycle()


# 尝试提交当前轮产物，并根据连续加工意图停止或准备下一轮。
# 形参：无。
func _try_complete_cycle() -> void:
	if not output_container.can_add_items(_pending_outputs):
		_set_state(State.BLOCKED_OUTPUT)
		return

	var added := output_container.try_add_items(_pending_outputs)
	assert(added, "ProcessingComp：产出预检通过后写入失败。")

	var completed_recipe_id := active_recipe_id
	_clear_cycle_snapshot()
	cycle_completed.emit(completed_recipe_id)

	if not _continuous_requested:
		_stop_processing(StopReason.MANUAL)
		return

	_try_start_next_cycle()


# 按当前设施等级重新读取锁定配方，并尝试启动下一轮。
# 形参：无。
func _try_start_next_cycle() -> void:
	var recipe_info := ConfigDb.facility.get_processing_recipe(
		facility_comp.facility_id,
		facility_comp.level,
		active_recipe_id
	)
	if recipe_info == null:
		_stop_processing(StopReason.RECIPE_UNAVAILABLE)
		return

	var recipe := ConfigDb.recipe.get_recipe(active_recipe_id)
	assert(recipe != null, "ProcessingComp：加工配置引用了不存在的配方。")
	assert(recipe.speed > 0.0 and recipe_info.speed_multi > 0.0, "ProcessingComp：加工时间配置必须大于零。")

	var inputs := _build_items(recipe.inputs, recipe_info.batch_size)
	var outputs := _build_items(recipe.outputs, recipe_info.batch_size)
	if not input_container.can_remove_items(inputs):
		_stop_processing(StopReason.INPUT_SHORTAGE)
		return
	if not output_container.can_add_items(outputs):
		_clear_cycle_snapshot()
		_set_state(State.WAITING_OUTPUT)
		set_process(true)
		return

	_begin_cycle(recipe, recipe_info, inputs, outputs)


# 同步扣除已经通过预检的本轮原料，并保存当前轮快照。
# recipe：当前锁定配方的基础配置。
# recipe_info：当前设施等级对应的配方加工配置。
# inputs：本轮需要扣除的全部原料。
# outputs：本轮完成后必须写入的全部产物。
func _begin_cycle(
	recipe: GlobalConfig.CommonRecipe,
	recipe_info: GlobalConfig.RecipeInfo,
	inputs: Array[ItemStack],
	outputs: Array[ItemStack]
) -> void:
	var removed := input_container.try_remove_items(inputs)
	assert(removed, "ProcessingComp：原料预检通过后扣除失败。")

	active_duration = recipe.speed / recipe_info.speed_multi
	remaining_time = active_duration
	_pending_outputs = outputs
	_set_state(State.RUNNING)
	set_process(true)


# 清理当前轮快照，但保留连续加工期间锁定的配方 ID。
# 形参：无。
func _clear_cycle_snapshot() -> void:
	active_duration = 0.0
	remaining_time = 0.0
	_pending_outputs.clear()


# 清理连续加工状态、记录原因并发出正式停机信号。
# reason：本次连续加工停止的原因。
func _stop_processing(reason: StopReason) -> void:
	var stopped_recipe_id := active_recipe_id
	_continuous_requested = false
	last_stop_reason = reason
	active_recipe_id = 0
	_clear_cycle_snapshot()
	set_process(false)
	_set_state(State.IDLE)
	processing_stopped.emit(stopped_recipe_id, reason)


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
