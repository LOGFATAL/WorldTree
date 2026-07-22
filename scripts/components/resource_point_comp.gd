extends InteractionSourceComp
class_name ResourcePointComp

# 资源点领域组件：独占采集次数、并发预留、完成提交锁和区域刷新绑定。

# 资源点同步完成事务的状态。
enum CommitState {
	# 可以新增、取消或完成采集预留。
	IDLE,

	# 正在同步提交产物与资源次数，拒绝重入。
	COMMITTING,
}

# 资源采集可用性变化后发出。
signal harvest_availability_changed()

# 有限资源最后一次采集完成并登记耗尽后发出。
# resource_point：本次耗尽的资源点组件。
signal depleted(resource_point: ResourcePointComp)

# 当前资源点类型配置 ID。
@export var resource_point_id: int = 0

# AI 采集使用的通用空间操作点；玩家采集不占用该队列。
@export var work_point: WorkPointComp = null

# 当前实例已经成功完成的采集轮数。
var harvests_used: int = 0

# 当前同步完成事务状态。
var commit_state: CommitState = CommitState.IDLE

# collector instance ID 到弱引用的活动预留。
var _active_reservations: Dictionary[int, WeakRef] = {}

# collector instance ID 到 tree_exiting 回调的索引。
var _collector_exit_callbacks: Dictionary[int, Callable] = {}

# 当前有限资源是否已经完成最后一轮。
var _depleted: bool = false

# 所属区域唯一资源运行时；无限测试资源允许为空。
var _region_resource_ctrl: RegionResourceCtrl = null

# 当前实例所属的投放规则 ID。
var _placement_rule_id: int = 0

# 当前实例占用的稳定槽位 ID。
var _slot_id: StringName = &""

# 运行时激活切换需要恢复的 Area2D 与碰撞原始状态。
var _activation_states: Dictionary[int, Dictionary] = {}


# 节点进入场景树时验证资源身份并准备稳定实例 ID。
# 形参：无。
func _ready() -> void:
	if resource_point_id <= 0:
		GameLog.error(GameLog.COLLECTION, "资源点配置 ID 无效。", {"node": get_parent().name})
		return
	if get_interaction_object_kind() != GlobalConfig.ObjectKind.RESOURCE_POINT:
		GameLog.error(GameLog.COLLECTION, "资源点 ID 没有映射到 RESOURCE_POINT。", {
			"resource_point_id": resource_point_id,
		})
		assert(false, "ResourcePointComp：资源点 ID 必须映射到 RESOURCE_POINT。")
		return
	_prepare_interaction_instance_id(StringName("resource_%d" % resource_point_id))
	if instance_id.is_empty():
		GameLog.error(GameLog.COLLECTION, "资源点缺少有效实例 ID。", {
			"node": get_parent().name,
			"resource_point_id": resource_point_id,
		})


# 返回当前资源点类型配置 ID。
# 形参：无。
func get_interaction_object_id() -> int:
	return resource_point_id


# 判断当前资源点身份完整且尚未耗尽。
# 形参：无。
func is_interaction_source_valid() -> bool:
	return (
		resource_point_id > 0
		and not instance_id.is_empty()
		and not _depleted
		and get_interaction_object_kind() == GlobalConfig.ObjectKind.RESOURCE_POINT
	)


# 判断 actor 已持有预留，或当前仍能申请一轮采集。
# actor：准备采集的对象。
func can_actor_interact(actor: Node) -> bool:
	if has_reservation(actor):
		return true
	return can_reserve_harvest(actor).succeeded


# 在进入场景树前绑定所属区域、投放规则和槽位。
# region_resource_ctrl：所属区域唯一资源运行时；placement_rule_id：规则 ID；slot_id：槽位 ID。
func bind_region_runtime(region_resource_ctrl: RegionResourceCtrl, placement_rule_id: int, slot_id: StringName) -> void:
	assert(not is_inside_tree(), "ResourcePointComp：区域运行时绑定必须在节点进入场景树前完成。")
	assert(is_instance_valid(region_resource_ctrl), "ResourcePointComp：缺少 RegionResourceCtrl。")
	assert(placement_rule_id > 0 and not slot_id.is_empty(), "ResourcePointComp：区域规则或槽位 ID 无效。")
	_region_resource_ctrl = region_resource_ctrl
	_placement_rule_id = placement_rule_id
	_slot_id = slot_id


# 返回 AI 采集使用的空间操作点。
func get_work_point() -> WorkPointComp:
	return work_point if is_instance_valid(work_point) else null


# 在进入场景树前恢复已使用次数。
# value：存档中已经验证的非负采集轮数。
func restore_harvests_used(value: int) -> bool:
	if is_inside_tree() or value < 0:
		return false
	harvests_used = value
	return true


# 无副作用检查 collector 是否可以预留当前一轮。
# collector：玩家、小人或自动设施的工作控制节点。
func can_reserve_harvest(collector: Node) -> SystemResult:
	if not is_instance_valid(collector):
		return SystemResult.failure("采集者无效。")
	if commit_state != CommitState.IDLE:
		return SystemResult.failure("资源点正在提交采集结果。")
	if not is_interaction_source_valid():
		return SystemResult.failure("资源点已经耗尽。")
	if has_reservation(collector):
		return SystemResult.failure("采集者已经预留了当前资源点。")

	var info := ConfigDb.resource_point.get_point(resource_point_id)
	if info == null or info.max_harvests < 0:
		return SystemResult.failure("资源点配置不可用。")
	if info.max_harvests > 0 and harvests_used + _active_reservations.size() >= info.max_harvests:
		return SystemResult.failure("资源点当前没有可采集次数。")
	return SystemResult.success()


# 为 collector 预留一轮，并在其退出场景树时自动释放。
# collector：准备开始当前轮的采集者。
func try_reserve_harvest(collector: Node) -> SystemResult:
	var validation := can_reserve_harvest(collector)
	if not validation.succeeded:
		return validation

	var collector_key := collector.get_instance_id()
	_active_reservations[collector_key] = weakref(collector)
	var exit_callback := _on_collector_tree_exiting.bind(collector_key)
	_collector_exit_callbacks[collector_key] = exit_callback
	collector.tree_exiting.connect(exit_callback, CONNECT_ONE_SHOT)
	_notify_availability_changed()
	return SystemResult.success("资源采集次数已预留。")


# 释放 collector 当前预留；没有预留时幂等成功。
# collector：准备取消当前轮的采集者。
func cancel_harvest(collector: Node) -> SystemResult:
	if not is_instance_valid(collector):
		return SystemResult.failure("采集者无效。")
	if commit_state != CommitState.IDLE:
		return SystemResult.failure("资源点正在提交采集结果。")

	var collector_key := collector.get_instance_id()
	if not _active_reservations.has(collector_key):
		return SystemResult.success("当前采集者没有活动预留。")
	_remove_reservation(collector_key, collector)
	_notify_availability_changed()
	return SystemResult.success("资源采集预留已释放。")


# 判断 collector 是否持有当前资源点的一轮预留。
# collector：需要查询的采集者。
func has_reservation(collector: Node) -> bool:
	return is_instance_valid(collector) and _active_reservations.has(collector.get_instance_id())


# 返回当前全部活动预留数量。
# 形参：无。
func get_active_reservation_count() -> int:
	return _active_reservations.size()


# 切换资源视觉、Area2D 和碰撞状态，并在重新激活时恢复场景原值。
# active：当前所属区域是否活动。
func set_runtime_active(active: bool) -> void:
	var resource_root := get_parent() as Node2D
	if resource_root == null:
		return
	if _activation_states.is_empty():
		_capture_activation_states(resource_root)
	resource_root.visible = active
	for object_id: int in _activation_states:
		var node := instance_from_id(object_id) as Node
		if not is_instance_valid(node):
			continue
		var state: Dictionary = _activation_states[object_id]
		if node is Area2D:
			(node as Area2D).monitoring = bool(state["monitoring"]) if active else false
			(node as Area2D).monitorable = bool(state["monitorable"]) if active else false
		elif node is CollisionShape2D:
			(node as CollisionShape2D).disabled = bool(state["disabled"]) if active else true
		elif node is CollisionPolygon2D:
			(node as CollisionPolygon2D).disabled = bool(state["disabled"]) if active else true


# 同步提交产物；成功后才消费预留和次数，并在最后一轮提交区域耗尽计划。
# collector：持有当前预留的采集者；output_commit：同步返回 SystemResult 的产物提交器。
func try_complete_harvest(collector: Node, output_commit: Callable) -> SystemResult:
	if not is_instance_valid(collector) or not has_reservation(collector):
		return SystemResult.failure("当前采集者没有有效预留。")
	if commit_state != CommitState.IDLE:
		return SystemResult.failure("资源点正在提交采集结果。")
	if not output_commit.is_valid():
		return SystemResult.failure("采集产物提交器无效。")

	var info := ConfigDb.resource_point.get_point(resource_point_id)
	if info == null or info.max_harvests < 0:
		return SystemResult.failure("资源点配置不可用。")
	var will_deplete := info.max_harvests > 0 and harvests_used + 1 >= info.max_harvests
	var depletion_plan: Dictionary = {}
	if will_deplete:
		if not is_instance_valid(_region_resource_ctrl):
			return SystemResult.failure("有限资源点缺少区域刷新管理器。")
		var preparation := _region_resource_ctrl.prepare_depletion(self, _placement_rule_id, _slot_id)
		if not preparation.succeeded:
			return preparation
		depletion_plan = preparation.changes

	commit_state = CommitState.COMMITTING
	var output_result := output_commit.call() as SystemResult
	if output_result == null or not output_result.succeeded:
		commit_state = CommitState.IDLE
		return output_result if output_result != null else SystemResult.failure("采集产物提交失败。")

	harvests_used += 1
	_remove_reservation(collector.get_instance_id(), collector)
	if will_deplete:
		_depleted = true
		var committed := _region_resource_ctrl.commit_depletion(self, depletion_plan)
		if not committed:
			GameLog.error(GameLog.COLLECTION, "资源耗尽计划在同步提交阶段失效。", {
				"instance_id": String(instance_id),
				"placement_rule_id": _placement_rule_id,
			})
			assert(false, "ResourcePointComp：已预检的耗尽计划不能在提交阶段失败。")

	commit_state = CommitState.IDLE
	_notify_availability_changed()
	if will_deplete:
		depleted.emit(self)
	return output_result


# 返回当前实例用于区域快照的稳定字段。
# 形参：无。
func get_harvest_save_data() -> Dictionary:
	return {
		"resource_point_id": resource_point_id,
		"instance_id": String(instance_id),
		"harvests_used": harvests_used,
		"placement_rule_id": _placement_rule_id,
		"slot_id": String(_slot_id),
	}


# 删除预留并在 collector 仍有效时断开退出回调。
# collector_key：采集者实例 ID；collector：可选强引用。
func _remove_reservation(collector_key: int, collector: Node = null) -> void:
	_active_reservations.erase(collector_key)
	var callback: Callable = _collector_exit_callbacks.get(collector_key, Callable())
	_collector_exit_callbacks.erase(collector_key)
	if is_instance_valid(collector) and callback.is_valid() and collector.tree_exiting.is_connected(callback):
		collector.tree_exiting.disconnect(callback)


# collector 退出场景树时释放其活动预留。
# collector_key：退出采集者的实例 ID。
func _on_collector_tree_exiting(collector_key: int) -> void:
	if commit_state != CommitState.IDLE or not _active_reservations.has(collector_key):
		return
	_active_reservations.erase(collector_key)
	_collector_exit_callbacks.erase(collector_key)
	_notify_availability_changed()


# 同时通知资源领域和公共交互层重新读取可用性。
# 形参：无。
func _notify_availability_changed() -> void:
	harvest_availability_changed.emit()
	interaction_state_changed.emit()


# 递归保存资源根节点下 Area2D 与碰撞的原始激活状态。
# node：当前递归检查的节点。
func _capture_activation_states(node: Node) -> void:
	for child: Node in node.get_children():
		if child is Area2D:
			_activation_states[child.get_instance_id()] = {
				"monitoring": (child as Area2D).monitoring,
				"monitorable": (child as Area2D).monitorable,
			}
		elif child is CollisionShape2D:
			_activation_states[child.get_instance_id()] = {"disabled": (child as CollisionShape2D).disabled}
		elif child is CollisionPolygon2D:
			_activation_states[child.get_instance_id()] = {"disabled": (child as CollisionPolygon2D).disabled}
		_capture_activation_states(child)
