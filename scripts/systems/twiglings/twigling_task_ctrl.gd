extends Node
class_name TwiglingTaskCtrl

# 嫩枝任务控制器：独占搬运订单、认领、预留、导航回调、物品事务和任务存档。

# 订单创建、认领、阶段、等待或恢复状态完成提交后发出。
# task_id：发生变化的稳定任务 ID。
signal task_changed(task_id: StringName)

# 订单进入完成或取消终态时只发出一次。
# task_id：已经终结的稳定任务 ID；outcome：COMPLETED 或 CANCELLED。
signal task_finished(task_id: StringName, outcome: int)

# 稳定任务 ID 的固定前缀。
const TASK_ID_PREFIX: String = "twigling_task_"

# 当前 Main 的永久区域宿主。
@export var region_host_ctrl: RegionHostCtrl = null

# 当前 Main 的唯一嫩枝名册。
@export var twigling_roster_ctrl: TwiglingRosterCtrl = null

# rule_id 到场景规则组件的唯一索引。
var _rules: Dictionary[StringName, TransferRuleComp] = {}

# task_id 到活动搬运订单的唯一索引。
var _orders: Dictionary[StringName, TwiglingTransferOrder] = {}

# twigling instance_id 到唯一活动 task_id 的归属索引。
var _twigling_task_ids: Dictionary[StringName, StringName] = {}

# 等待下一次稳定评估的规则 ID 集合。
var _dirty_rule_ids: Dictionary[StringName, bool] = {}

# 已经绑定区域级事件的 region_id 集合。
var _connected_region_ids: Dictionary[StringName, bool] = {}

# 已经绑定导航事件的嫩枝 instance_id 集合。
var _connected_twigling_ids: Dictionary[StringName, bool] = {}

# 下一个可分配的稳定任务编号；终态移除后不回退。
var _next_task_index: int = 1

# 当前是否正在提交一次不可重入任务事务。
var _transaction_locked: bool = false

# 当前是否已经安排一次 deferred dirty pass。
var _dirty_pass_scheduled: bool = false

# 隐藏读档期间禁止评估、导航和任务信号。
var _restoring: bool = false

# Main 整体退出期间不处理节点退出恢复流程。
var _shutting_down: bool = false


# 节点就绪时绑定区域、名册和当前已经存在的运行时对象。
# 形参：无。
func _ready() -> void:
	assert(is_instance_valid(region_host_ctrl), "TwiglingTaskCtrl：缺少 RegionHostCtrl。")
	assert(is_instance_valid(twigling_roster_ctrl), "TwiglingTaskCtrl：缺少 TwiglingRosterCtrl。")
	region_host_ctrl.region_registered.connect(_on_region_registered)
	twigling_roster_ctrl.twigling_created.connect(_on_twigling_created)
	for region: RegionCtrl in region_host_ctrl.get_registered_regions():
		_on_region_registered(region)
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		_connect_twigling(twigling)


# Main 整体销毁时停止任务取消、掉地和日志恢复。
# 形参：无。
func _exit_tree() -> void:
	_shutting_down = true


# 注册一条场景搬运规则并连接其端点变化事件。
# rule：已经挂入正式 RegionCtrl 的规则组件。
func register_rule(rule: TransferRuleComp) -> SystemResult:
	if _transaction_locked or _restoring:
		return SystemResult.failure("嫩枝任务事务中不能注册规则。")
	if not is_instance_valid(rule):
		return SystemResult.failure("搬运规则已经失效。")
	var region := rule.get_region_ctrl()
	var require_navigation := is_instance_valid(region) and region.region_navigation_ctrl.is_initialized()
	var validation := rule.validate_contract(require_navigation)
	if not validation.succeeded:
		return validation
	if _rules.has(rule.rule_id):
		return SystemResult.failure("当前 Main 存在重复搬运 rule_id：%s。" % rule.rule_id)

	_rules[rule.rule_id] = rule
	_connect_rule(rule)
	mark_rule_dirty(rule.rule_id)
	return SystemResult.success("搬运规则已经注册。")


# 注销一条场景规则；携货订单进入恢复流程，其余订单直接取消。
# rule_id：准备移除的稳定规则 ID。
func unregister_rule(rule_id: StringName) -> SystemResult:
	if _transaction_locked or _restoring:
		return SystemResult.failure("嫩枝任务事务中不能注销规则。")
	var rule := _rules.get(rule_id) as TransferRuleComp
	if not is_instance_valid(rule):
		return SystemResult.success("搬运规则已经不存在。")
	var order := _get_order_for_rule(rule_id)
	if is_instance_valid(order):
		if order.cargo_amount > 0:
			_drop_order_cargo(order)
		else:
			_cancel_unloaded_order(order)
	_rules.erase(rule_id)
	_dirty_rule_ids.erase(rule_id)
	return SystemResult.success("搬运规则已经注销。")


# 标记一条规则等待下一次稳定顺序评估。
# rule_id：已经注册或正在退出的规则 ID。
func mark_rule_dirty(rule_id: StringName) -> void:
	if rule_id.is_empty() or _restoring or _shutting_down:
		return
	_dirty_rule_ids[rule_id] = true
	if not _dirty_pass_scheduled:
		_dirty_pass_scheduled = true
		_flush_dirty_rules.call_deferred()


# 立即执行当前 dirty pass，供启动编排和专项测试使用。
# 形参：无。
func refresh_now() -> SystemResult:
	if _transaction_locked or _restoring:
		return SystemResult.failure("嫩枝任务事务中不能立即刷新。")
	_flush_dirty_rules()
	return SystemResult.success("嫩枝任务规则已经刷新。")


# 幂等请求取消一张订单；携货订单先退回来源或安全掉地。
# task_id：准备取消的稳定任务 ID。
func request_cancel_task(task_id: StringName) -> SystemResult:
	if _transaction_locked or _restoring:
		return SystemResult.failure("嫩枝任务事务中不能取消订单。")
	var order := get_order(task_id)
	if not is_instance_valid(order):
		return SystemResult.success("搬运订单已经终结。")
	if order.cargo_amount > 0:
		_start_return_flow(order)
	else:
		_cancel_unloaded_order(order)
	return SystemResult.success("搬运订单取消请求已经处理。")


# 按稳定 ID 返回当前活动订单；终态移除后返回 null。
# task_id：准备查询的任务 ID。
func get_order(task_id: StringName) -> TwiglingTransferOrder:
	var candidate: Variant = _orders.get(task_id)
	return candidate as TwiglingTransferOrder if candidate is TwiglingTransferOrder else null


# 按 task_id 文本升序返回全部活动订单副本。
# 形参：无。
func get_orders() -> Array[TwiglingTransferOrder]:
	var task_ids := _get_sorted_task_ids()
	var result: Array[TwiglingTransferOrder] = []
	for task_id: StringName in task_ids:
		var order := get_order(task_id)
		if is_instance_valid(order):
			result.append(order)
	return result


# 返回指定嫩枝当前持有的唯一任务 ID；空闲时为空。
# twigling_id：名册中的稳定嫩枝 ID。
func get_twigling_task_id(twigling_id: StringName) -> StringName:
	return _twigling_task_ids.get(twigling_id, &"") as StringName


# 返回当前是否持有任务领域事务锁或隐藏恢复锁。
# 形参：无。
func is_transaction_locked() -> bool:
	return _transaction_locked or _restoring


# 无副作用检查当前任务状态是否可以进入完整 Main 快照。
# 形参：无。
func can_build_save_data() -> SystemResult:
	if is_transaction_locked():
		return SystemResult.failure("嫩枝任务事务中不能保存。")
	for order: TwiglingTransferOrder in _orders.values():
		var validation := order.validate_invariants(false)
		if not validation.succeeded:
			return validation
	return SystemResult.success("嫩枝任务可以保存。")


# 导出活动订单和下一个稳定任务编号。
# 形参：无。
func get_save_data() -> Dictionary:
	var work_orders: Array[Dictionary] = []
	for order: TwiglingTransferOrder in get_orders():
		work_orders.append(order.get_save_data())
	return {"next_task_index": _next_task_index, "active_work_orders": work_orders}


# 验证任务分区、规则、执行者唯一性和订单货物不变量。
# data：twigling_tasks 存档分区。
# twigling_save_data：可选的候选 twiglings 分区；Main 预检阶段使用。
func can_load_save_data(data: Dictionary, twigling_save_data: Dictionary = {}) -> SystemResult:
	if data.size() != 2 or not data.has_all(["next_task_index", "active_work_orders"]):
		return SystemResult.failure("嫩枝任务存档字段无效。")
	if not _is_saved_positive_integer(data["next_task_index"]):
		return SystemResult.failure("嫩枝任务 next_task_index 无效。")
	if not data["active_work_orders"] is Array:
		return SystemResult.failure("嫩枝任务 active_work_orders 必须是 Array。")

	var task_ids: Dictionary[StringName, bool] = {}
	var rule_ids: Dictionary[StringName, bool] = {}
	var twigling_ids: Dictionary[StringName, bool] = {}
	var max_task_index := 0
	for raw_order: Variant in data["active_work_orders"] as Array:
		if not raw_order is Dictionary:
			return SystemResult.failure("嫩枝任务订单必须是 Dictionary。")
		var result := TwiglingTransferOrder.from_save_data(raw_order as Dictionary)
		if not result.succeeded:
			return result
		var order := result.changes["order"] as TwiglingTransferOrder
		var task_index := _parse_task_index(order.task_id)
		if task_index <= 0 or task_ids.has(order.task_id):
			return SystemResult.failure("嫩枝任务包含重复或非法 task_id。")
		if rule_ids.has(order.rule_id):
			return SystemResult.failure("同一搬运规则不能恢复多张活动订单。")
		var rule := _rules.get(order.rule_id) as TransferRuleComp
		if not is_instance_valid(rule) or not _order_matches_rule(order, rule):
			return SystemResult.failure("搬运订单与当前场景规则不一致。")
		if not order.assigned_twigling_id.is_empty():
			if twigling_ids.has(order.assigned_twigling_id):
				return SystemResult.failure("一只嫩枝不能恢复多张主任务。")
			var actor_validation := _validate_saved_order_actor(order, twigling_save_data)
			if not actor_validation.succeeded:
				return actor_validation
			twigling_ids[order.assigned_twigling_id] = true
		task_ids[order.task_id] = true
		rule_ids[order.rule_id] = true
		max_task_index = maxi(max_task_index, task_index)
	if int(data["next_task_index"]) <= max_task_index:
		return SystemResult.failure("嫩枝任务 next_task_index 必须大于历史任务编号。")
	return SystemResult.success("嫩枝任务存档有效。")


# 静默恢复活动订单和派生归属；导航在 Main 完成交付后重新下达。
# data：已经通过 can_load_save_data() 的任务分区。
func load_save_data(data: Dictionary) -> SystemResult:
	if _transaction_locked or _restoring or not _orders.is_empty():
		return SystemResult.failure("当前不能恢复嫩枝任务。")
	var validation := can_load_save_data(data)
	if not validation.succeeded:
		return validation

	_restoring = true
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		_connect_twigling(twigling)
	_next_task_index = int(data["next_task_index"])
	for raw_order: Variant in data["active_work_orders"] as Array:
		var result := TwiglingTransferOrder.from_save_data(raw_order as Dictionary)
		var order := result.changes["order"] as TwiglingTransferOrder
		_orders[order.task_id] = order
		if not order.assigned_twigling_id.is_empty():
			_twigling_task_ids[order.assigned_twigling_id] = order.task_id
	return SystemResult.success("嫩枝任务已经静默恢复。")


# 在 Main 发出 load_completed 后解除恢复锁并重新下达活动导航。
# 形参：无。
func finish_restore() -> void:
	if not _restoring:
		return
	_restoring = false
	for order: TwiglingTransferOrder in get_orders():
		if order.status == TwiglingTransferOrder.Status.ACTIVE:
			_start_order_navigation(order, false)
	_mark_all_rules_dirty()


# 连接一条规则的容器、设施、状态和退出事件。
# rule：已经完成唯一性登记的场景规则。
func _connect_rule(rule: TransferRuleComp) -> void:
	rule.rule_changed.connect(_on_rule_changed.bind(rule.rule_id))
	rule.tree_exiting.connect(_on_rule_exiting.bind(rule.rule_id), CONNECT_ONE_SHOT)
	for container: ItemContainerComp in [rule.source_storage_binder.container, rule.target_storage_binder.container]:
		container.item_amount_changed.connect(_on_rule_item_changed.bind(rule.rule_id))
		container.slot_count_changed.connect(_on_rule_slot_count_changed.bind(rule.rule_id))
	var facilities: Array[FacilityComp] = [
		rule.source_storage_binder.facility_comp,
		rule.target_storage_binder.facility_comp,
	]
	for facility: FacilityComp in facilities:
		var level_callback := _on_rule_level_changed.bind(rule.rule_id)
		if not facility.level_changed.is_connected(level_callback):
			facility.level_changed.connect(level_callback)
		var availability_callback := _on_rule_availability_changed.bind(rule.rule_id)
		if not facility.interaction_state_changed.is_connected(availability_callback):
			facility.interaction_state_changed.connect(availability_callback)


# 绑定一只嫩枝的导航完成、失败、取消和退出事件。
# twigling：已经登记到名册的正式嫩枝。
func _connect_twigling(twigling: TwiglingCtrl) -> void:
	if not is_instance_valid(twigling) or _connected_twigling_ids.has(twigling.actor_instance_id):
		return
	var twigling_id := twigling.actor_instance_id
	_connected_twigling_ids[twigling_id] = true
	twigling.nav_ctrl.navigation_completed.connect(_on_navigation_completed.bind(twigling_id))
	twigling.nav_ctrl.navigation_failed.connect(_on_navigation_failed.bind(twigling_id))
	twigling.nav_ctrl.navigation_cancelled.connect(_on_navigation_cancelled.bind(twigling_id))
	twigling.tree_exiting.connect(_on_twigling_exiting.bind(twigling_id), CONNECT_ONE_SHOT)


# 注册区域规则并绑定区域 active 和导航 revision 事件。
# region：RegionHostCtrl 已经完成缓存登记的区域。
func _on_region_registered(region: RegionCtrl) -> void:
	if not is_instance_valid(region) or _connected_region_ids.has(region.region_id):
		return
	_connected_region_ids[region.region_id] = true
	region.region_active_changed.connect(_on_region_active_changed.bind(region.region_id))
	region.region_navigation_ctrl.grid_changed.connect(_on_navigation_grid_changed.bind(region.region_id))
	for node: Node in region.find_children("*", "TransferRuleComp", true, false):
		var result := register_rule(node as TransferRuleComp)
		if not result.succeeded:
			GameLog.error(GameLog.SYSTEM, result.message, {"region_id": region.region_id})
			assert(false, result.message)


# 新嫩枝进入名册后绑定导航并重新尝试 PENDING 订单。
# twigling：刚完成正式登记的小人。
func _on_twigling_created(twigling: TwiglingCtrl) -> void:
	_connect_twigling(twigling)
	_mark_all_rules_dirty()


# 按优先级和稳定 ID 评估 dirty 规则，再认领或恢复订单。
# 形参：无。
func _flush_dirty_rules() -> void:
	_dirty_pass_scheduled = false
	if _restoring or _shutting_down:
		return
	if _transaction_locked:
		_dirty_pass_scheduled = true
		_flush_dirty_rules.call_deferred()
		return
	var rules := _get_dirty_rules_in_order()
	_dirty_rule_ids.clear()
	for rule: TransferRuleComp in rules:
		_evaluate_rule(rule)
	_assign_pending_orders()
	_resume_waiting_orders()


# 为一条可用规则创建至多一张 PENDING 订单。
# rule：本轮稳定顺序中的规则。
func _evaluate_rule(rule: TransferRuleComp) -> void:
	if not is_instance_valid(rule):
		return
	var existing := _get_order_for_rule(rule.rule_id)
	if not rule.enabled:
		_handle_disabled_rule(existing)
		return
	if is_instance_valid(existing):
		if existing.cargo_amount > 0 and not rule.is_target_available():
			_start_return_flow(existing)
		elif existing.cargo_amount == 0 and not rule.is_runtime_available() \
			and existing.status != TwiglingTransferOrder.Status.PENDING:
			_release_order_to_pending(existing, TwiglingTransferOrder.WaitReason.TARGET_INVALID)
		return
	if not rule.is_runtime_available():
		return
	var region := rule.get_region_ctrl()
	if not is_instance_valid(region) or not region.is_region_active():
		return
	var requested_amount := _calculate_assignable_amount(rule, &"")
	if requested_amount <= 0:
		return

	_transaction_locked = true
	var task_id := _build_next_task_id()
	var order := TwiglingTransferOrder.new().setup(
		task_id,
		rule.rule_id,
		rule.get_source_endpoint(),
		rule.get_target_endpoint(),
		rule.item_id,
		requested_amount
	)
	_orders[task_id] = order
	_next_task_index += 1
	task_changed.emit(task_id)
	_transaction_locked = false


# 按规则优先级和 task_id 尝试认领全部 PENDING 订单。
# 形参：无。
func _assign_pending_orders() -> void:
	for order: TwiglingTransferOrder in _get_orders_in_work_order():
		if order.status == TwiglingTransferOrder.Status.PENDING:
			_try_assign_order(order)


# 重新验证订单、选择最近可达嫩枝并原子下达来源导航。
# order：当前仍为 PENDING 的订单。
func _try_assign_order(order: TwiglingTransferOrder) -> void:
	var rule := _rules.get(order.rule_id) as TransferRuleComp
	if not is_instance_valid(rule) or not rule.is_runtime_available():
		return
	var region := rule.get_region_ctrl()
	if not is_instance_valid(region) or not region.is_region_active():
		return
	var amount := _calculate_assignable_amount(rule, order.task_id)
	if amount <= 0:
		return
	var candidate := _select_twigling(rule)
	if not is_instance_valid(candidate):
		order.wait_reason = TwiglingTransferOrder.WaitReason.NO_PATH
		return

	_transaction_locked = true
	order.planned_amount = amount
	order.status = TwiglingTransferOrder.Status.ACTIVE
	order.phase = TwiglingTransferOrder.Phase.TO_SOURCE
	order.assigned_twigling_id = candidate.actor_instance_id
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	_twigling_task_ids[candidate.actor_instance_id] = order.task_id
	var navigation_result := candidate.nav_ctrl.try_navigate_to(rule.source_work_point)
	if not navigation_result.succeeded:
		_twigling_task_ids.erase(candidate.actor_instance_id)
		order.status = TwiglingTransferOrder.Status.PENDING
		order.phase = TwiglingTransferOrder.Phase.NONE
		order.assigned_twigling_id = &""
		order.wait_reason = TwiglingTransferOrder.WaitReason.NO_PATH
	task_changed.emit(order.task_id)
	_transaction_locked = false


# 从全部空闲且可达嫩枝中按路径距离和实例 ID 选择唯一执行者。
# rule：准备认领的搬运规则。
func _select_twigling(rule: TransferRuleComp) -> TwiglingCtrl:
	var candidates: Array[Dictionary] = []
	var region := rule.get_region_ctrl()
	for twigling: TwiglingCtrl in twigling_roster_ctrl.get_twiglings():
		if twigling.get_region_ctrl() != region or _twigling_task_ids.has(twigling.actor_instance_id):
			continue
		if twigling.inventory.get_total_amount() > 0 or twigling.nav_ctrl.is_navigating():
			continue
		var path_result := region.region_navigation_ctrl.build_path(twigling, rule.source_work_point)
		if not path_result.succeeded:
			continue
		candidates.append({
			"twigling": twigling,
			"distance": _calculate_path_distance(twigling.global_position, path_result.changes["path"]),
		})
	candidates.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		var left_distance := float(left["distance"])
		var right_distance := float(right["distance"])
		if not is_equal_approx(left_distance, right_distance):
			return left_distance < right_distance
		var left_id := String((left["twigling"] as TwiglingCtrl).actor_instance_id)
		var right_id := String((right["twigling"] as TwiglingCtrl).actor_instance_id)
		return left_id < right_id
	)
	return candidates[0]["twigling"] as TwiglingCtrl if not candidates.is_empty() else null


# 处理一次固定目标到达，并按当前订单阶段提交取货、交货或退回。
# target：导航完成的固定目标；twigling_id：发送事件的小人 ID。
func _on_navigation_completed(target: Node2D, twigling_id: StringName) -> void:
	if _transaction_locked:
		_on_navigation_completed.call_deferred(target, twigling_id)
		return
	var order := _get_order_for_twigling(twigling_id)
	var rule := _rules.get(order.rule_id) as TransferRuleComp if is_instance_valid(order) else null
	if not is_instance_valid(order):
		return
	if not is_instance_valid(rule):
		_drop_order_cargo(order) if order.cargo_amount > 0 else _cancel_unloaded_order(order)
		return
	match order.phase:
		TwiglingTransferOrder.Phase.TO_SOURCE:
			if target == rule.source_work_point:
				_pickup_order(order, rule)
		TwiglingTransferOrder.Phase.TO_TARGET:
			if target == rule.target_work_point:
				_deliver_order(order, rule)
		TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
			if target == rule.source_work_point:
				_return_order_to_source(order, rule)


# 处理导航失败；未取货订单释放认领，携货订单等待或进入掉地恢复。
# _target：失败目标；reason：稳定导航原因；twigling_id：发送事件的小人 ID。
func _on_navigation_failed(_target: Variant, reason: StringName, twigling_id: StringName) -> void:
	if _transaction_locked:
		_on_navigation_failed.call_deferred(_target, reason, twigling_id)
		return
	var order := _get_order_for_twigling(twigling_id)
	if not is_instance_valid(order):
		return
	if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
		_release_order_to_pending(order, TwiglingTransferOrder.WaitReason.NO_PATH)
	elif order.phase == TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
		_drop_order_cargo(order)
	else:
		_set_order_waiting(order, TwiglingTransferOrder.WaitReason.NO_PATH)
	GameLog.debug(GameLog.SYSTEM, "嫩枝搬运导航暂时失败。", {"task_id": order.task_id, "reason": reason})


# 把非业务主动取消按普通导航失败处理。
# target：取消目标；reason：稳定取消原因；twigling_id：发送事件的小人 ID。
func _on_navigation_cancelled(target: Variant, reason: StringName, twigling_id: StringName) -> void:
	_on_navigation_failed(target, reason, twigling_id)


# 到达来源后原子把实际可搬数量转入嫩枝 Inventory。
# order：TO_SOURCE 活动订单；rule：订单当前场景规则。
func _pickup_order(order: TwiglingTransferOrder, rule: TransferRuleComp) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or twigling.inventory.get_total_amount() != 0:
		_release_order_to_pending(order, TwiglingTransferOrder.WaitReason.SOURCE_INVALID)
		return
	if not rule.is_runtime_available():
		_release_order_to_pending(order, TwiglingTransferOrder.WaitReason.SOURCE_INVALID)
		return
	var amount := mini(order.planned_amount, rule.source_storage_binder.container.get_amount(order.item_id))
	amount = mini(amount, _get_target_capacity(rule, amount, order.task_id))
	if amount <= 0:
		_release_order_to_pending(order, TwiglingTransferOrder.WaitReason.SOURCE_EMPTY)
		return
	var items: Array[ItemStack] = [ItemStack.new(order.item_id, amount)]
	var plan_result := rule.source_storage_binder.container.build_transfer_plan(twigling.inventory, items)
	if not plan_result.succeeded:
		_release_order_to_pending(order, TwiglingTransferOrder.WaitReason.SOURCE_EMPTY)
		return

	_transaction_locked = true
	var source_plan := plan_result.changes["source_plan"] as Dictionary
	var inventory_plan := plan_result.changes["target_plan"] as Dictionary
	var source := rule.source_storage_binder.container
	if not source.commit_slot_plan(source_plan, false):
		_transaction_locked = false
		_release_order_to_pending(order, TwiglingTransferOrder.WaitReason.SOURCE_EMPTY)
		return
	if not twigling.inventory.commit_slot_plan(inventory_plan, false):
		source.rollback_slot_plan(source_plan)
		_transaction_locked = false
		_release_order_to_pending(order, TwiglingTransferOrder.WaitReason.SOURCE_EMPTY)
		return
	order.planned_amount = amount
	order.cargo_amount = amount
	order.phase = TwiglingTransferOrder.Phase.TO_TARGET
	order.status = TwiglingTransferOrder.Status.ACTIVE
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	source.publish_slot_plan(source_plan)
	twigling.inventory.publish_slot_plan(inventory_plan)
	task_changed.emit(order.task_id)
	_transaction_locked = false
	_start_order_navigation(order)


# 到达目标后原子交货并终结订单；目标装满时保留货物等待。
# order：TO_TARGET 携货订单；rule：订单当前场景规则。
func _deliver_order(order: TwiglingTransferOrder, rule: TransferRuleComp) -> void:
	if not rule.is_target_available():
		_start_return_flow(order)
		return
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling):
		return
	var items: Array[ItemStack] = [ItemStack.new(order.item_id, order.cargo_amount)]
	var plan_result := twigling.inventory.build_transfer_plan(rule.target_storage_binder.container, items)
	if not plan_result.succeeded:
		_set_order_waiting(order, TwiglingTransferOrder.WaitReason.TARGET_FULL)
		return
	_commit_delivery(order, twigling.inventory, rule.target_storage_binder.container, plan_result.changes)


# 提交携货容器到目标容器的双方计划并发布完成终态。
# order：交货订单；source/target：事务双方；plans：build_transfer_plan() 的 changes。
func _commit_delivery(
	order: TwiglingTransferOrder,
	source: ItemContainerComp,
	target: ItemContainerComp,
	plans: Dictionary
) -> void:
	_transaction_locked = true
	var source_plan := plans["source_plan"] as Dictionary
	var target_plan := plans["target_plan"] as Dictionary
	if not source.commit_slot_plan(source_plan, false):
		_transaction_locked = false
		_set_order_waiting(order, TwiglingTransferOrder.WaitReason.TARGET_FULL)
		return
	if not target.commit_slot_plan(target_plan, false):
		source.rollback_slot_plan(source_plan)
		_transaction_locked = false
		_set_order_waiting(order, TwiglingTransferOrder.WaitReason.TARGET_FULL)
		return
	var task_id := order.task_id
	var rule_id := order.rule_id
	_clear_order_assignment(order)
	order.cargo_amount = 0
	order.phase = TwiglingTransferOrder.Phase.NONE
	order.status = TwiglingTransferOrder.Status.COMPLETED
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	source.publish_slot_plan(source_plan)
	target.publish_slot_plan(target_plan)
	task_finished.emit(task_id, TwiglingTransferOrder.Status.COMPLETED)
	_orders.erase(task_id)
	_transaction_locked = false
	mark_rule_dirty(rule_id)


# 目标永久失效或主动取消携货订单时转向来源；来源不可恢复时直接掉地。
# order：已经携货的活动订单。
func _start_return_flow(order: TwiglingTransferOrder) -> void:
	var rule := _rules.get(order.rule_id) as TransferRuleComp
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(rule) or not is_instance_valid(twigling) or not rule.is_source_available():
		_drop_order_cargo(order)
		return
	if not rule.source_storage_binder.container.can_add_item(order.item_id, order.cargo_amount):
		_drop_order_cargo(order)
		return
	_transaction_locked = true
	order.phase = TwiglingTransferOrder.Phase.RETURN_TO_SOURCE
	order.status = TwiglingTransferOrder.Status.ACTIVE
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	task_changed.emit(order.task_id)
	_transaction_locked = false
	_start_order_navigation(order)


# 到达来源后把订单 cargo 退回并以 CANCELLED 终结。
# order：RETURN_TO_SOURCE 订单；rule：当前仍有效的场景规则。
func _return_order_to_source(order: TwiglingTransferOrder, rule: TransferRuleComp) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or not rule.is_source_available():
		_drop_order_cargo(order)
		return
	var items: Array[ItemStack] = [ItemStack.new(order.item_id, order.cargo_amount)]
	var result := twigling.inventory.build_transfer_plan(rule.source_storage_binder.container, items)
	if not result.succeeded:
		_drop_order_cargo(order)
		return
	_commit_cancelled_transfer(order, twigling.inventory, rule.source_storage_binder.container, result.changes)


# 提交退回来源的双方容器计划并发布取消终态。
# order：恢复订单；source/target：事务双方；plans：build_transfer_plan() 的 changes。
func _commit_cancelled_transfer(
	order: TwiglingTransferOrder,
	source: ItemContainerComp,
	target: ItemContainerComp,
	plans: Dictionary
) -> void:
	_transaction_locked = true
	var source_plan := plans["source_plan"] as Dictionary
	var target_plan := plans["target_plan"] as Dictionary
	if not source.commit_slot_plan(source_plan, false):
		_transaction_locked = false
		_drop_order_cargo(order)
		return
	if not target.commit_slot_plan(target_plan, false):
		source.rollback_slot_plan(source_plan)
		_transaction_locked = false
		_drop_order_cargo(order)
		return
	var task_id := order.task_id
	var rule_id := order.rule_id
	_clear_order_assignment(order)
	order.cargo_amount = 0
	order.phase = TwiglingTransferOrder.Phase.NONE
	order.status = TwiglingTransferOrder.Status.CANCELLED
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	source.publish_slot_plan(source_plan)
	target.publish_slot_plan(target_plan)
	task_finished.emit(task_id, TwiglingTransferOrder.Status.CANCELLED)
	_orders.erase(task_id)
	_transaction_locked = false
	mark_rule_dirty(rule_id)


# 把订单 cargo 从嫩枝 Inventory 原子投放到所属区域地面并取消订单。
# order：已经携货且无法交货或退回的订单。
func _drop_order_cargo(order: TwiglingTransferOrder) -> void:
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or order.cargo_amount <= 0:
		return
	var region := twigling.get_region_ctrl()
	if not is_instance_valid(region) or not region.is_region_active():
		_set_order_waiting(order, TwiglingTransferOrder.WaitReason.REGION_INACTIVE)
		return
	var items: Array[ItemStack] = [ItemStack.new(order.item_id, order.cargo_amount)]
	var result := region.region_drop_ctrl.build_container_drop_plan(twigling.inventory, twigling.global_position, items)
	if not result.succeeded:
		_set_order_waiting(order, TwiglingTransferOrder.WaitReason.SOURCE_INVALID)
		return
	_transaction_locked = true
	var plan := result.changes
	if not region.region_drop_ctrl.commit_container_drop_plan(plan):
		_transaction_locked = false
		_set_order_waiting(order, TwiglingTransferOrder.WaitReason.SOURCE_INVALID)
		return
	var task_id := order.task_id
	var rule_id := order.rule_id
	_clear_order_assignment(order)
	order.cargo_amount = 0
	order.phase = TwiglingTransferOrder.Phase.NONE
	order.status = TwiglingTransferOrder.Status.CANCELLED
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	region.region_drop_ctrl.publish_container_drop_plan(plan)
	task_finished.emit(task_id, TwiglingTransferOrder.Status.CANCELLED)
	_orders.erase(task_id)
	_transaction_locked = false
	mark_rule_dirty(rule_id)


# 取消尚未取货的订单并释放认领和全部派生预留。
# order：PENDING 或 TO_SOURCE 订单。
func _cancel_unloaded_order(order: TwiglingTransferOrder) -> void:
	_transaction_locked = true
	var task_id := order.task_id
	var rule_id := order.rule_id
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	_clear_order_assignment(order)
	order.phase = TwiglingTransferOrder.Phase.NONE
	order.status = TwiglingTransferOrder.Status.CANCELLED
	order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"TASK_CANCELLED")
	task_finished.emit(task_id, TwiglingTransferOrder.Status.CANCELLED)
	_orders.erase(task_id)
	_transaction_locked = false
	mark_rule_dirty(rule_id)


# 释放未取货订单的执行者和预留，并保留 PENDING 等待后续事件。
# order：TO_SOURCE 订单；reason：本次释放原因。
func _release_order_to_pending(order: TwiglingTransferOrder, reason: TwiglingTransferOrder.WaitReason) -> void:
	_transaction_locked = true
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	_clear_order_assignment(order)
	order.phase = TwiglingTransferOrder.Phase.NONE
	order.status = TwiglingTransferOrder.Status.PENDING
	order.wait_reason = reason
	if is_instance_valid(twigling) and twigling.nav_ctrl.is_navigating():
		twigling.nav_ctrl.cancel_navigation(&"TASK_RELEASED")
	task_changed.emit(order.task_id)
	_transaction_locked = false
	mark_rule_dirty(order.rule_id)


# 让携货订单保留执行者、阶段和货物进入等待。
# order：当前活动订单；reason：稳定等待原因。
func _set_order_waiting(order: TwiglingTransferOrder, reason: TwiglingTransferOrder.WaitReason) -> void:
	if _transaction_locked:
		return
	_transaction_locked = true
	order.status = TwiglingTransferOrder.Status.WAITING
	order.wait_reason = reason
	task_changed.emit(order.task_id)
	_transaction_locked = false


# 重新验证全部 WAITING 订单并尝试交货、退回或重新导航。
# 形参：无。
func _resume_waiting_orders() -> void:
	for order: TwiglingTransferOrder in _get_orders_in_work_order():
		if order.status != TwiglingTransferOrder.Status.WAITING:
			continue
		var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
		if not is_instance_valid(twigling) or not twigling.get_region_ctrl().is_region_active():
			continue
		if order.phase == TwiglingTransferOrder.Phase.TO_TARGET:
			var rule := _rules.get(order.rule_id) as TransferRuleComp
			if not is_instance_valid(rule) or not rule.is_target_available():
				_start_return_flow(order)
				continue
			if not rule.target_storage_binder.container.can_add_item(order.item_id, order.cargo_amount):
				continue
		elif order.phase == TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
			var return_rule := _rules.get(order.rule_id) as TransferRuleComp
			if not is_instance_valid(return_rule) or not return_rule.is_source_available():
				_drop_order_cargo(order)
				continue
		order.status = TwiglingTransferOrder.Status.ACTIVE
		order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
		_start_order_navigation(order)


# 按订单阶段向 TwiglingNavCtrl 下达固定 WorkPoint。
# order：已经分配执行者的订单；emit_change：状态切换后是否发送 task_changed。
func _start_order_navigation(order: TwiglingTransferOrder, emit_change: bool = true) -> void:
	var rule := _rules.get(order.rule_id) as TransferRuleComp
	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(rule) or not is_instance_valid(twigling):
		return
	var region := twigling.get_region_ctrl()
	if not is_instance_valid(region) or not region.is_region_active():
		return
	var target: Node2D = null
	if order.phase in [TwiglingTransferOrder.Phase.TO_SOURCE, TwiglingTransferOrder.Phase.RETURN_TO_SOURCE]:
		target = rule.source_work_point
	elif order.phase == TwiglingTransferOrder.Phase.TO_TARGET:
		target = rule.target_work_point
	if not is_instance_valid(target):
		return
	_transaction_locked = true
	var result := twigling.nav_ctrl.try_navigate_to(target)
	if result.succeeded:
		order.status = TwiglingTransferOrder.Status.ACTIVE
		order.wait_reason = TwiglingTransferOrder.WaitReason.NONE
		if emit_change:
			task_changed.emit(order.task_id)
	_transaction_locked = false
	if result.succeeded:
		return
	if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
		_release_order_to_pending(order, TwiglingTransferOrder.WaitReason.NO_PATH)
	elif order.phase == TwiglingTransferOrder.Phase.RETURN_TO_SOURCE:
		_drop_order_cargo(order)
	else:
		_set_order_waiting(order, TwiglingTransferOrder.WaitReason.NO_PATH)


# 计算一条规则当前可以认领并完整预留的最大数量。
# rule：候选规则；exclude_task_id：重新计算时排除的当前订单 ID。
func _calculate_assignable_amount(rule: TransferRuleComp, exclude_task_id: StringName) -> int:
	var source := rule.source_storage_binder.container
	var target := rule.target_storage_binder.container
	var source_reserved := _get_source_reserved_amount(rule.get_source_endpoint(), rule.item_id, exclude_task_id)
	var target_reserved := _get_target_reserved_amount(rule.get_target_endpoint(), rule.item_id, exclude_task_id)
	var source_available := maxi(source.get_amount(rule.item_id) - source_reserved, 0)
	var target_gap := maxi(rule.target_amount - target.get_amount(rule.item_id) - target_reserved, 0)
	var requested := mini(mini(source_available, target_gap), rule.batch_limit)
	return _get_target_capacity(rule, requested, exclude_task_id)


# 用目标真实槽位和全部物品预留模拟指定物品还能接收的最大数量。
# rule：候选规则；maximum：本轮最多需要的数量；exclude_task_id：排除的订单。
func _get_target_capacity(rule: TransferRuleComp, maximum: int, exclude_task_id: StringName) -> int:
	if maximum <= 0:
		return 0
	var reservations := _get_target_reservation_stacks(rule.get_target_endpoint(), exclude_task_id)
	var low := 0
	var high := maximum
	while low < high:
		var middle := (low + high + 1) / 2
		var items := _copy_stacks(reservations)
		items.append(ItemStack.new(rule.item_id, middle))
		var plan := rule.target_storage_binder.container.build_partial_add_plan(items)
		if plan.succeeded and (plan.changes.get("overflow", []) as Array).is_empty():
			low = middle
		else:
			high = middle - 1
	return low


# 汇总指定来源端点和物品当前由 TO_SOURCE 订单持有的派生数量预留。
# endpoint/item_id：查询键；exclude_task_id：不计入的订单。
func _get_source_reserved_amount(endpoint: Dictionary, item_id: int, exclude_task_id: StringName) -> int:
	var total := 0
	for order: TwiglingTransferOrder in _orders.values():
		if order.task_id == exclude_task_id or order.source_endpoint != endpoint or order.item_id != item_id:
			continue
		if order.status in [TwiglingTransferOrder.Status.ACTIVE, TwiglingTransferOrder.Status.WAITING] \
			and order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
			total += order.planned_amount
	return total


# 汇总指定目标端点和物品当前由未交货订单持有的派生容量预留。
# endpoint/item_id：查询键；exclude_task_id：不计入的订单。
func _get_target_reserved_amount(endpoint: Dictionary, item_id: int, exclude_task_id: StringName) -> int:
	var total := 0
	for stack: ItemStack in _get_target_reservation_stacks(endpoint, exclude_task_id):
		if stack.item_id == item_id:
			total += stack.amount
	return total


# 按 item_id 汇总一个目标端点全部 TO_SOURCE 和 TO_TARGET 容量预留。
# endpoint：目标稳定端点；exclude_task_id：不计入的订单。
func _get_target_reservation_stacks(endpoint: Dictionary, exclude_task_id: StringName) -> Array[ItemStack]:
	var totals: Dictionary[int, int] = {}
	for order: TwiglingTransferOrder in _orders.values():
		if order.task_id == exclude_task_id or order.target_endpoint != endpoint:
			continue
		if order.status not in [TwiglingTransferOrder.Status.ACTIVE, TwiglingTransferOrder.Status.WAITING]:
			continue
		var amount := 0
		if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE:
			amount = order.planned_amount
		elif order.phase == TwiglingTransferOrder.Phase.TO_TARGET:
			amount = order.cargo_amount
		if amount > 0:
			totals[order.item_id] = totals.get(order.item_id, 0) + amount
	var item_ids: Array[int] = []
	for item_id: int in totals:
		item_ids.append(item_id)
	item_ids.sort()
	var result: Array[ItemStack] = []
	for item_id: int in item_ids:
		result.append(ItemStack.new(item_id, totals[item_id]))
	return result


# 验证订单稳定端点仍与同 ID 场景规则完全一致。
# order：候选恢复订单；rule：当前场景规则。
func _order_matches_rule(order: TwiglingTransferOrder, rule: TransferRuleComp) -> bool:
	return order.item_id == rule.item_id and order.source_endpoint == rule.get_source_endpoint() \
		and order.target_endpoint == rule.get_target_endpoint()


# 验证订单执行者存在、区域一致，且 Inventory 与 cargo 阶段完全匹配。
# order：候选订单；twigling_save_data：可选的候选名册快照。
func _validate_saved_order_actor(order: TwiglingTransferOrder, twigling_save_data: Dictionary) -> SystemResult:
	var rule := _rules.get(order.rule_id) as TransferRuleComp
	if not twigling_save_data.is_empty():
		var units := twigling_save_data.get("units") as Dictionary
		if units == null or not units.get(String(order.assigned_twigling_id)) is Dictionary:
			return SystemResult.failure("搬运订单执行者不在候选嫩枝名册中。")
		var unit := units[String(order.assigned_twigling_id)] as Dictionary
		if String(unit.get("region_id", "")) != String(rule.get_region_ctrl().region_id):
			return SystemResult.failure("搬运订单执行者与规则区域不一致。")
		return _validate_inventory_slot_data(order, unit.get("inventory_slots"))

	var twigling := twigling_roster_ctrl.get_twigling(order.assigned_twigling_id)
	if not is_instance_valid(twigling) or twigling.get_region_ctrl() != rule.get_region_ctrl():
		return SystemResult.failure("搬运订单执行者不存在或区域不一致。")
	var cargo_amount := twigling.inventory.get_amount(order.item_id)
	var total_amount := twigling.inventory.get_total_amount()
	if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE and total_amount != 0:
		return SystemResult.failure("TO_SOURCE 搬运订单执行者 Inventory 必须为空。")
	if order.phase != TwiglingTransferOrder.Phase.TO_SOURCE \
		and (cargo_amount != order.cargo_amount or total_amount != order.cargo_amount):
		return SystemResult.failure("搬运订单 cargo 与执行者 Inventory 不一致。")
	return SystemResult.success()


# 从嫩枝存档槽位验证订单 cargo 是 Inventory 中唯一物品。
# order：候选订单；raw_slots：TwiglingCtrl 保存的 inventory_slots。
func _validate_inventory_slot_data(order: TwiglingTransferOrder, raw_slots: Variant) -> SystemResult:
	if not raw_slots is Array:
		return SystemResult.failure("搬运订单执行者 Inventory 存档无效。")
	var cargo_amount := 0
	var total_amount := 0
	for raw_slot: Variant in raw_slots as Array:
		if not raw_slot is Dictionary:
			return SystemResult.failure("搬运订单执行者槽位存档无效。")
		var slot := raw_slot as Dictionary
		var amount := int(slot.get("amount", 0))
		total_amount += amount
		if int(slot.get("item_id", 0)) == order.item_id:
			cargo_amount += amount
	if order.phase == TwiglingTransferOrder.Phase.TO_SOURCE and total_amount != 0:
		return SystemResult.failure("TO_SOURCE 搬运订单执行者 Inventory 必须为空。")
	if order.phase != TwiglingTransferOrder.Phase.TO_SOURCE \
		and (cargo_amount != order.cargo_amount or total_amount != order.cargo_amount):
		return SystemResult.failure("搬运订单 cargo 与执行者存档 Inventory 不一致。")
	return SystemResult.success()


# 规则停用时取消未取货订单；携货订单继续当前交货或恢复流程。
# order：当前规则已有订单，可以为空。
func _handle_disabled_rule(order: TwiglingTransferOrder) -> void:
	if not is_instance_valid(order) or order.cargo_amount > 0:
		return
	_cancel_unloaded_order(order)


# 从执行者归属索引中释放当前订单。
# order：准备进入 PENDING 或终态的订单。
func _clear_order_assignment(order: TwiglingTransferOrder) -> void:
	if not order.assigned_twigling_id.is_empty():
		_twigling_task_ids.erase(order.assigned_twigling_id)
	order.assigned_twigling_id = &""


# 返回指定规则当前唯一活动订单。
# rule_id：准备查询的场景规则 ID。
func _get_order_for_rule(rule_id: StringName) -> TwiglingTransferOrder:
	for order: TwiglingTransferOrder in _orders.values():
		if order.rule_id == rule_id:
			return order
	return null


# 返回指定嫩枝当前唯一活动订单。
# twigling_id：名册稳定 ID。
func _get_order_for_twigling(twigling_id: StringName) -> TwiglingTransferOrder:
	var task_id := get_twigling_task_id(twigling_id)
	return get_order(task_id) if not task_id.is_empty() else null


# 返回 dirty 规则的优先级降序、rule_id 升序稳定列表。
# 形参：无。
func _get_dirty_rules_in_order() -> Array[TransferRuleComp]:
	var result: Array[TransferRuleComp] = []
	for rule_id: StringName in _dirty_rule_ids:
		var rule := _rules.get(rule_id) as TransferRuleComp
		if is_instance_valid(rule):
			result.append(rule)
	result.sort_custom(func(left: TransferRuleComp, right: TransferRuleComp) -> bool:
		if left.priority != right.priority:
			return left.priority > right.priority
		return String(left.rule_id) < String(right.rule_id)
	)
	return result


# 返回订单的规则优先级降序、task_id 升序稳定列表。
# 形参：无。
func _get_orders_in_work_order() -> Array[TwiglingTransferOrder]:
	var result := get_orders()
	result.sort_custom(func(left: TwiglingTransferOrder, right: TwiglingTransferOrder) -> bool:
		var left_rule := _rules.get(left.rule_id) as TransferRuleComp
		var right_rule := _rules.get(right.rule_id) as TransferRuleComp
		var left_priority := left_rule.priority if is_instance_valid(left_rule) else -2147483648
		var right_priority := right_rule.priority if is_instance_valid(right_rule) else -2147483648
		return left_priority > right_priority \
			if left_priority != right_priority else String(left.task_id) < String(right.task_id)
	)
	return result


# 返回 task_id 文本升序列表。
# 形参：无。
func _get_sorted_task_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for task_id: StringName in _orders:
		result.append(task_id)
	result.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	return result


# 按路径点累计一条已建立导航路径的真实像素距离。
# origin：执行者起点；path：RegionNavigationCtrl 返回的压缩路径。
func _calculate_path_distance(origin: Vector2, path: PackedVector2Array) -> float:
	var total := 0.0
	var previous := origin
	for point: Vector2 in path:
		total += previous.distance_to(point)
		previous = point
	return total


# 构造下一个单调任务 ID。
# 形参：无。
func _build_next_task_id() -> StringName:
	return StringName("%s%06d" % [TASK_ID_PREFIX, _next_task_index])


# 解析严格格式的稳定任务编号；非法返回 -1。
# task_id：候选任务 ID。
func _parse_task_index(task_id: StringName) -> int:
	var text := String(task_id)
	if not text.begins_with(TASK_ID_PREFIX):
		return -1
	var suffix := text.trim_prefix(TASK_ID_PREFIX)
	if suffix.length() != 6 or not suffix.is_valid_int():
		return -1
	return int(suffix) if "%s%06d" % [TASK_ID_PREFIX, int(suffix)] == text else -1


# 把全部已注册规则标记为 dirty。
# 形参：无。
func _mark_all_rules_dirty() -> void:
	for rule_id: StringName in _rules:
		mark_rule_dirty(rule_id)


# 把一个区域中的全部规则标记为 dirty。
# region_id：需要重新评估的区域 ID。
func _mark_region_rules_dirty(region_id: StringName) -> void:
	for rule: TransferRuleComp in _rules.values():
		if is_instance_valid(rule) and rule.get_region_ctrl().region_id == region_id:
			mark_rule_dirty(rule.rule_id)


# 复制 ItemStack 数组，避免外部修改预留模拟输入。
# source：准备复制的物品堆。
func _copy_stacks(source: Array[ItemStack]) -> Array[ItemStack]:
	var result: Array[ItemStack] = []
	for stack: ItemStack in source:
		result.append(stack.copy())
	return result


# 规则自身主动变化后重新评估。
# rule_id：发生变化的规则 ID。
func _on_rule_changed(rule_id: StringName) -> void:
	mark_rule_dirty(rule_id)


# 规则节点退出前执行注销恢复。
# rule_id：即将失效的规则 ID。
func _on_rule_exiting(rule_id: StringName) -> void:
	if not _shutting_down:
		unregister_rule(rule_id)


# 规则端点物品数量变化后重新评估。
# 三个前置形参来自 ItemContainerComp；rule_id：所属规则 ID。
func _on_rule_item_changed(_item_id: int, _previous: int, _current: int, rule_id: StringName) -> void:
	mark_rule_dirty(rule_id)


# 规则端点槽位数量变化后重新评估。
# 两个前置形参来自 ItemContainerComp；rule_id：所属规则 ID。
func _on_rule_slot_count_changed(_previous: int, _current: int, rule_id: StringName) -> void:
	mark_rule_dirty(rule_id)


# 规则端点设施等级变化后处理已有订单并重新评估。
# 两个前置形参来自 FacilityComp；rule_id：所属规则 ID。
func _on_rule_level_changed(_previous: int, _current: int, rule_id: StringName) -> void:
	mark_rule_dirty(rule_id)


# 设施交互可用性变化后重新验证已有订单和新需求。
# rule_id：所属规则 ID。
func _on_rule_availability_changed(rule_id: StringName) -> void:
	mark_rule_dirty(rule_id)


# 区域恢复 active 后重新下达订单并评估规则。
# active：区域最终状态；region_id：所属区域 ID。
func _on_region_active_changed(active: bool, region_id: StringName) -> void:
	if _restoring or not active:
		return
	for order: TwiglingTransferOrder in get_orders():
		var rule := _rules.get(order.rule_id) as TransferRuleComp
		if is_instance_valid(rule) and rule.get_region_ctrl().region_id == region_id:
			if order.status == TwiglingTransferOrder.Status.ACTIVE:
				_start_order_navigation(order, false)
	_mark_region_rules_dirty(region_id)


# 区域导航 revision 变化后重试等待任务并评估规则。
# _revision：新网格版本；region_id：所属区域 ID。
func _on_navigation_grid_changed(_revision: int, region_id: StringName) -> void:
	_mark_region_rules_dirty(region_id)


# 嫩枝异常退出时移除连接索引并取消其订单。
# twigling_id：即将退出的稳定 ID。
func _on_twigling_exiting(twigling_id: StringName) -> void:
	_connected_twigling_ids.erase(twigling_id)
	if _shutting_down:
		return
	var order := _get_order_for_twigling(twigling_id)
	if is_instance_valid(order):
		GameLog.error(GameLog.SYSTEM, "持有搬运订单的嫩枝意外退出。", {"task_id": order.task_id})
		_twigling_task_ids.erase(twigling_id)


# 判断存档值是否为大于零的有限整数。
# value：候选 JSON 数值。
func _is_saved_positive_integer(value: Variant) -> bool:
	if not value is int and not value is float:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number == floorf(number) and number > 0.0
