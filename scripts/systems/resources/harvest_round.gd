extends RefCounted
class_name HarvestRound

# 单轮采集事务：持有资源预留、稳定产物快照和唯一计时状态。

signal progress_changed(progress: float)
signal completed(result: SystemResult)
signal cancelled(reason: String)

var resource_point: ResourcePointComp = null
var collector: Node = null
var output_snapshot: Array[ItemStack] = []
var duration: float = 0.0
var remaining_time: float = 0.0
var _active: bool = false


# 无副作用检查一轮采集是否可以开始。
func can_start(
	point: ResourcePointComp, collector_value: Node, outputs: Array[ItemStack], duration_value: float
) -> SystemResult:
	if not is_instance_valid(point) or not is_instance_valid(collector_value):
		return SystemResult.failure("采集轮缺少有效资源点或采集者。")
	if duration_value <= 0.0 or not is_finite(duration_value) or outputs.is_empty():
		return SystemResult.failure("采集轮耗时或产物快照无效。")
	for output: ItemStack in outputs:
		if output == null or output.item_id <= 0 or output.amount <= 0:
			return SystemResult.failure("采集轮产物快照无效。")
	return point.can_reserve_harvest(collector_value)


# 预留资源并开始一轮采集。
func try_start(
	point: ResourcePointComp, collector_value: Node, outputs: Array[ItemStack], duration_value: float
) -> SystemResult:
	var validation := can_start(point, collector_value, outputs, duration_value)
	if not validation.succeeded:
		return validation
	var reservation := point.try_reserve_harvest(collector_value)
	if not reservation.succeeded:
		return reservation
	return restore_reserved(point, collector_value, outputs, duration_value, duration_value)


# 使用调用方已经原子取得的资源预留建立采集轮，也用于读档重建。
func restore_reserved(
	point: ResourcePointComp,
	collector_value: Node,
	outputs: Array[ItemStack],
	duration_value: float,
	remaining_value: float
) -> SystemResult:
	if _active:
		return SystemResult.failure("采集轮已经开始。")
	if not is_instance_valid(point) or not is_instance_valid(collector_value):
		return SystemResult.failure("采集轮缺少已经提交的资源预留。")
	if not point.has_reservation(collector_value):
		return SystemResult.failure("采集轮缺少已经提交的资源预留。")
	if duration_value <= 0.0 or remaining_value <= 0.0 or remaining_value > duration_value:
		return SystemResult.failure("采集轮计时状态无效。")
	if outputs.is_empty():
		return SystemResult.failure("采集轮产物快照不能为空。")
	resource_point = point
	collector = collector_value
	output_snapshot = _copy_stacks(outputs)
	duration = duration_value
	remaining_time = remaining_value
	_active = true
	progress_changed.emit(get_progress())
	return SystemResult.success("采集轮已经开始。")


# 推进唯一计时状态；返回本轮是否已经可以提交。
func advance(delta: float) -> bool:
	if not _active or delta <= 0.0:
		return is_ready_to_complete()
	remaining_time = maxf(remaining_time - delta, 0.0)
	progress_changed.emit(get_progress())
	return is_ready_to_complete()


# 原子提交产物和资源次数。
func try_complete(output_commit: Callable) -> SystemResult:
	if not is_ready_to_complete() or not is_instance_valid(resource_point) or not is_instance_valid(collector):
		return SystemResult.failure("采集轮尚未完成或运行时对象已经失效。")
	var result := resource_point.try_complete_harvest(collector, output_commit)
	if not result.succeeded:
		return result
	_active = false
	completed.emit(result)
	return result


# 取消未提交轮次并释放资源预留；重复取消安全成功。
func cancel(reason: String = "采集已取消。") -> SystemResult:
	if not _active:
		return SystemResult.success("采集轮已经结束。")
	if is_instance_valid(resource_point) and is_instance_valid(collector):
		var released := resource_point.cancel_harvest(collector)
		if not released.succeeded:
			return released
	_active = false
	cancelled.emit(reason)
	return SystemResult.success(reason)


# 返回当前归一化进度。
func get_progress() -> float:
	return clampf(1.0 - remaining_time / duration, 0.0, 1.0) if duration > 0.0 else 0.0


# 返回当前轮是否仍持有未提交资源预留。
func is_active() -> bool:
	return _active


# 返回当前轮是否已完成计时并等待提交。
func is_ready_to_complete() -> bool:
	return _active and remaining_time <= 0.0


# 汇总相同物品并按 item_id 升序生成稳定产物快照。
static func build_output_snapshot(outputs: Array[GlobalConfig.ItemPair]) -> Array[ItemStack]:
	var totals: Dictionary[int, int] = {}
	for output: GlobalConfig.ItemPair in outputs:
		totals[output.id] = totals.get(output.id, 0) + output.amount
	var item_ids: Array[int] = []
	item_ids.assign(totals.keys())
	item_ids.sort()
	var snapshot: Array[ItemStack] = []
	for item_id: int in item_ids:
		snapshot.append(ItemStack.new(item_id, totals[item_id]))
	return snapshot


static func _copy_stacks(stacks: Array[ItemStack]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for stack: ItemStack in stacks:
		result.append(ItemStack.new(stack.item_id, stack.amount))
	return result
